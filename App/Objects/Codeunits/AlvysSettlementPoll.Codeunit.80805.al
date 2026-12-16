codeunit 80805 "BAASI Alvys Settlement Poll"
{
    // Alvys sends no webhook when a deduction is paid, so a settlement can only be found by
    // looking: the IsPaid flag on the deduction, or on the parts it was split into, turning over is
    // what says it was paid. The deduction itself carries no paid date and no link to what paid it,
    // so the statement is found separately, to post the payment on the statement's date.

    Permissions = tabledata "BAASI Alvys Deduction" = RIMD,
        tabledata "BAASI Alvys Sales Entry" = RIMD,
        tabledata "BAASI Alvys Sales Setup" = R,
        tabledata "Sales Invoice Header" = R;

    trigger OnRun()
    begin
        // How the job queue reaches the poll. A scheduled run must not lose the rest of its work to
        // one deduction Business Central or another extension refuses, so it logs what stopped that
        // one and carries on. Nor may it end in an error because Alvys failed: a recurring job queue
        // entry that errors is retried a few times and then left in Error, where it never runs
        // again. So it logs the failure and ends normally, and the next run tries again. A run
        // started by hand from the setup page calls PollSettledDeductions directly, leaving this
        // false, so whoever pressed the action is shown the error instead.
        ScheduledRun := true;
        PollSettledDeductions();
    end;

    procedure PollSettledDeductions()
    begin
        Clear(StatementsLookedUp);
        AlvysUnavailable := false;
        RunCutoffDate := DeductionCutoffDate();
        RefreshPaidDeductions();
        // Before the statements are searched, so a deduction that will never be applied is not
        // searched for.
        SettleDeductionsOnClosedInvoices();
        if not AlvysUnavailable then
            LinkPaidDeductionsToStatements();
        ApplySettledDeductions();
    end;

    local procedure RefreshPaidDeductions()
    var
        Items: JsonArray;
        StartDate: Date;
    begin
        StartDate := DeductionSearchStart(RunCutoffDate);
        if StartDate = 0D then
            exit;

        // Left open-ended: the parts of a split deduction can be edited onto a later date than the
        // deduction Business Central raised. A search cut short is not used: a deduction missing
        // from it would be taken for one split in Alvys.
        if not CollectDeductions(StartDate, Items) then
            exit;
        AlvysSalesMgt.DeductionSearchWorked();
        RefreshFromSearch(Items, RunCutoffDate);
    end;

    /// <summary>
    /// The date the deduction search starts from: the earliest date of the deductions waiting to
    /// be paid, or 0D when none waits.
    /// </summary>
    internal procedure DeductionSearchStart(CutoffDate: Date): Date
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        EarliestDate: Date;
    begin
        AlvysDeduction.SetRange("Is Paid", false);
        AlvysDeduction.SetFilter("Posted Document No.", '<>%1', '');
        AlvysDeduction.SetFilter(Id, '<>%1', '');
        // A dateless deduction taken as a bound would collapse the range and stop the ones
        // that do carry a date from being asked about at all. One dated before the cutoff is
        // ignored, so the search starts no earlier than the cutoff: a deduction that never settles
        // in Alvys would otherwise hold the start back for good.
        if CutoffDate <> 0D then
            AlvysDeduction.SetFilter(Date, '>=%1', CutoffDate)
        else
            AlvysDeduction.SetFilter(Date, '<>%1', 0D);
        if not AlvysDeduction.FindSet() then
            exit(0D);

        EarliestDate := AlvysDeduction.Date;
        repeat
            if AlvysDeduction.Date < EarliestDate then
                EarliestDate := AlvysDeduction.Date;
        until AlvysDeduction.Next() = 0;
        exit(EarliestDate);
    end;

    /// <summary>
    /// The search takes no Id filter, so the date range is what narrows it and the caller matches
    /// the Ids it gets back against the deductions it was asking about. Unpaid deductions are
    /// collected too: an unpaid part is what says a split deduction is only partly settled.
    /// </summary>
    local procedure CollectDeductions(StartDate: Date; var Items: JsonArray): Boolean
    var
        ResponseObj: JsonObject;
        ItemsArray: JsonArray;
        JsonTkn: JsonToken;
        ErrorText: Text;
        PageNo, Read, Total : Integer;
    begin
        repeat
            if not AlvysSalesMgt.SearchDeductions(StartDate, 0D, true, PageNo, SearchPageSize(), ResponseObj, ErrorText) then
                exit(AlvysCallFailed(ErrorText));
            if not ResponseObj.Get('Items', JsonTkn) then
                exit(true);
            ItemsArray := JsonTkn.AsArray();
            if ItemsArray.Count() = 0 then
                exit(true);
            Total := JsonMgt.GetJsonValueAsInteger(ResponseObj, 'Total');
            foreach JsonTkn in ItemsArray do begin
                Items.Add(JsonTkn);
                Read += 1;
            end;
            PageNo += 1;
        until Read >= Total;
        exit(true);
    end;

    /// <summary>
    /// What a failed Alvys call does to the run. One started by hand shows the error. A scheduled
    /// one keeps the logged entry and makes no further Alvys calls: Alvys being down costs every
    /// call a 100 s timeout, so the run does what it can without Alvys and ends normally, and the
    /// next run tries again.
    /// </summary>
    local procedure AlvysCallFailed(ErrorText: Text): Boolean
    begin
        if not ScheduledRun then
            Error(ErrorText);
        AlvysUnavailable := true;
        Commit();
        exit(false);
    end;

    /// <summary>
    /// Brings the deductions Business Central is waiting on into line with what the search
    /// returned.
    ///
    /// A deduction still returned under its own Id is refreshed from it. One that is not has been
    /// split in Alvys: splitting deletes the deduction and creates the parts under new Ids that keep
    /// its Group Id, so the parts are read out of that group and logged as deductions of their own,
    /// pointing back at the one they were split from. They are settled in their own right from then
    /// on, and what happens to them is carried back up to it.
    ///
    /// A part that has itself been split is handled the same way on a later run, by the part rather
    /// than by the deduction above it: a split is only ever read by the record that disappeared, so
    /// each part is logged once and under the record it came from.
    /// </summary>
    internal procedure RefreshFromSearch(var Items: JsonArray)
    begin
        RefreshFromSearch(Items, DeductionCutoffDate());
    end;

    /// <summary>
    /// As RefreshFromSearch(Items), leaving alone the deductions dated before CutoffDate: the search
    /// starts at the cutoff and does not return them, and one missing from the search would be
    /// taken for a split.
    /// </summary>
    internal procedure RefreshFromSearch(var Items: JsonArray; CutoffDate: Date)
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        ItemObj: JsonObject;
        ItemTkn: JsonToken;
        ItemsById: Dictionary of [Text, JsonObject];
        EntryNos: List of [Integer];
        ItemId: Text;
        EntryNo: Integer;
    begin
        foreach ItemTkn in Items do begin
            ItemObj := ItemTkn.AsObject();
            ItemId := SearchKey(JsonMgt.GetJsonValueAsText(ItemObj, 'Id'));
            if ItemId <> '' then
                ItemsById.Set(ItemId, ItemObj);
        end;

        AlvysDeduction.SetRange("Is Paid", false);
        AlvysDeduction.SetFilter("Posted Document No.", '<>%1', '');
        AlvysDeduction.SetFilter(Id, '<>%1', '');
        AlvysDeduction.SetCutoffFilter(CutoffDate);
        // Gathered before any is refreshed: logging the parts of a split inserts into the set being
        // read.
        if AlvysDeduction.FindSet() then
            repeat
                EntryNos.Add(AlvysDeduction."Entry No.");
            until AlvysDeduction.Next() = 0;

        foreach EntryNo in EntryNos do
            if AlvysDeduction.Get(EntryNo) then begin
                ItemId := SearchKey(AlvysDeduction.Id);
                if ItemsById.Get(ItemId, ItemObj) then
                    RefreshDeduction(AlvysDeduction, ItemObj)
                else
                    if not AlvysDeduction."Split in Alvys" then
                        LogSplitParts(AlvysDeduction, Items);
            end;
    end;

    local procedure RefreshDeduction(var AlvysDeduction: Record "BAASI Alvys Deduction"; var ItemObj: JsonObject)
    var
        AlvysDescription: Text[250];
        IsPaid, Changed : Boolean;
    begin
        IsPaid := JsonMgt.GetJsonValueAsBoolean(ItemObj, 'IsPaid');
        // Deductions logged before the owner operator was kept get it here, while still unpaid, so
        // their statement can be searched for once they are paid.
        if AlvysDeduction."Owner Operator Id" = '' then begin
            AlvysDeduction."Owner Operator Id" := CopyStr(JsonMgt.GetJsonValueAsText(ItemObj, 'OwnerOperatorId'), 1, MaxStrLen(AlvysDeduction."Owner Operator Id"));
            Changed := true;
        end;
        if IsPaid then begin
            AlvysDeduction."Is Paid" := true;
            Changed := true;
        end;
        // The statement that pays the deduction carries the text it has in Alvys when the statement
        // is generated, which an Alvys user may have edited since Business Central sent it.
        AlvysDescription := CopyStr(JsonMgt.GetJsonValueAsText(ItemObj, 'Description'), 1, MaxStrLen(AlvysDescription));
        if AlvysDescription <> AlvysDeduction."Alvys Description" then begin
            AlvysDeduction."Alvys Description" := AlvysDescription;
            Changed := true;
        end;
        if Changed then
            AlvysDeduction.Modify(true);
        if IsPaid then
            AlvysSalesMgt.UpdateSplitDeduction(AlvysDeduction."Entry No.");
    end;

    /// <summary>
    /// Logs the parts of a deduction the search no longer returns, from the other deductions in its
    /// group. A part already logged is left alone, so a run that finds nothing new changes nothing.
    /// A group that has nothing in it but the deduction's own history leaves it as it is: the
    /// deduction may have been deleted in Alvys rather than split, and there is nothing to settle it
    /// with either way.
    /// </summary>
    local procedure LogSplitParts(var AlvysDeduction: Record "BAASI Alvys Deduction"; var Items: JsonArray)
    var
        SplitPart: Record "BAASI Alvys Deduction";
        ItemObj: JsonObject;
        ItemTkn: JsonToken;
        GroupId, ItemId : Text;
        Logged: Boolean;
    begin
        if AlvysDeduction."Group Id" = '' then
            exit;
        GroupId := SearchKey(AlvysDeduction."Group Id");

        // Read straight off the search rather than out of a lookup keyed by group: a Dictionary of
        // [Text, List of [Text]] hands every key the same list, because an AL list is a reference,
        // and one deduction going missing then logged the whole search as its parts.
        foreach ItemTkn in Items do begin
            ItemObj := ItemTkn.AsObject();
            if SearchKey(JsonMgt.GetJsonValueAsText(ItemObj, 'GroupId')) = GroupId then begin
                ItemId := SearchKey(JsonMgt.GetJsonValueAsText(ItemObj, 'Id'));
                if (ItemId <> '') and not DeductionExists(ItemId) then begin
                    AlvysSalesMgt.InsertSplitPart(AlvysDeduction, ItemObj, SplitPart);
                    Logged := true;
                end;
            end;
        end;
        if not Logged then
            exit;

        AlvysDeduction."Split in Alvys" := true;
        AlvysDeduction.Modify(true);
        AlvysSalesMgt.UpdateSplitDeduction(SplitPart."Entry No.");
    end;

    /// <summary>
    /// Whether the deduction is already logged. Matched case-insensitively with the @ filter,
    /// because a record filter here is case-sensitive while the Id being looked up has been through
    /// SearchKey -- which upper-cases, since an AL dictionary key is case-sensitive too. A
    /// case-sensitive match found nothing, and every part of a split was logged again on each run.
    /// </summary>
    local procedure DeductionExists(DeductionId: Text): Boolean
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
    begin
        // Concatenated rather than passed as a placeholder: SetFilter quotes a substituted value,
        // and the quoting defeats the @ -- the filter then matches nothing at all.
        AlvysDeduction.SetFilter(Id, '@' + CopyStr(DeductionId, 1, MaxStrLen(AlvysDeduction.Id)));
        exit(not AlvysDeduction.IsEmpty());
    end;

    local procedure LinkPaidDeductionsToStatements()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
    begin
        AlvysDeduction.SetRange("Is Paid", true);
        AlvysDeduction.SetRange("Settlement Applied", false);
        AlvysDeduction.SetRange("Split in Alvys", false);
        AlvysDeduction.SetFilter("Posted Document No.", '<>%1', '');
        AlvysDeduction.SetCutoffFilter(RunCutoffDate);
        LinkStatements(AlvysDeduction);
    end;

    /// <summary>
    /// Finds the settlement statement that paid each deduction in the set not yet linked to one,
    /// searching the statements of each owner operator involved. A deduction no statement lists --
    /// one marked paid in Alvys without a statement -- is left unlinked and posts on the work date,
    /// but only in a run whose search of its owner operator's statements worked: until then it is
    /// not known that no statement lists it.
    /// </summary>
    internal procedure LinkStatements(var AlvysDeduction: Record "BAASI Alvys Deduction")
    var
        Unlinked: Record "BAASI Alvys Deduction";
        Statements: JsonArray;
        EarliestDates: Dictionary of [Text, Date];
        OwnerOperatorId: Text;
        EarliestDate, DeductionDate : Date;
    begin
        Unlinked.CopyFilters(AlvysDeduction);
        Unlinked.SetRange("Statement No.", 0);
        Unlinked.SetFilter("Owner Operator Id", '<>%1', '');
        if not Unlinked.FindSet() then
            exit;
        repeat
            DeductionDate := Unlinked.Date;
            if DeductionDate = 0D then
                DeductionDate := WorkDate();
            if not EarliestDates.Get(Unlinked."Owner Operator Id", EarliestDate) or (DeductionDate < EarliestDate) then
                EarliestDates.Set(Unlinked."Owner Operator Id", DeductionDate);
        until Unlinked.Next() = 0;

        foreach OwnerOperatorId in EarliestDates.Keys() do
            if not AlvysUnavailable then
                if CollectStatements(OwnerOperatorId, EarliestDates.Get(OwnerOperatorId), Statements) then
                    StatementsLookedUp.Set(UpperCase(OwnerOperatorId), true);
        if not AlvysUnavailable then
            AlvysSalesMgt.StatementSearchWorked();
        MatchStatements(Unlinked, Statements);
    end;

    /// <summary>
    /// A statement's date is the end of the pay period it was generated for, which is chosen when it
    /// is generated and bears no fixed relation to the deduction's date: a statement dated nine
    /// months before the deduction it paid has been seen, and one dated weeks ahead of the day it
    /// was generated. So the range is wide on both sides, and kept affordable by asking for one
    /// owner operator's statements at a time.
    /// </summary>
    local procedure CollectStatements(OwnerOperatorId: Text; EarliestDeductionDate: Date; var Statements: JsonArray): Boolean
    var
        ResponseObj: JsonObject;
        ItemsArray: JsonArray;
        JsonTkn: JsonToken;
        ErrorText: Text;
        PageNo, Read, Total : Integer;
    begin
        repeat
            if not AlvysSalesMgt.SearchDriverStatements(OwnerOperatorId, CalcDate('<-1Y>', EarliestDeductionDate), CalcDate('<+1Y>', Today()), PageNo, SearchPageSize(), ResponseObj, ErrorText) then
                exit(AlvysCallFailed(ErrorText));
            if not ResponseObj.Get('Items', JsonTkn) then
                exit(true);
            ItemsArray := JsonTkn.AsArray();
            if ItemsArray.Count() = 0 then
                exit(true);
            Total := JsonMgt.GetJsonValueAsInteger(ResponseObj, 'Total');
            foreach JsonTkn in ItemsArray do begin
                Statements.Add(JsonTkn);
                Read += 1;
            end;
            PageNo += 1;
        until Read >= Total;
        exit(true);
    end;

    /// <summary>
    /// A statement line does not carry the Id of the deduction it paid, only its description and
    /// amount, so that is what a deduction is matched on, within its own owner operator's
    /// statements. The description names the posted invoice or the repair order, and a part of a
    /// split adds its "(part n)" to it, so it tells deductions apart; the amount guards against a
    /// description edited to match another. A line is used for one deduction only.
    ///
    /// The description Alvys has now is tried first, as the statement carries the text the
    /// deduction had when it was generated; the one Business Central sent covers a deduction the
    /// poll has not read a description for, and a statement generated before an edit.
    /// </summary>
    internal procedure MatchStatements(var AlvysDeduction: Record "BAASI Alvys Deduction"; var Statements: JsonArray)
    var
        Unlinked: Record "BAASI Alvys Deduction";
        StatementObj, DriverObj, LineObj, SubLineObj, AmountObj : JsonObject;
        StatementTkn, LineTkn, SubLineTkn, JsonTkn : JsonToken;
        LineKeys: List of [Text];
        StatementNos: List of [Integer];
        StatementDates: List of [Date];
        Used: List of [Boolean];
        EntryNos: List of [Integer];
        DriverId: Text;
        StatementNo, EntryNo, i : Integer;
        StatementDate: Date;
    begin
        foreach StatementTkn in Statements do begin
            StatementObj := StatementTkn.AsObject();
            StatementNo := JsonMgt.GetJsonValueAsInteger(StatementObj, 'Number');
            DriverId := '';
            if StatementObj.Get('Driver', JsonTkn) then begin
                DriverObj := JsonTkn.AsObject();
                DriverId := JsonMgt.GetJsonValueAsText(DriverObj, 'Id');
            end;
            if (StatementNo <> 0) and Evaluate(StatementDate, JsonMgt.GetJsonValueAsText(StatementObj, 'StatementDate'), 9) then
                if StatementObj.Get('LineItems', JsonTkn) then
                    foreach LineTkn in JsonTkn.AsArray() do begin
                        LineObj := LineTkn.AsObject();
                        if LineObj.Get('SubLines', JsonTkn) then
                            foreach SubLineTkn in JsonTkn.AsArray() do begin
                                SubLineObj := SubLineTkn.AsObject();
                                if SubLineObj.Get('Amount', JsonTkn) then begin
                                    AmountObj := JsonTkn.AsObject();
                                    LineKeys.Add(StatementLineKey(DriverId, JsonMgt.GetJsonValueAsText(SubLineObj, 'Description'), JsonMgt.GetJsonValueAsDecimal(AmountObj, 'Amount')));
                                    StatementNos.Add(StatementNo);
                                    StatementDates.Add(StatementDate);
                                    Used.Add(false);
                                end;
                            end;
                    end;
        end;
        if LineKeys.Count() = 0 then
            exit;

        // Gathered first: linking one takes it out of the Statement No. filter being read.
        Unlinked.CopyFilters(AlvysDeduction);
        Unlinked.SetRange("Statement No.", 0);
        if Unlinked.FindSet() then
            repeat
                EntryNos.Add(Unlinked."Entry No.");
            until Unlinked.Next() = 0;

        foreach EntryNo in EntryNos do
            if Unlinked.Get(EntryNo) then begin
                i := 0;
                if Unlinked."Alvys Description".Trim() <> '' then
                    i := UnusedLineIndex(LineKeys, Used, StatementLineKey(Unlinked."Owner Operator Id", Unlinked."Alvys Description", Unlinked.Amount));
                if i = 0 then
                    i := UnusedLineIndex(LineKeys, Used, StatementLineKey(Unlinked."Owner Operator Id", Unlinked.Description, Unlinked.Amount));
                if i <> 0 then begin
                    Used.Set(i, true);
                    Unlinked."Statement No." := StatementNos.Get(i);
                    Unlinked."Statement Date" := StatementDates.Get(i);
                    Unlinked.Modify(true);
                end;
            end;
    end;

    local procedure UnusedLineIndex(var LineKeys: List of [Text]; var Used: List of [Boolean]; LineKey: Text): Integer
    var
        i: Integer;
    begin
        for i := 1 to LineKeys.Count() do
            if not Used.Get(i) then
                if LineKeys.Get(i) = LineKey then
                    exit(i);
        exit(0);
    end;

    local procedure StatementLineKey(DriverId: Text; Description: Text; Amount: Decimal): Text
    begin
        exit(UpperCase(DriverId) + '|' + Description.Trim() + '|' + Format(Amount, 0, 9));
    end;

    local procedure ApplySettledDeductions()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        EntryNos: List of [Integer];
        EntryNo: Integer;
    begin
        AlvysDeduction.SetRange("Is Paid", true);
        AlvysDeduction.SetRange("Settlement Applied", false);
        // A deduction split in Alvys is settled by its parts, each of which is applied in its own
        // right, so applying it as well would pay the invoice down twice.
        AlvysDeduction.SetRange("Split in Alvys", false);
        AlvysDeduction.SetFilter("Posted Document No.", '<>%1', '');
        AlvysDeduction.SetCutoffFilter(RunCutoffDate);
        // Gathered before any is applied: applying one posts the batch when the setup asks for it,
        // and that commits underneath a record set still being read.
        if AlvysDeduction.FindSet() then
            repeat
                EntryNos.Add(AlvysDeduction."Entry No.");
            until AlvysDeduction.Next() = 0;

        foreach EntryNo in EntryNos do
            if AlvysDeduction.Get(EntryNo) then
                if not AwaitsStatementSearch(AlvysDeduction) then
                    if ScheduledRun then begin
                        ClearLastError();
                        Commit();
                        if not Codeunit.Run(Codeunit::"BAASI Apply Settled Deduction", AlvysDeduction) then
                            LogFailedSettlement(EntryNo, GetLastErrorText(), GetLastErrorCallStack());
                    end else
                        ApplySettledDeduction(AlvysDeduction);
    end;

    /// <summary>
    /// Whether the deduction has to wait for a run that searches its owner operator's statements
    /// successfully. Without a statement it would post on the work date, which is right only once it
    /// is known that no statement lists it. A deduction with no owner operator cannot be searched
    /// for at all and is not held.
    /// </summary>
    local procedure AwaitsStatementSearch(var AlvysDeduction: Record "BAASI Alvys Deduction"): Boolean
    begin
        if (AlvysDeduction."Statement No." <> 0) or (AlvysDeduction."Owner Operator Id" = '') then
            exit(false);
        exit(not StatementsLookedUp.ContainsKey(UpperCase(AlvysDeduction."Owner Operator Id")));
    end;

    /// <summary>
    /// Takes the settled deductions whose invoices are already closed out of the poll's work. Nothing
    /// is asked of Alvys for them, so this runs whether Alvys is reachable or not.
    /// </summary>
    local procedure SettleDeductionsOnClosedInvoices()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        EntryNos: List of [Integer];
        EntryNo: Integer;
    begin
        AlvysDeduction.SetRange("Is Paid", true);
        AlvysDeduction.SetRange("Settlement Applied", false);
        AlvysDeduction.SetRange("Split in Alvys", false);
        AlvysDeduction.SetFilter("Posted Document No.", '<>%1', '');
        AlvysDeduction.SetCutoffFilter(RunCutoffDate);
        // Gathered first: settling one takes it out of the Settlement Applied filter being read.
        if AlvysDeduction.FindSet() then
            repeat
                EntryNos.Add(AlvysDeduction."Entry No.");
            until AlvysDeduction.Next() = 0;
        foreach EntryNo in EntryNos do
            if AlvysDeduction.Get(EntryNo) then
                SettleOnClosedInvoice(AlvysDeduction);
    end;

    /// <summary>
    /// A deduction whose posted invoice was already closed, paid by hand or cancelled, has nothing
    /// left to be applied to; applying it would be refused on every run for good. It counts as
    /// settled: marked applied with nothing written to the journal, and logged once so someone can
    /// check how the invoice was closed, as Alvys has taken the deduction from the owner operator
    /// as well. Returns whether the invoice is closed.
    /// </summary>
    local procedure SettleOnClosedInvoice(var AlvysDeduction: Record "BAASI Alvys Deduction"): Boolean
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        if AlvysDeduction."Invoice Already Closed" then
            exit(true);
        if not SalesInvHeader.Get(AlvysDeduction."Posted Document No.") then
            exit(false);
        SalesInvHeader.CalcFields(Closed);
        if not SalesInvHeader.Closed then
            exit(false);

        AlvysDeduction."Invoice Already Closed" := true;
        AlvysDeduction."Settlement Applied" := true;
        AlvysDeduction."Settlement Applied At" := CurrentDateTime();
        AlvysDeduction."Remaining Amount" := 0;
        AlvysDeduction.Modify(true);
        AlvysSalesMgt.UpdateSplitDeduction(AlvysDeduction."Entry No.");

        AlvysEntry.Init();
        AlvysSalesMgt.PrepareFailedSettlementEntry(AlvysEntry, AlvysDeduction, SettlementDate(AlvysDeduction), InvoiceClosedNotice(AlvysDeduction), '', 'GET', 'deductions/search');
        AlvysSalesMgt.InsertSettlementEntry(AlvysEntry);
        exit(true);
    end;

    local procedure InvoiceClosedNotice(var AlvysDeduction: Record "BAASI Alvys Deduction"): Text
    begin
        exit(StrSubstNo(InvoiceAlreadyClosedMsg, AlvysDeduction."Posted Document No.", AlvysDeduction.Id));
    end;

    /// <summary>
    /// Records a settlement an error stopped outright, for a scheduled run that has swallowed it to
    /// stay alive. The failure rolled its own attempt back, so the entry is committed to survive
    /// whatever the rest of the run does. The deduction keeps Settlement Applied false and is left
    /// for the next poll to try again.
    /// </summary>
    local procedure LogFailedSettlement(EntryNo: Integer; ErrorText: Text; ErrorStack: Text)
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        if not AlvysDeduction.Get(EntryNo) then
            exit;
        AlvysEntry.Init();
        AlvysSalesMgt.PrepareFailedSettlementEntry(AlvysEntry, AlvysDeduction, SettlementDate(AlvysDeduction), ErrorText, ErrorStack, 'GET', 'deductions/search');
        AlvysSalesMgt.InsertSettlementEntry(AlvysEntry);
        Commit();
    end;

    /// <summary>
    /// Only a settlement that went through is marked applied; one that did not is left for the next
    /// run to try again.
    /// </summary>
    internal procedure ApplySettledDeduction(var AlvysDeduction: Record "BAASI Alvys Deduction"): Text
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        TestPaymentNotReversed(AlvysDeduction);
        if SettleOnClosedInvoice(AlvysDeduction) then
            exit(InvoiceClosedNotice(AlvysDeduction));
        AlvysEntry.Init();
        AlvysSalesMgt.PrepareApplyDeductionEntry(AlvysEntry, AlvysDeduction, SettlementDate(AlvysDeduction), 'GET', 'deductions/search');
        AlvysSalesMgt.InsertSettlementEntry(AlvysEntry);

        exit(AlvysEntry."Error Message");
    end;

    /// <summary>
    /// What the Apply Settled Deduction action on the Alvys Deductions page refuses before it asks
    /// Alvys for anything.
    /// </summary>
    internal procedure TestCanApplyByHand(var AlvysDeduction: Record "BAASI Alvys Deduction")
    begin
        AlvysDeduction.TestField("Is Paid", true);
        // A split deduction no longer exists in Alvys; its parts carry the settlement.
        AlvysDeduction.TestField("Split in Alvys", false);
        TestPaymentNotReversed(AlvysDeduction);
        AlvysDeduction.TestField("Settlement Posted", false);
        AlvysDeduction.TestField("Posted Document No.");
    end;

    /// <summary>
    /// An unapply leaves the deduction's settlement unposted, but the payment that was unapplied
    /// still stands as an open credit on the customer, so a new settlement line would pay the
    /// invoice twice. Read from the table: the page can still show the deduction as it was before
    /// the unapply.
    /// </summary>
    local procedure TestPaymentNotReversed(var AlvysDeduction: Record "BAASI Alvys Deduction")
    var
        AlvysDeduction2: Record "BAASI Alvys Deduction";
    begin
        AlvysDeduction2.SetLoadFields("Payment Reversed", "Posted Document No.");
        if not AlvysDeduction2.Get(AlvysDeduction."Entry No.") then
            AlvysDeduction2 := AlvysDeduction;
        if AlvysDeduction2."Payment Reversed" then
            Error(PaymentReversedErr, AlvysDeduction2."Posted Document No.");
    end;

    /// <summary>
    /// The date the payment posts on: the date of the statement that paid the deduction, or the work
    /// date of the run applying it when no statement lists it. Never earlier than the invoice,
    /// though: Business Central will not apply a payment to an invoice posted after it, and a
    /// statement can be generated for a pay period that ended before the invoice was posted.
    /// </summary>
    local procedure SettlementDate(var AlvysDeduction: Record "BAASI Alvys Deduction") PostingDate: Date
    var
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        PostingDate := AlvysDeduction."Statement Date";
        if PostingDate = 0D then
            PostingDate := WorkDate();
        if SalesInvHeader.Get(AlvysDeduction."Posted Document No.") then
            if PostingDate < SalesInvHeader."Posting Date" then
                PostingDate := SalesInvHeader."Posting Date";
    end;

    /// <summary>
    /// The setup's "Ignore Deductions Before" date. The poll leaves deductions dated before it
    /// alone; it is blank when there is no cutoff.
    /// </summary>
    internal procedure DeductionCutoffDate(): Date
    var
        AlvysSalesSetup: Record "BAASI Alvys Sales Setup";
    begin
        if AlvysSalesSetup.Get() then
            exit(AlvysSalesSetup."Deduction Cutoff Date");
        exit(0D);
    end;

    local procedure SearchKey(DeductionId: Text): Text
    begin
        exit(UpperCase(DeductionId));
    end;

    local procedure SearchPageSize(): Integer
    begin
        exit(100);
    end;

    var
        AlvysSalesMgt: Codeunit "BAASI Alvys Sales Mgt.";
        JsonMgt: Codeunit "BAAPI Json Mgt.";
        // Upper-cased owner operator Ids whose statements this run searched successfully.
        StatementsLookedUp: Dictionary of [Text, Boolean];
        ScheduledRun, AlvysUnavailable : Boolean;
        // The setup's "Ignore Deductions Before", read once per run.
        RunCutoffDate: Date;
        PaymentReversedErr: Label 'The payment for this deduction was unapplied or reversed. Re-apply the original payment to sales invoice %1 (Apply Entries), or, only if that payment was reversed, post a new payment for the invoice by hand.', Comment = '%1 = Posted Sales Invoice No.';
        InvoiceAlreadyClosedMsg: Label 'Sales Invoice %1 was already closed when Alvys settled deduction %2, so the settlement counts as done and nothing was written to the payment journal. Check how the invoice was closed: Alvys has taken the deduction from the owner operator as well.', Comment = '%1 = Posted Sales Invoice No., %2 = Deduction Id';
}
