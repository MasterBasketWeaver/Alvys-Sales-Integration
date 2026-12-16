codeunit 80808 "BAASI Payment Reversal Mgt."
{
    // A settled Alvys deduction has been taken from the owner operator's pay, and the Alvys API
    // cannot take it back. When the payment on its invoice is unapplied or reversed in Business
    // Central, the user is warned first, and once it posts the deduction is flagged and an Alvys
    // sales entry says what to do. Closing the invoice again clears the flag.
    //
    // The bookkeeping runs inside the posting transaction, so a posting that rolls back (a preview
    // included) leaves nothing behind, and every part of it is wrapped in a try function: posting
    // must never fail because of it.

    Permissions = tabledata "BAASI Alvys Deduction" = RM,
                  tabledata "BAASI Alvys Sales Entry" = RIM;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"CustEntry-Apply Posted Entries", OnBeforePostUnApplyCustomerCommit, '', true, true)]
    local procedure CustEntryApplyPostedEntriesOnBeforePostUnApplyCustomerCommit(var HideProgressWindow: Boolean; PreviewMode: Boolean; DetailedCustLedgEntry2: Record "Detailed Cust. Ledg. Entry"; DocNo: Code[20]; PostingDate: Date; CommitChanges: Boolean; var IsHandled: Boolean)
    var
        WarningText: Text;
    begin
        if IsHandled or PreviewMode or not GuiAllowed() then
            exit;
        if not TryUnapplyWarning(DetailedCustLedgEntry2, WarningText) then
            exit;
        if WarningText = '' then
            exit;
        // IsHandled would make the Unapply Customer Entries page report the entries as unapplied.
        if not Confirm(WarningText, false) then
            Error('');
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Reversal-Post", OnRunOnAfterConfirm, '', true, true)]
    local procedure ReversalPostOnRunOnAfterConfirm(var ReversalEntry: Record "Reversal Entry"; var Handled: Boolean; PrintRegister: Boolean; HideDialog: Boolean)
    var
        PaymentEntryNos: List of [Integer];
        PaymentEntryNo: Integer;
        WarningText: Text;
    begin
        if Handled or HideDialog or not GuiAllowed() then
            exit;
        if not TryReversedPaymentEntryNos(ReversalEntry, PaymentEntryNos) then
            exit;
        foreach PaymentEntryNo in PaymentEntryNos do
            if TryReversalWarning(PaymentEntryNo, WarningText) then
                if WarningText <> '' then
                    if not Confirm(WarningText, false) then begin
                        Handled := true;
                        exit;
                    end;
    end;

    // Raised for each detailed entry being unapplied, once its ledger entry has been reopened.
    // Every unapplication goes through here, whatever started it.
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Gen. Jnl.-Post Line", OnUnapplyCustLedgEntryOnAfterUpdateCustLedgEntry, '', true, true)]
    local procedure GenJnlPostLineOnUnapplyCustLedgEntryOnAfterUpdateCustLedgEntry(var GenJournalLine: Record "Gen. Journal Line"; DetailedCustLedgEntry: Record "Detailed Cust. Ledg. Entry"; var NewDetailedCustLedgEntry: Record "Detailed Cust. Ledg. Entry"; CustomerPostingGroup: Record "Customer Posting Group"; var GLEntry: Record "G/L Entry")
    begin
        if DetailedCustLedgEntry."Entry Type" <> DetailedCustLedgEntry."Entry Type"::Application then
            exit;
        if DetailedCustLedgEntry."Initial Document Type" <> DetailedCustLedgEntry."Initial Document Type"::Invoice then
            exit;
        if TryMarkUnappliedInvoice(DetailedCustLedgEntry) then;
    end;

    // A reversal never reopens an invoice itself (Business Central refuses to reverse a payment that
    // is still applied), but the payment it reverses was unapplied from one first.
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Reversal-Post", OnRunOnBeforeDeleteAll, '', true, true)]
    local procedure ReversalPostOnRunOnBeforeDeleteAll(var ReversalEntry: Record "Reversal Entry"; Number: Integer)
    var
        PaymentEntryNos: List of [Integer];
        PaymentEntryNo: Integer;
    begin
        if not TryReversedPaymentEntryNos(ReversalEntry, PaymentEntryNos) then
            exit;
        foreach PaymentEntryNo in PaymentEntryNos do
            if TryMarkReversedPayment(PaymentEntryNo) then;
    end;

    // Every application that closes an invoice modifies its ledger entry, whether a journal, Apply
    // Entries, a bank deposit or a payment reconciliation posted it.
    [EventSubscriber(ObjectType::Table, Database::"Cust. Ledger Entry", OnAfterModifyEvent, '', true, true)]
    local procedure CustLedgerEntryOnAfterModify(var Rec: Record "Cust. Ledger Entry"; var xRec: Record "Cust. Ledger Entry"; RunTrigger: Boolean)
    begin
        if Rec.IsTemporary() then
            exit;
        if Rec."Document Type" <> Rec."Document Type"::Invoice then
            exit;
        if Rec.Open then
            exit;
        if TryClearClosedInvoice(Rec."Document No.") then;
    end;

    /// <summary>
    /// The warning shown before the application is unapplied, or blank when no invoice in it has a
    /// settled Alvys deduction or no payment takes part in it.
    /// </summary>
    internal procedure UnapplyWarning(DetailedCustLedgEntry: Record "Detailed Cust. Ledg. Entry"): Text
    var
        TempSettledDeduction: Record "BAASI Alvys Deduction" temporary;
        InvoiceEntryNos: List of [Integer];
        InvoiceEntryNo: Integer;
        PaymentNo: Code[20];
    begin
        PaymentNo := TransactionPaymentNo(DetailedCustLedgEntry);
        if PaymentNo = '' then
            exit('');
        AddTransactionInvoices(DetailedCustLedgEntry, InvoiceEntryNos);
        foreach InvoiceEntryNo in InvoiceEntryNos do
            AddSettledDeductions(InvoiceEntryNo, TempSettledDeduction);
        exit(WarningText(PaymentNo, TempSettledDeduction, true));
    end;

    /// <summary>
    /// The warning shown before the payment is reversed, or blank when no invoice it was ever
    /// applied to has a settled Alvys deduction.
    /// </summary>
    internal procedure ReversalWarning(PaymentEntryNo: Integer): Text
    var
        PaymentEntry: Record "Cust. Ledger Entry";
        TempSettledDeduction: Record "BAASI Alvys Deduction" temporary;
        InvoiceEntryNo: Integer;
    begin
        PaymentEntry.SetLoadFields("Document No.");
        if not PaymentEntry.Get(PaymentEntryNo) then
            exit('');
        foreach InvoiceEntryNo in PaymentInvoiceEntryNos(PaymentEntryNo) do
            AddSettledDeductions(InvoiceEntryNo, TempSettledDeduction);
        exit(WarningText(PaymentEntry."Document No.", TempSettledDeduction, false));
    end;

    /// <summary>
    /// Builds the warning for the payment from the settled deductions found on its invoices: the
    /// one-invoice text names the invoice, the several-invoices text lists each invoice with its
    /// deducted amount and truck. Blank when there are no deductions.
    /// </summary>
    internal procedure WarningText(PaymentNo: Code[20]; var TempSettledDeduction: Record "BAASI Alvys Deduction" temporary; Unapply: Boolean): Text
    var
        InvoiceLines: List of [Text];
        InvoiceNo: Code[20];
        Truck: Text;
        InvoiceAmount: Decimal;
    begin
        TempSettledDeduction.Reset();
        TempSettledDeduction.SetCurrentKey("Posted Document No.");
        if not TempSettledDeduction.FindSet() then
            exit('');
        InvoiceNo := TempSettledDeduction."Posted Document No.";
        repeat
            if TempSettledDeduction."Posted Document No." <> InvoiceNo then begin
                InvoiceLines.Add(StrSubstNo(InvoiceLineTxt, InvoiceNo, FormatAmount(InvoiceAmount), Truck));
                InvoiceNo := TempSettledDeduction."Posted Document No.";
                InvoiceAmount := 0;
                Truck := '';
            end;
            InvoiceAmount += Abs(TempSettledDeduction.Amount);
            if Truck = '' then
                Truck := DeductionTruck(TempSettledDeduction);
        until TempSettledDeduction.Next() = 0;
        InvoiceLines.Add(StrSubstNo(InvoiceLineTxt, InvoiceNo, FormatAmount(InvoiceAmount), Truck));

        if InvoiceLines.Count() = 1 then begin
            if Unapply then
                exit(StrSubstNo(UnapplyOneInvoiceQst, PaymentNo, InvoiceNo));
            exit(StrSubstNo(ReverseOneInvoiceQst, PaymentNo, InvoiceNo));
        end;
        if Unapply then
            exit(StrSubstNo(UnapplyInvoicesQst, PaymentNo, JoinLines(InvoiceLines)));
        exit(StrSubstNo(ReverseInvoicesQst, PaymentNo, JoinLines(InvoiceLines)));
    end;

    [TryFunction]
    local procedure TryUnapplyWarning(DetailedCustLedgEntry: Record "Detailed Cust. Ledg. Entry"; var Warning: Text)
    begin
        Warning := UnapplyWarning(DetailedCustLedgEntry);
    end;

    [TryFunction]
    local procedure TryReversalWarning(PaymentEntryNo: Integer; var Warning: Text)
    begin
        Warning := ReversalWarning(PaymentEntryNo);
    end;

    [TryFunction]
    local procedure TryReversedPaymentEntryNos(var ReversalEntry: Record "Reversal Entry"; var PaymentEntryNos: List of [Integer])
    var
        TempReversalEntry: Record "Reversal Entry" temporary;
        ReversalEntry2: Record "Reversal Entry";
    begin
        // Read through a second record so the filters Reversal-Post goes on to use stay untouched.
        if ReversalEntry.IsTemporary() then begin
            TempReversalEntry.Copy(ReversalEntry, true);
            AddReversedPaymentEntryNos(TempReversalEntry, PaymentEntryNos);
        end else begin
            ReversalEntry2.Copy(ReversalEntry);
            AddReversedPaymentEntryNos(ReversalEntry2, PaymentEntryNos);
        end;
    end;

    local procedure AddReversedPaymentEntryNos(var ReversalEntry: Record "Reversal Entry"; var PaymentEntryNos: List of [Integer])
    begin
        ReversalEntry.Reset();
        ReversalEntry.SetRange("Entry Type", ReversalEntry."Entry Type"::Customer);
        ReversalEntry.SetRange("Document Type", ReversalEntry."Document Type"::Payment);
        if ReversalEntry.FindSet() then
            repeat
                if not PaymentEntryNos.Contains(ReversalEntry."Entry No.") then
                    PaymentEntryNos.Add(ReversalEntry."Entry No.");
            until ReversalEntry.Next() = 0;
    end;

    [TryFunction]
    local procedure TryMarkUnappliedInvoice(DetailedCustLedgEntry: Record "Detailed Cust. Ledg. Entry")
    var
        InvoiceEntry: Record "Cust. Ledger Entry";
        PaymentNo: Code[20];
    begin
        PaymentNo := TransactionPaymentNo(DetailedCustLedgEntry);
        if PaymentNo = '' then
            exit;
        if not InvoiceEntry.Get(DetailedCustLedgEntry."Cust. Ledger Entry No.") then
            exit;
        MarkReopenedInvoice(InvoiceEntry, PaymentNo, false);
    end;

    [TryFunction]
    local procedure TryMarkReversedPayment(PaymentEntryNo: Integer)
    var
        PaymentEntry, InvoiceEntry : Record "Cust. Ledger Entry";
        InvoiceEntryNo: Integer;
    begin
        PaymentEntry.SetLoadFields("Document No.");
        if not PaymentEntry.Get(PaymentEntryNo) then
            exit;
        foreach InvoiceEntryNo in PaymentInvoiceEntryNos(PaymentEntryNo) do
            if InvoiceEntry.Get(InvoiceEntryNo) then
                MarkReopenedInvoice(InvoiceEntry, PaymentEntry."Document No.", true);
    end;

    [TryFunction]
    local procedure TryClearClosedInvoice(InvoiceNo: Code[20])
    begin
        ClearClosedInvoice(InvoiceNo);
    end;

    /// <summary>
    /// Flags each settled deduction on the invoice, now open again, and logs one entry per
    /// deduction. A deduction already flagged keeps its entry; when the payment that was unapplied
    /// is then reversed, that entry is reworded to say so rather than a second one being logged.
    /// </summary>
    [InherentPermissions(PermissionObjectType::TableData, Database::"BAASI Alvys Deduction", 'RM')]
    [InherentPermissions(PermissionObjectType::TableData, Database::"BAASI Alvys Sales Entry", 'RIM')]
    local procedure MarkReopenedInvoice(var InvoiceEntry: Record "Cust. Ledger Entry"; PaymentNo: Code[20]; Reversed: Boolean)
    var
        AlvysDeduction, AlvysDeduction2 : Record "BAASI Alvys Deduction";
        EntryText: Text;
    begin
        if not InvoiceEntry.Open then
            exit;
        FilterSettledDeductions(AlvysDeduction, InvoiceEntry."Document No.");
        if not AlvysDeduction.FindSet() then
            exit;
        InvoiceEntry.CalcFields("Remaining Amount");
        repeat
            EntryText := ReversalEntryText(PaymentNo, AlvysDeduction, InvoiceEntry."Remaining Amount", Reversed);
            if not AlvysDeduction."Payment Reversed" then begin
                AlvysDeduction2.Get(AlvysDeduction."Entry No.");
                AlvysDeduction2."Payment Reversed" := true;
                AlvysDeduction2."Payment Reversed At" := CurrentDateTime();
                // Keeps the truck from being blocked while the invoice waits for a new payment.
                AlvysDeduction2."Settlement Posted" := false;
                AlvysDeduction2.Modify(true);
                AlvysSalesMgt.UpdateSplitDeduction(AlvysDeduction2."Entry No.");
                InsertReversalEntry(AlvysDeduction2, EntryText);
            end else
                if Reversed then
                    RewordOpenReversalEntry(AlvysDeduction, EntryText);
        until AlvysDeduction.Next() = 0;
    end;

    [InherentPermissions(PermissionObjectType::TableData, Database::"BAASI Alvys Deduction", 'RM')]
    [InherentPermissions(PermissionObjectType::TableData, Database::"BAASI Alvys Sales Entry", 'RM')]
    local procedure ClearClosedInvoice(InvoiceNo: Code[20])
    var
        AlvysDeduction, AlvysDeduction2 : Record "BAASI Alvys Deduction";
    begin
        AlvysDeduction.SetCurrentKey("Posted Document No.");
        AlvysDeduction.SetRange("Posted Document No.", InvoiceNo);
        AlvysDeduction.SetRange("Payment Reversed", true);
        if not AlvysDeduction.FindSet() then
            exit;
        repeat
            AlvysDeduction2.Get(AlvysDeduction."Entry No.");
            AlvysDeduction2."Payment Reversed" := false;
            AlvysDeduction2."Payment Reversed At" := 0DT;
            // A deduction on an invoice that was already closed had no settlement line posted for
            // it, and goes back to saying so.
            AlvysDeduction2."Settlement Posted" := not AlvysDeduction2."Invoice Already Closed";
            AlvysDeduction2.Modify(true);
            AlvysSalesMgt.UpdateSplitDeduction(AlvysDeduction2."Entry No.");
            ResolveReversalEntries(AlvysDeduction2.Id);
        until AlvysDeduction.Next() = 0;
    end;

    local procedure FilterSettledDeductions(var AlvysDeduction: Record "BAASI Alvys Deduction"; InvoiceNo: Code[20])
    begin
        AlvysDeduction.SetCurrentKey("Posted Document No.");
        AlvysDeduction.SetRange("Posted Document No.", InvoiceNo);
        AlvysDeduction.SetRange("Settlement Applied", true);
        // A deduction split in Alvys is settled by its parts, which are deductions of their own.
        AlvysDeduction.SetRange("Split in Alvys", false);
    end;

    [InherentPermissions(PermissionObjectType::TableData, Database::"BAASI Alvys Deduction", 'R')]
    local procedure AddSettledDeductions(InvoiceEntryNo: Integer; var TempSettledDeduction: Record "BAASI Alvys Deduction" temporary)
    var
        InvoiceEntry: Record "Cust. Ledger Entry";
        AlvysDeduction: Record "BAASI Alvys Deduction";
    begin
        InvoiceEntry.SetLoadFields("Document No.");
        if not InvoiceEntry.Get(InvoiceEntryNo) then
            exit;
        FilterSettledDeductions(AlvysDeduction, InvoiceEntry."Document No.");
        if AlvysDeduction.FindSet() then
            repeat
                TempSettledDeduction := AlvysDeduction;
                if TempSettledDeduction.Insert() then;
            until AlvysDeduction.Next() = 0;
    end;

    /// <summary>
    /// The application detailed entries posted together with this one, in its transaction, or
    /// under its application number for entries posted before transactions were numbered.
    /// </summary>
    local procedure FilterApplicationEntries(var DetailedCustLedgEntry: Record "Detailed Cust. Ledg. Entry"; AppliedEntry: Record "Detailed Cust. Ledg. Entry")
    begin
        if AppliedEntry."Transaction No." = 0 then begin
            DetailedCustLedgEntry.SetCurrentKey("Application No.", "Customer No.", "Entry Type");
            DetailedCustLedgEntry.SetRange("Application No.", AppliedEntry."Application No.");
        end else begin
            DetailedCustLedgEntry.SetCurrentKey("Transaction No.", "Customer No.", "Entry Type");
            DetailedCustLedgEntry.SetRange("Transaction No.", AppliedEntry."Transaction No.");
        end;
        DetailedCustLedgEntry.SetRange("Customer No.", AppliedEntry."Customer No.");
        DetailedCustLedgEntry.SetRange("Entry Type", DetailedCustLedgEntry."Entry Type"::Application);
    end;

    local procedure TransactionPaymentNo(AppliedEntry: Record "Detailed Cust. Ledg. Entry"): Code[20]
    var
        DetailedCustLedgEntry: Record "Detailed Cust. Ledg. Entry";
        PaymentEntry: Record "Cust. Ledger Entry";
    begin
        FilterApplicationEntries(DetailedCustLedgEntry, AppliedEntry);
        DetailedCustLedgEntry.SetRange("Initial Document Type", DetailedCustLedgEntry."Initial Document Type"::Payment);
        DetailedCustLedgEntry.SetLoadFields("Cust. Ledger Entry No.");
        if not DetailedCustLedgEntry.FindFirst() then
            exit('');
        PaymentEntry.SetLoadFields("Document No.");
        if not PaymentEntry.Get(DetailedCustLedgEntry."Cust. Ledger Entry No.") then
            exit('');
        exit(PaymentEntry."Document No.");
    end;

    local procedure AddTransactionInvoices(AppliedEntry: Record "Detailed Cust. Ledg. Entry"; var InvoiceEntryNos: List of [Integer])
    var
        DetailedCustLedgEntry: Record "Detailed Cust. Ledg. Entry";
    begin
        FilterApplicationEntries(DetailedCustLedgEntry, AppliedEntry);
        DetailedCustLedgEntry.SetRange("Initial Document Type", DetailedCustLedgEntry."Initial Document Type"::Invoice);
        DetailedCustLedgEntry.SetLoadFields("Cust. Ledger Entry No.");
        if DetailedCustLedgEntry.FindSet() then
            repeat
                if not InvoiceEntryNos.Contains(DetailedCustLedgEntry."Cust. Ledger Entry No.") then
                    InvoiceEntryNos.Add(DetailedCustLedgEntry."Cust. Ledger Entry No.");
            until DetailedCustLedgEntry.Next() = 0;
    end;

    /// <summary>
    /// The invoices the payment has been applied to, unapplied applications included: a payment
    /// has to be unapplied before Business Central lets it be reversed.
    /// </summary>
    local procedure PaymentInvoiceEntryNos(PaymentEntryNo: Integer) InvoiceEntryNos: List of [Integer]
    var
        DetailedCustLedgEntry: Record "Detailed Cust. Ledg. Entry";
    begin
        DetailedCustLedgEntry.SetCurrentKey("Cust. Ledger Entry No.", "Entry Type");
        DetailedCustLedgEntry.SetRange("Cust. Ledger Entry No.", PaymentEntryNo);
        DetailedCustLedgEntry.SetRange("Entry Type", DetailedCustLedgEntry."Entry Type"::Application);
        if DetailedCustLedgEntry.FindSet() then
            repeat
                AddTransactionInvoices(DetailedCustLedgEntry, InvoiceEntryNos);
            until DetailedCustLedgEntry.Next() = 0;
    end;

    internal procedure ReversalEntryText(PaymentNo: Code[20]; var AlvysDeduction: Record "BAASI Alvys Deduction"; InvoiceRemainingAmount: Decimal; Reversed: Boolean): Text
    var
        EntryTextTemplate: Text;
    begin
        if Reversed then
            EntryTextTemplate := PaymentReversedMsg
        else
            EntryTextTemplate := PaymentUnappliedMsg;
        exit(StrSubstNo(EntryTextTemplate, PaymentNo, AlvysDeduction."Posted Document No.", FormatAmount(AlvysDeduction.Amount),
            DeductionTruck(AlvysDeduction), UserId(), Format(Today()), FormatAmount(InvoiceRemainingAmount)));
    end;

    local procedure InsertReversalEntry(var AlvysDeduction: Record "BAASI Alvys Deduction"; EntryText: Text)
    var
        AlvysEntry, LastEntry : Record "BAASI Alvys Sales Entry";
    begin
        LastEntry.LockTable(true);
        if LastEntry.FindLast() then
            AlvysEntry."Entry No." := LastEntry."Entry No.";
        AlvysEntry."Entry No." += 1;
        // Inbound, as the settlement it concerns came from Alvys.
        AlvysEntry.Direction := AlvysEntry.Direction::Inbound;
        AlvysEntry."Document Type" := AlvysEntry."Document Type"::"Posted Sales Invoice";
        AlvysEntry."Document No." := AlvysDeduction."Posted Document No.";
        AlvysEntry."Deduction Id" := AlvysDeduction.Id;
        AlvysEntry."Error Message" := CopyStr(EntryText, 1, MaxStrLen(AlvysEntry."Error Message"));
        // What the entry is found by when the invoice is closed again and the entry is resolved.
        AlvysEntry."Failure Key" := PaymentReversedKeyTok;
        AlvysEntry.Insert(true);
    end;

    local procedure RewordOpenReversalEntry(var AlvysDeduction: Record "BAASI Alvys Deduction"; EntryText: Text)
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        FilterOpenReversalEntries(AlvysEntry, AlvysDeduction.Id);
        if AlvysEntry.FindLast() then begin
            AlvysEntry."Error Message" := CopyStr(EntryText, 1, MaxStrLen(AlvysEntry."Error Message"));
            AlvysEntry.Modify(true);
        end;
    end;

    local procedure ResolveReversalEntries(DeductionId: Text[50])
    var
        AlvysEntry, AlvysEntry2 : Record "BAASI Alvys Sales Entry";
    begin
        FilterOpenReversalEntries(AlvysEntry, DeductionId);
        if AlvysEntry.FindSet() then
            repeat
                AlvysEntry2.Get(AlvysEntry."Entry No.");
                AlvysEntry2."Resolved At" := CurrentDateTime();
                AlvysEntry2.Modify(true);
            until AlvysEntry.Next() = 0;
    end;

    local procedure FilterOpenReversalEntries(var AlvysEntry: Record "BAASI Alvys Sales Entry"; DeductionId: Text[50])
    begin
        AlvysEntry.SetCurrentKey("Deduction Id");
        AlvysEntry.SetRange("Deduction Id", DeductionId);
        AlvysEntry.SetRange("Failure Key", PaymentReversedKeyTok);
        AlvysEntry.SetRange("Resolved At", 0DT);
    end;

    local procedure DeductionTruck(var AlvysDeduction: Record "BAASI Alvys Deduction"): Text
    begin
        if AlvysDeduction."Truck Number" <> '' then
            exit(AlvysDeduction."Truck Number");
        exit(AlvysDeduction."Truck Id");
    end;

    local procedure FormatAmount(Amount: Decimal): Text
    begin
        // Deductions are held negative; the texts show what was deducted.
        exit(Format(Abs(Amount), 0, '<Precision,2:2><Standard Format,0>'));
    end;

    local procedure JoinLines(Lines: List of [Text]) Joined: Text
    var
        Line: Text;
    begin
        foreach Line in Lines do begin
            if Joined <> '' then
                Joined += '\';
            Joined += Line;
        end;
    end;

    var
        AlvysSalesMgt: Codeunit "BAASI Alvys Sales Mgt.";
        PaymentReversedKeyTok: Label 'PAYMENT REVERSED', Locked = true;
        ReverseOneInvoiceQst: Label 'Payment %1 for sales invoice %2 has a settled Alvys deduction.\Reversing the payment will not reverse the related Alvys deduction, do you want to continue?', Comment = '%1 = Payment document no., %2 = Posted sales invoice no.';
        ReverseInvoicesQst: Label 'Payment %1 for the following sales invoices, has one or more settled Alvys deductions.\Reversing the payment will not reverse the related Alvys deductions, do you want to continue?\%2', Comment = '%1 = Payment document no., %2 = One line per posted sales invoice: invoice no. (deducted amount, truck truck no.)';
        UnapplyOneInvoiceQst: Label 'Payment %1 for sales invoice %2 has a settled Alvys deduction.\Unapplying the payment will not reverse the related Alvys deduction, do you want to continue?', Comment = '%1 = Payment document no., %2 = Posted sales invoice no.';
        UnapplyInvoicesQst: Label 'Payment %1 for the following sales invoices, has one or more settled Alvys deductions.\Unapplying the payment will not reverse the related Alvys deductions, do you want to continue?\%2', Comment = '%1 = Payment document no., %2 = One line per posted sales invoice: invoice no. (deducted amount, truck truck no.)';
        InvoiceLineTxt: Label '%1 (%2, truck %3)', Comment = '%1 = Posted sales invoice no., %2 = Deducted amount, %3 = Truck no.';
        PaymentReversedMsg: Label 'Payment %1 for the settled Alvys deduction on sales invoice %2 (%3, truck %4) was reversed by %5 on %6. The invoice is open again with %7 remaining, but Alvys still shows the deduction paid. Post a new payment for the invoice, or credit the driver in Alvys if the deduction itself was wrong.', Comment = '%1 = Payment document no., %2 = Posted sales invoice no., %3 = Deducted amount, %4 = Truck no., %5 = User ID, %6 = Date, %7 = Remaining amount of the invoice';
        PaymentUnappliedMsg: Label 'Payment %1 for the settled Alvys deduction on sales invoice %2 (%3, truck %4) was unapplied by %5 on %6. The invoice is open again with %7 remaining, but Alvys still shows the deduction paid. Post a new payment for the invoice, or credit the driver in Alvys if the deduction itself was wrong.', Comment = '%1 = Payment document no., %2 = Posted sales invoice no., %3 = Deducted amount, %4 = Truck no., %5 = User ID, %6 = Date, %7 = Remaining amount of the invoice';
}
