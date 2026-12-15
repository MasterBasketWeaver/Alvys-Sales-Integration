codeunit 89978 "BAASIT Alvys Cutoff Tests"
{
    // [FEATURE] [Alvys Sales Integration] [Settlement Poll] [Ignore Deductions Before]
    //
    // The setup's "Ignore Deductions Before" keeps deductions that never settle in Alvys from
    // holding the start of the deduction search back for good: the poll leaves deductions dated
    // before it alone. The tests set the cutoff themselves and put the company's own value back
    // straight after the code under test has run, before any assert, as the no-rollback runner
    // would otherwise leave theirs in the setup. Their deductions are removed again for the same
    // reason.
    //
    // Not part of the PRODUCTION suite (see "BAASIT Test Run Mgt.".SuiteCodeunits): one runs the
    // poll as the job queue does, over the company's own deductions.

#if not PRODUCTION
    Subtype = Test;
    TestPermissions = Disabled;
#endif

#if not PRODUCTION
    [Test]
#endif
    procedure NewSetupStartsWithTheInitialCutoff()
    var
        TempAlvysSetup: Record "BAASI Alvys Sales Setup" temporary;
    begin
        // [SCENARIO] A setup created after the install starts with the cutoff the user chose.
        Initialize();

        // [WHEN] A setup is inserted without a cutoff
        TempAlvysSetup.Init();
        TempAlvysSetup.Insert(true);

        // [THEN] It has the initial cutoff
        Assert.AreEqual(20261001D, TempAlvysSetup."Deduction Cutoff Date", 'A new setup should start with the initial cutoff.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure InitialCutoffIsSetOnlyWhereBlank()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        WasSet, WasSetAgain : Boolean;
        CutoffAfterFirst, CutoffAfterSecond : Date;
    begin
        // [SCENARIO] The install and the upgrade give an existing setup the initial cutoff where it
        // has none, and leave a cutoff someone chose alone.
        Initialize();

        // [WHEN] The initial cutoff is set on a setup without one, and on one with its own
        SetCutoff(0D);
        WasSet := AlvysSetup.SetInitialDeductionCutoffDate();
        AlvysSetup.Get();
        CutoffAfterFirst := AlvysSetup."Deduction Cutoff Date";
        SetCutoff(WorkDate());
        WasSetAgain := AlvysSetup.SetInitialDeductionCutoffDate();
        AlvysSetup.Get();
        CutoffAfterSecond := AlvysSetup."Deduction Cutoff Date";
        SetCutoff(CompanyCutoffDate);

        // [THEN] Only the blank one was set, to the initial cutoff
        Assert.IsTrue(WasSet, 'A setup without a cutoff should be given one.');
        Assert.AreEqual(20261001D, CutoffAfterFirst, 'A setup without a cutoff should get the initial cutoff.');
        Assert.IsFalse(WasSetAgain, 'A cutoff someone chose should be left alone.');
        Assert.AreEqual(WorkDate(), CutoffAfterSecond, 'A cutoff someone chose should be kept.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure CutoffFilterLeavesOutOnlyDeductionsBeforeIt()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        Before, OnCutoff, Dateless : Record "BAASI Alvys Deduction";
        CutoffDate: Date;
    begin
        // [SCENARIO] A cutoff leaves out the deductions dated before it, and nothing else; a blank
        // cutoff leaves every deduction in.
        Initialize();
        CutoffDate := WorkDate();

        // [GIVEN] Deductions dated before the cutoff, on it, and with no date
        LoggedDeduction(MissingInvoiceNoTok, false, 0, CalcDate('<-1D>', CutoffDate), Before);
        LoggedDeduction(MissingInvoiceNoTok, false, 0, CutoffDate, OnCutoff);
        LoggedDeduction(MissingInvoiceNoTok, false, 0, 0D, Dateless);

        // [WHEN] The deductions are filtered on the cutoff
        OwnDeductions(AlvysDeduction);
        AlvysDeduction.SetCutoffFilter(CutoffDate);

        // [THEN] Only the one before it is left out
        Assert.AreEqual(2, AlvysDeduction.Count(), 'Only the deduction before the cutoff should be left out.');
        AlvysDeduction.SetRange("Entry No.", Before."Entry No.");
        Assert.IsTrue(AlvysDeduction.IsEmpty(), 'The deduction before the cutoff should be left out.');

        // [WHEN] The cutoff is blank
        OwnDeductions(AlvysDeduction);
        AlvysDeduction.SetCutoffFilter(0D);

        // [THEN] Every deduction is in
        Assert.AreEqual(3, AlvysDeduction.Count(), 'A blank cutoff should leave every deduction in.');

        DeleteDeduction(Before);
        DeleteDeduction(OnCutoff);
        DeleteDeduction(Dateless);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SearchStartsNoEarlierThanTheCutoff()
    var
        Before, After : Record "BAASI Alvys Deduction";
        CutoffDate, StartWithCutoff, StartWithoutCutoff : Date;
    begin
        // [SCENARIO] The deduction search starts at the earliest waiting deduction. One dated
        // before the cutoff does not pull the start back; without a cutoff it does.
        Initialize();
        CutoffDate := CalcDate('<-10D>', WorkDate());

        // [GIVEN] Unpaid deductions dated before the cutoff and after it
        LoggedDeduction(MissingInvoiceNoTok, false, 0, CalcDate('<-30D>', CutoffDate), Before);
        LoggedDeduction(MissingInvoiceNoTok, false, 0, CalcDate('<+5D>', CutoffDate), After);

        // [WHEN] The poll works out where the search starts, with and without the cutoff
        StartWithCutoff := AlvysSettlementPoll.DeductionSearchStart(CutoffDate);
        StartWithoutCutoff := AlvysSettlementPoll.DeductionSearchStart(0D);

        // [THEN] With the cutoff it starts on or after the cutoff and no later than the deduction
        // after it; without, no later than the deduction before it
        Assert.IsTrue(StartWithCutoff >= CutoffDate, StrSubstNo('The search should start no earlier than the cutoff %1, not %2.', CutoffDate, StartWithCutoff));
        Assert.IsTrue(StartWithCutoff <= After.Date, StrSubstNo('The search should cover the deduction dated %1, not start %2.', After.Date, StartWithCutoff));
        Assert.IsTrue((StartWithoutCutoff <> 0D) and (StartWithoutCutoff <= Before.Date), StrSubstNo('Without a cutoff the search should cover the deduction dated %1, not start %2.', Before.Date, StartWithoutCutoff));

        DeleteDeduction(Before);
        DeleteDeduction(After);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure RefreshLeavesDeductionsBeforeTheCutoffAlone()
    var
        Before, After : Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        CutoffDate: Date;
    begin
        // [SCENARIO] The search starts at the cutoff, so it does not return a deduction dated
        // before it. Such a deduction is not refreshed, nor taken for one split in Alvys because
        // the search left it out; one after the cutoff is refreshed as before.
        Initialize();
        CutoffDate := WorkDate();

        // [GIVEN] Unpaid deductions before and after the cutoff. The search returns the one after
        // it paid, and in place of the one before it another deduction of its group, which would
        // be logged as its split part
        LoggedDeduction(MissingInvoiceNoTok, false, 0, CalcDate('<-1D>', CutoffDate), Before);
        LoggedDeduction(MissingInvoiceNoTok, false, 0, CutoffDate, After);
        AddSearchItem(Items, After.Id, After."Group Id", After.Amount, true);
        AddSearchItem(Items, AlvysStyleId(), Before."Group Id", Before.Amount, true);

        // [WHEN] The poll reads the search with the cutoff
        AlvysSettlementPoll.RefreshFromSearch(Items, CutoffDate);

        // [THEN] The one after the cutoff is paid; the one before it is untouched
        After.Get(After."Entry No.");
        Assert.IsTrue(After."Is Paid", 'A deduction after the cutoff should be refreshed from the search.');
        Before.Get(Before."Entry No.");
        Assert.IsFalse(Before."Is Paid", 'A deduction before the cutoff should not be refreshed.');
        Assert.IsFalse(Before."Split in Alvys", 'A deduction before the cutoff should not be taken for a split.');
        SplitPart.SetRange("Split From Entry No.", Before."Entry No.");
        Assert.IsTrue(SplitPart.IsEmpty(), 'No split part should be logged for a deduction before the cutoff.');

        // [WHEN] The poll reads the same search without a cutoff
        AlvysSettlementPoll.RefreshFromSearch(Items, 0D);

        // [THEN] The one before is no longer left alone: missing from the search, it is taken for a split
        Before.Get(Before."Entry No.");
        Assert.IsTrue(Before."Split in Alvys", 'Without a cutoff, a deduction missing from the search should be taken for a split.');

        if SplitPart.FindSet() then
            repeat
                DeleteDeduction(SplitPart);
            until SplitPart.Next() = 0;
        DeleteDeduction(Before);
        DeleteDeduction(After);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure PollLeavesSettledDeductionsBeforeTheCutoffAlone()
    var
        BeforeClosed, AfterClosed, BeforeLinked, AfterLinked : Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        ClosedInvoiceNo: Code[20];
        CutoffDate: Date;
        Succeeded: Boolean;
    begin
        // [SCENARIO] The poll does not apply a settled deduction dated before the cutoff, nor
        // count one on a closed invoice as settled. Both need nothing from Alvys, so the poll runs
        // as the job queue does with a token Alvys refuses: whatever it would search for fails
        // and is logged, and the rest of the run goes on.
        Initialize();
        CutoffDate := WorkDate();
        ClosedInvoiceNo := ClosedPostedInvoiceNo();

        // [GIVEN] Settled deductions before the cutoff and on it: one pair on a closed invoice,
        // one pair linked to a statement on an invoice that does not exist, so applying either is
        // logged
        LoggedDeduction(ClosedInvoiceNo, true, 0, CalcDate('<-1D>', CutoffDate), BeforeClosed);
        LoggedDeduction(ClosedInvoiceNo, true, 0, CutoffDate, AfterClosed);
        LoggedDeduction(MissingInvoiceNoTok, true, LinkedStatementNo(), CalcDate('<-1D>', CutoffDate), BeforeLinked);
        LoggedDeduction(MissingInvoiceNoTok, true, LinkedStatementNo(), CutoffDate, AfterLinked);

        // [WHEN] The poll runs with the cutoff
        SetCutoff(CutoffDate);
        SetRefusedToken();
        Commit();
        ClearLastError();
        Succeeded := Codeunit.Run(Codeunit::"BAASI Alvys Settlement Poll");
        ClearToken();
        SetCutoff(CompanyCutoffDate);
        Commit();

        // [THEN] The deductions before the cutoff were left alone; the ones on it were dealt with
        Assert.IsTrue(Succeeded, StrSubstNo('A scheduled poll should end normally: %1', GetLastErrorText()));
        BeforeClosed.Get(BeforeClosed."Entry No.");
        Assert.IsFalse(BeforeClosed."Settlement Applied", 'A deduction before the cutoff on a closed invoice should be left alone.');
        AfterClosed.Get(AfterClosed."Entry No.");
        Assert.IsTrue(AfterClosed."Invoice Already Closed", 'A deduction on the cutoff on a closed invoice should count as settled.');
        AlvysEntry.SetRange("Deduction Id", BeforeLinked.Id);
        Assert.IsTrue(AlvysEntry.IsEmpty(), 'A deduction before the cutoff should not be applied.');
        AlvysEntry.SetRange("Deduction Id", AfterLinked.Id);
        Assert.IsFalse(AlvysEntry.IsEmpty(), 'A deduction on the cutoff linked to its statement should be applied.');

        DeleteDeduction(BeforeClosed);
        DeleteDeduction(AfterClosed);
        DeleteDeduction(BeforeLinked);
        DeleteDeduction(AfterLinked);
        ResolveRefusedCalls();
    end;

    /// <summary>
    /// Closes the failure entries the refused token opened, so the test leaves no open failure
    /// behind. Under the no-rollback runner this closes a real open entry for those calls too; the
    /// next real failure opens a new one.
    /// </summary>
    local procedure ResolveRefusedCalls()
    var
        AlvysSalesMgt: Codeunit "BAASI Alvys Sales Mgt.";
    begin
        AlvysSalesMgt.MarkCallWorked('POST', DeductionSearchPathTok);
        AlvysSalesMgt.MarkCallWorked('POST', StatementSearchPathTok);
        Commit();
    end;

    local procedure SetCutoff(CutoffDate: Date)
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
    begin
        AlvysSetup.Get();
        AlvysSetup."Deduction Cutoff Date" := CutoffDate;
        AlvysSetup.Modify();
    end;

    local procedure SetRefusedToken()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
    begin
        AlvysSetup.Get();
        AlvysSetup.SetAccessToken(RefusedTokenTok);
        AlvysSetup."Access Token Expiry Date" := CurrentDateTime() + RefusedTokenLifetime();
        AlvysSetup.Modify();
    end;

    local procedure ClearToken()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
    begin
        AlvysSetup.Get();
        AlvysSetup.SetAccessToken('');
        AlvysSetup."Access Token Expiry Date" := 0DT;
        AlvysSetup.Modify();
    end;

    local procedure RefusedTokenLifetime(): Duration
    begin
        // Long enough for one run; ClearToken removes it straight after.
        exit(60 * 60 * 1000);
    end;

    /// <summary>
    /// A deduction logged against a posted invoice number without raising it in Alvys.
    /// </summary>
    local procedure LoggedDeduction(PostedDocumentNo: Code[20]; IsPaid: Boolean; StatementNo: Integer; DeductionDate: Date; var AlvysDeduction: Record "BAASI Alvys Deduction")
    var
        AlvysDeduction2: Record "BAASI Alvys Deduction";
        EntryNo: Integer;
    begin
        if AlvysDeduction2.FindLast() then
            EntryNo := AlvysDeduction2."Entry No.";
        AlvysDeduction.Init();
        AlvysDeduction."Entry No." := EntryNo + 1;
        AlvysDeduction.Id := CopyStr(AlvysStyleId(), 1, MaxStrLen(AlvysDeduction.Id));
        AlvysDeduction."Group Id" := CopyStr(AlvysStyleId(), 1, MaxStrLen(AlvysDeduction."Group Id"));
        AlvysDeduction.Description := CopyStr(StrSubstNo(DescriptionTok, AlvysDeduction.Id), 1, MaxStrLen(AlvysDeduction.Description));
        AlvysDeduction."Alvys Description" := AlvysDeduction.Description;
        AlvysDeduction.Amount := -1.25;
        AlvysDeduction."Remaining Amount" := AlvysDeduction.Amount;
        AlvysDeduction.Date := DeductionDate;
        AlvysDeduction."Is Paid" := IsPaid;
        AlvysDeduction."Truck Number" := TruckNumberTok;
        AlvysDeduction."Owner Operator Id" := OwnerOperatorTok;
        AlvysDeduction."Document Type" := AlvysDeduction."Document Type"::"Sales Invoice";
        AlvysDeduction."Posted Document No." := PostedDocumentNo;
        if StatementNo <> 0 then begin
            AlvysDeduction."Statement No." := StatementNo;
            AlvysDeduction."Statement Date" := WorkDate();
        end;
        AlvysDeduction.Insert(true);
    end;

    local procedure AddSearchItem(var Items: JsonArray; Id: Text; GroupId: Text; Amount: Decimal; IsPaid: Boolean)
    var
        ItemObj, AmountObj : JsonObject;
    begin
        AmountObj.Add('Amount', Amount);
        AmountObj.Add('Currency', 840);
        ItemObj.Add('Id', Id);
        ItemObj.Add('Type', 'Deduction');
        ItemObj.Add('GroupId', GroupId);
        ItemObj.Add('Amount', AmountObj);
        ItemObj.Add('IsPaid', IsPaid);
        Items.Add(ItemObj);
    end;

    /// <summary>
    /// Removed again even though test isolation would roll it back: the no-rollback runner keeps
    /// it, and an unpaid deduction left behind would hold the poll's search window open.
    /// </summary>
    local procedure DeleteDeduction(var AlvysDeduction: Record "BAASI Alvys Deduction")
    var
        AlvysDeduction2: Record "BAASI Alvys Deduction";
    begin
        if AlvysDeduction2.Get(AlvysDeduction."Entry No.") then
            AlvysDeduction2.Delete();
        Commit();
    end;

    local procedure OwnDeductions(var AlvysDeduction: Record "BAASI Alvys Deduction")
    begin
        AlvysDeduction.Reset();
        AlvysDeduction.SetFilter("Entry No.", '>%1', TestStartEntryNo);
        AlvysDeduction.SetRange("Truck Number", TruckNumberTok);
    end;

    local procedure AlvysStyleId(): Text
    begin
        exit(LowerCase(DelChr(Format(CreateGuid()), '=', '{}')));
    end;

    local procedure ClosedPostedInvoiceNo(): Code[20]
    var
        CustLedgEntry: Record "Cust. Ledger Entry";
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        CustLedgEntry.SetRange("Document Type", CustLedgEntry."Document Type"::Invoice);
        CustLedgEntry.SetRange(Open, false);
        if CustLedgEntry.FindSet() then
            repeat
                if SalesInvHeader.Get(CustLedgEntry."Document No.") then
                    exit(SalesInvHeader."No.");
            until CustLedgEntry.Next() = 0;
        Assert.Fail('The company needs a closed posted sales invoice for the closed invoice tests.');
    end;

    local procedure LinkedStatementNo(): Integer
    begin
        exit(990021);
    end;

    /// <summary>
    /// Checks the setup the tests read and remembers the company's own cutoff, which every test
    /// puts back. The credentials are read, never written, to keep them out of source.
    /// </summary>
    local procedure Initialize()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        AlvysDeduction: Record "BAASI Alvys Deduction";
    begin
        AlvysSetup.Get();
        AlvysSetup.TestField("Integration URL");
        AlvysSetup.TestField("Client ID");
        AlvysSetup.TestField("Client Secret");
        if not IsInitialized then begin
            CompanyCutoffDate := AlvysSetup."Deduction Cutoff Date";
            IsInitialized := true;
        end;
        SetCutoff(CompanyCutoffDate);
        ClearToken();
        Clear(AlvysSettlementPoll);
        if AlvysDeduction.FindLast() then
            TestStartEntryNo := AlvysDeduction."Entry No."
        else
            TestStartEntryNo := 0;
    end;

    var
        Assert: Codeunit "BAASIT Assert";
        AlvysSettlementPoll: Codeunit "BAASI Alvys Settlement Poll";
        CompanyCutoffDate: Date;
        IsInitialized: Boolean;
        TestStartEntryNo: Integer;
        RefusedTokenTok: Label 'refused-by-alvys', Locked = true;
        DeductionSearchPathTok: Label 'deductions/search', Locked = true;
        StatementSearchPathTok: Label 'driver-settlement-statements/search', Locked = true;
        MissingInvoiceNoTok: Label 'BAASIT-NOSUCHINV', Locked = true;
        DescriptionTok: Label 'BC test app - cutoff %1', Locked = true;
        TruckNumberTok: Label 'BAASIT-CUTOFF', Locked = true;
        OwnerOperatorTok: Label 'DRTEST0000000000000002', Locked = true;
}
