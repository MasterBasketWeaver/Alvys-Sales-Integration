codeunit 89982 "BAASIT Settlement Doc No Tests"
{
    // [FEATURE] [Alvys Sales Integration] [Settlement payment journal numbering]
    //
    // A settlement line that failed to post once kept the batch's next number, and every later line
    // copied it and added one, so five payments posted under one Document No. while the series stood
    // still. These tests drive the settlement through AlvysSalesMgt with deductions logged directly,
    // so they need no Alvys call; the journal, its batch and its No. Series are the company's own
    // setup and are TestField-ed, not seeded. Test isolation rolls every posting back.

#if not PRODUCTION
    Subtype = Test;
    TestPermissions = Disabled;
#endif

#if not PRODUCTION
    [Test]
#endif
    procedure StuckLineAndLaterSettlementsGetDistinctNumbers()
    var
        GenJournalBatch: Record "Gen. Journal Batch";
        StuckDeduction, SecondDeduction, ThirdDeduction : Record "BAASI Alvys Deduction";
        GenJournalLine: Record "Gen. Journal Line";
        FailSettlBatchCommit: Codeunit "BAASIT Fail Settl Batch Commit";
        InvoiceNos: List of [Code[20]];
        StuckNo, SecondNo, ThirdNo, StuckPostedNo : Code[20];
        WasAutoPost: Boolean;
    begin
        // [SCENARIO] A settlement line that failed to post stays in the batch with its own number;
        // the two settlements after it post under the series' next numbers, in order, and the stuck
        // line posts later under the number it was given. No payment shares a Document No.
        Initialize(GenJournalBatch);
        GenJournalBatch.TestField("No. Series");
        RequireManualNos(GenJournalBatch);
        WasAutoPost := SetAutoPostDeductions(true);
        InvoiceNos := OpenPostedInvoiceNos(3);

        // [GIVEN] A settlement whose posting fails, leaving its line in the batch
        LogSettledDeduction(InvoiceNos.Get(1), StuckDeduction);
        FailSettlBatchCommit.SetDeductionId(StuckDeduction.Id);
        BindSubscription(FailSettlBatchCommit);
        Assert.AreNotEqual('', ApplySettlement(StuckDeduction), 'The forced posting failure should be logged on the settlement entry.');
        UnbindSubscription(FailSettlBatchCommit);
        StuckNo := SettlementLineDocumentNo(StuckDeduction.Id);
        StuckDeduction.Get(StuckDeduction."Entry No.");
        Assert.IsFalse(StuckDeduction."Settlement Posted", 'The settlement whose posting failed should not be marked posted.');

        // [WHEN] Two more settlements are applied and posted
        SecondNo := ApplyAndPost(InvoiceNos.Get(2), SecondDeduction, GenJournalBatch);
        ThirdNo := ApplyAndPost(InvoiceNos.Get(3), ThirdDeduction, GenJournalBatch);

        // [THEN] All three numbers differ
        Assert.AreNotEqual(StuckNo, SecondNo, 'The settlement after a stuck line should not take its number.');
        Assert.AreNotEqual(StuckNo, ThirdNo, 'A later settlement should not take the stuck line''s number.');
        Assert.AreNotEqual(SecondNo, ThirdNo, 'Two posted settlements should not share a number.');

        // [THEN] The stuck line is still in the batch, with its own number
        Assert.AreEqual(StuckNo, SettlementLineDocumentNo(StuckDeduction.Id), 'The stuck line should keep the number it was given.');

        // [WHEN] The stuck line is posted later
        GenJournalLine.SetRange("BAASI Alvys Deduction Id", StuckDeduction.Id);
        GenJournalLine.FindFirst();
        StuckPostedNo := PostLine(GenJournalLine);

        // [THEN] It posts under its own number, used by no other payment
        if GenJournalBatch."Posting No. Series" = '' then
            Assert.AreEqual(StuckNo, StuckPostedNo, 'The stuck line should post under the number it was given.');
        Assert.AreNotEqual(SecondNo, StuckPostedNo, 'The stuck line should not post under a number already posted.');
        Assert.AreNotEqual(ThirdNo, StuckPostedNo, 'The stuck line should not post under a number already posted.');
        AssertPostedOnce(StuckPostedNo);
        AssertPostedOnce(SecondNo);
        AssertPostedOnce(ThirdNo);
        StuckDeduction.Get(StuckDeduction."Entry No.");
        Assert.IsTrue(StuckDeduction."Settlement Posted", 'Posting the stuck line should mark its settlement posted.');

        SetAutoPostDeductions(WasAutoPost);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SettlementSkipsNumberAlreadyPosted()
    var
        GenJournalBatch: Record "Gen. Journal Batch";
        FirstDeduction, SecondDeduction : Record "BAASI Alvys Deduction";
        NoSeriesLine: Record "No. Series Line";
        NoSeries: Codeunit "No. Series";
        InvoiceNos: List of [Code[20]];
        LastNoUsedBefore, FirstNo, SecondNo : Code[20];
        WasAutoPost: Boolean;
    begin
        // [SCENARIO] Production on 2026-12-14: the series' Last No. Used is behind a number that is
        // already posted. The next settlement passes over the posted number instead of posting a
        // second payment under it, and the series moves past both.
        Initialize(GenJournalBatch);
        GenJournalBatch.TestField("No. Series");
        // The premise needs the line's number to be the posted one, as in Production.
        GenJournalBatch.TestField("Posting No. Series", '');
        WasAutoPost := SetAutoPostDeductions(true);
        InvoiceNos := OpenPostedInvoiceNos(2);

        // [GIVEN] A settlement posted under the series' next number
        LastNoUsedBefore := NoSeries.GetLastNoUsed(GenJournalBatch."No. Series");
        FirstNo := ApplyAndPost(InvoiceNos.Get(1), FirstDeduction, GenJournalBatch);

        // [GIVEN] The series set back, so its next number is the one just posted
        Assert.IsTrue(NoSeries.GetNoSeriesLine(NoSeriesLine, GenJournalBatch."No. Series", SettlementDate(InvoiceNos.Get(2)), true), StrSubstNo('No. Series %1 should have a line for the settlement date.', GenJournalBatch."No. Series"));
        NoSeriesLine.Validate("Last No. Used", LastNoUsedBefore);
        NoSeriesLine.Modify(true);
        Assert.AreEqual(FirstNo, NoSeries.PeekNextNo(GenJournalBatch."No. Series", SettlementDate(InvoiceNos.Get(2))), 'Setting the series back should make the posted number its next one again.');

        // [WHEN] The next settlement is applied and posted
        SecondNo := ApplyAndPost(InvoiceNos.Get(2), SecondDeduction, GenJournalBatch);

        // [THEN] It passed over the posted number, and each number was posted once
        Assert.AreNotEqual(FirstNo, SecondNo, 'A settlement should not post under a number already posted.');
        AssertPostedOnce(FirstNo);
        AssertPostedOnce(SecondNo);

        SetAutoPostDeductions(WasAutoPost);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure BatchWithoutNoSeriesNumbersOnFromItsLastLine()
    var
        GenJournalBatch, SavedGenJournalBatch : Record "Gen. Journal Batch";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        WasAutoPost: Boolean;
    begin
        // [SCENARIO] A batch without a No. Series is numbered on from its last line, as the journal
        // page does, passing over a number another line already has.
        Initialize(GenJournalBatch);
        WasAutoPost := SetAutoPostDeductions(false);
        SavedGenJournalBatch := GenJournalBatch;
        RemoveNoSeries(GenJournalBatch);

        // [GIVEN] The batch's last line is numbered ...0001 and an earlier one already has ...0002
        InsertBatchLine(GenJournalBatch, 10000, 'BAASITDOC0002');
        InsertBatchLine(GenJournalBatch, 20000, 'BAASITDOC0001');

        // [WHEN] A settlement is applied
        LogSettledDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        Assert.AreEqual('', ApplySettlement(AlvysDeduction), 'The settlement should be written to the batch.');

        // [THEN] It took the first free number after the last line
        Assert.AreEqual('BAASITDOC0003', SettlementLineDocumentNo(AlvysDeduction.Id), 'The settlement should take the first number after the last line that no other line has.');

        RestoreNoSeries(SavedGenJournalBatch);
        SetAutoPostDeductions(WasAutoPost);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure EmptyBatchWithoutNoSeriesRefusesSettlement()
    var
        GenJournalBatch, SavedGenJournalBatch : Record "Gen. Journal Batch";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        GenJournalLine: Record "Gen. Journal Line";
        ErrorText: Text;
        WasAutoPost: Boolean;
    begin
        // [SCENARIO] An empty batch without a No. Series gives the settlement nothing to number from.
        // It is refused with the reason logged, writes no line, and stays for the next run, rather
        // than leaving a line without a number that cannot post.
        Initialize(GenJournalBatch);
        WasAutoPost := SetAutoPostDeductions(false);
        SavedGenJournalBatch := GenJournalBatch;
        RemoveNoSeries(GenJournalBatch);

        // [WHEN] A settlement is applied
        LogSettledDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        ErrorText := ApplySettlement(AlvysDeduction);

        // [THEN] It is refused with a reason naming the batch, writes no line, and is not applied
        Assert.IsTrue(StrPos(ErrorText, 'No. Series') > 0, StrSubstNo('The settlement should be refused for the missing No. Series: %1', ErrorText));
        Assert.IsTrue(StrPos(ErrorText, GenJournalBatch.Name) > 0, StrSubstNo('The reason should name the batch: %1', ErrorText));
        GenJournalLine.SetRange("BAASI Alvys Deduction Id", AlvysDeduction.Id);
        Assert.IsTrue(GenJournalLine.IsEmpty(), 'A settlement that could not be numbered should write no line.');
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsFalse(AlvysDeduction."Settlement Applied", 'A settlement that could not be numbered should stay for the next run.');

        RestoreNoSeries(SavedGenJournalBatch);
        SetAutoPostDeductions(WasAutoPost);
    end;

    /// <summary>
    /// Applies a settlement with the batch posted straight away, the way a scheduled run does, and
    /// returns the Document No. its payment was posted under.
    /// </summary>
    local procedure ApplyAndPost(InvoiceNo: Code[20]; var AlvysDeduction: Record "BAASI Alvys Deduction"; var GenJournalBatch: Record "Gen. Journal Batch"): Code[20]
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
        NoSeries: Codeunit "No. Series";
        ErrorText: Text;
        EntryNoBefore: Integer;
    begin
        LogSettledDeduction(InvoiceNo, AlvysDeduction);
        EntryNoBefore := LastCustLedgerEntryNo();
        ErrorText := ApplySettlement(AlvysDeduction);
        Assert.AreEqual('', ErrorText, StrSubstNo('Settlement on invoice %1 should post cleanly: %2', InvoiceNo, ErrorText));
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Settlement Posted", StrSubstNo('Settlement on invoice %1 should have been posted.', InvoiceNo));

        CustLedgerEntry.SetFilter("Entry No.", '>%1', EntryNoBefore);
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::Payment);
        Assert.IsTrue(CustLedgerEntry.FindFirst(), StrSubstNo('Settlement on invoice %1 should have posted a customer payment.', InvoiceNo));
        // Posting takes the number from the series, so the series' Last No. Used is the number
        // just posted: the payments are numbered in series order and the series moves with them.
        Assert.AreEqual(CustLedgerEntry."Document No.", NoSeries.GetLastNoUsed(PostedNoSeries(GenJournalBatch)), 'The settlement should post under the series'' next number.');
        exit(CustLedgerEntry."Document No.");
    end;

    local procedure ApplySettlement(var AlvysDeduction: Record "BAASI Alvys Deduction"): Text
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        AlvysEntry.Init();
        AlvysSalesMgt.PrepareApplyDeductionEntry(AlvysEntry, AlvysDeduction, SettlementDate(AlvysDeduction."Posted Document No."), 'GET', 'deductions/search');
        exit(AlvysEntry."Error Message");
    end;

    /// <summary>
    /// Posts one line the way Gen. Jnl.-Post Batch posts a settlement, and returns the Document No.
    /// it was posted under.
    /// </summary>
    local procedure PostLine(var GenJournalLine: Record "Gen. Journal Line"): Code[20]
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
        EntryNoBefore: Integer;
    begin
        EntryNoBefore := LastCustLedgerEntryNo();
        // Codeunit.Run with a return value cannot start inside a write transaction.
        Commit();
        Assert.IsTrue(Codeunit.Run(Codeunit::"Gen. Jnl.-Post Batch", GenJournalLine), StrSubstNo('The stuck line should post once its failure is gone: %1', GetLastErrorText()));
        CustLedgerEntry.SetFilter("Entry No.", '>%1', EntryNoBefore);
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::Payment);
        Assert.IsTrue(CustLedgerEntry.FindFirst(), 'Posting the stuck line should post a customer payment.');
        exit(CustLedgerEntry."Document No.");
    end;

    local procedure AssertPostedOnce(DocumentNo: Code[20])
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
    begin
        CustLedgerEntry.SetRange("Document No.", DocumentNo);
        Assert.AreEqual(1, CustLedgerEntry.Count(), StrSubstNo('Document No. %1 should be on exactly one customer ledger entry.', DocumentNo));
    end;

    /// <summary>
    /// A settled deduction logged against a posted invoice without raising it in Alvys: applying a
    /// settlement reads only the logged record.
    /// </summary>
    local procedure LogSettledDeduction(InvoiceNo: Code[20]; var AlvysDeduction: Record "BAASI Alvys Deduction")
    var
        LastAlvysDeduction: Record "BAASI Alvys Deduction";
        EntryNo: Integer;
    begin
        if LastAlvysDeduction.FindLast() then
            EntryNo := LastAlvysDeduction."Entry No.";
        AlvysDeduction.Init();
        AlvysDeduction."Entry No." := EntryNo + 1;
        AlvysDeduction.Id := CopyStr(LowerCase(DelChr(Format(CreateGuid()), '=', '{}')), 1, MaxStrLen(AlvysDeduction.Id));
        AlvysDeduction.Description := CopyStr('BC test app - settlement numbering ' + InvoiceNo, 1, MaxStrLen(AlvysDeduction.Description));
        AlvysDeduction."Truck Number" := 'TEST420';
        AlvysDeduction.Amount := SettlementAmount();
        AlvysDeduction."Remaining Amount" := SettlementAmount();
        AlvysDeduction.Date := WorkDate();
        AlvysDeduction."Is Paid" := true;
        AlvysDeduction."Document Type" := AlvysDeduction."Document Type"::"Sales Invoice";
        AlvysDeduction."Posted Document No." := InvoiceNo;
        AlvysDeduction.Insert(true);
    end;

    local procedure SettlementLineDocumentNo(DeductionId: Text[50]): Code[20]
    var
        GenJournalLine: Record "Gen. Journal Line";
    begin
        GenJournalLine.SetRange("BAASI Alvys Deduction Id", DeductionId);
        Assert.IsTrue(GenJournalLine.FindFirst(), StrSubstNo('Deduction %1 should have a settlement line in the payment journal.', DeductionId));
        exit(GenJournalLine."Document No.");
    end;

    /// <summary>
    /// The settlement poll's date rule without a statement: the work date, never before the invoice.
    /// </summary>
    local procedure SettlementDate(InvoiceNo: Code[20]): Date
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
    begin
        SalesInvoiceHeader.Get(InvoiceNo);
        if SalesInvoiceHeader."Posting Date" > WorkDate() then
            exit(SalesInvoiceHeader."Posting Date");
        exit(WorkDate());
    end;

    /// <summary>
    /// The series a posted payment's Document No. comes from: the batch's Posting No. Series when it
    /// has one, which replaces the line's number at posting, else its No. Series.
    /// </summary>
    local procedure PostedNoSeries(var GenJournalBatch: Record "Gen. Journal Batch"): Code[20]
    begin
        if GenJournalBatch."Posting No. Series" <> '' then
            exit(GenJournalBatch."Posting No. Series");
        exit(GenJournalBatch."No. Series");
    end;

    local procedure RequireManualNos(var GenJournalBatch: Record "Gen. Journal Batch")
    var
        NoSeries: Record "No. Series";
    begin
        // A stuck line's number is passed over by the series, so it posts later as a manual number.
        NoSeries.Get(GenJournalBatch."No. Series");
        NoSeries.TestField("Manual Nos.", true);
    end;

    local procedure RemoveNoSeries(var GenJournalBatch: Record "Gen. Journal Batch")
    begin
        GenJournalBatch."No. Series" := '';
        GenJournalBatch."Posting No. Series" := '';
        GenJournalBatch.Modify();
    end;

    local procedure RestoreNoSeries(var SavedGenJournalBatch: Record "Gen. Journal Batch")
    var
        GenJournalBatch: Record "Gen. Journal Batch";
    begin
        GenJournalBatch.Get(SavedGenJournalBatch."Journal Template Name", SavedGenJournalBatch.Name);
        GenJournalBatch."No. Series" := SavedGenJournalBatch."No. Series";
        GenJournalBatch."Posting No. Series" := SavedGenJournalBatch."Posting No. Series";
        GenJournalBatch.Modify();
    end;

    local procedure InsertBatchLine(var GenJournalBatch: Record "Gen. Journal Batch"; LineNo: Integer; DocumentNo: Code[20])
    var
        GenJournalLine: Record "Gen. Journal Line";
    begin
        GenJournalLine.Init();
        GenJournalLine."Journal Template Name" := GenJournalBatch."Journal Template Name";
        GenJournalLine."Journal Batch Name" := GenJournalBatch.Name;
        GenJournalLine."Line No." := LineNo;
        GenJournalLine."Posting Date" := WorkDate();
        GenJournalLine."Document No." := DocumentNo;
        GenJournalLine.Insert();
    end;

    local procedure OpenPostedInvoiceNo(): Code[20]
    begin
        exit(OpenPostedInvoiceNos(1).Get(1));
    end;

    /// <summary>
    /// Open posted invoices a settlement can post against: open, inside the allowed posting range,
    /// and carrying every dimension the customer, the balancing account and the receivables account
    /// insist on, since the payment line takes the invoice's dimensions.
    /// </summary>
    local procedure OpenPostedInvoiceNos(Wanted: Integer) InvoiceNos: List of [Code[20]]
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        UserSetupManagement: Codeunit "User Setup Management";
    begin
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::Invoice);
        CustLedgerEntry.SetRange(Open, true);
        if CustLedgerEntry.FindSet() then
            repeat
                if SalesInvoiceHeader.Get(CustLedgerEntry."Document No.") then
                    if UserSetupManagement.IsPostingDateValid(SettlementDate(SalesInvoiceHeader."No.")) then
                        if InvoiceRemainingAmount(CustLedgerEntry) >= Abs(SettlementAmount()) then
                            if PaymentDimensionsWouldPost(SalesInvoiceHeader) then
                                if not InvoiceNos.Contains(SalesInvoiceHeader."No.") then begin
                                    InvoiceNos.Add(SalesInvoiceHeader."No.");
                                    if InvoiceNos.Count() = Wanted then
                                        exit;
                                end;
            until CustLedgerEntry.Next() = 0;
        Assert.Fail(StrSubstNo('The company needs %1 open posted sales invoices whose dimensions satisfy both the customer and the settlement balancing account; %2 were found.', Wanted, InvoiceNos.Count()));
    end;

    local procedure InvoiceRemainingAmount(var CustLedgerEntry: Record "Cust. Ledger Entry"): Decimal
    begin
        CustLedgerEntry.CalcFields("Remaining Amount");
        exit(CustLedgerEntry."Remaining Amount");
    end;

    local procedure PaymentDimensionsWouldPost(var SalesInvoiceHeader: Record "Sales Invoice Header"): Boolean
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        DimensionManagement: Codeunit DimensionManagement;
        TableID: array[10] of Integer;
        AccountNo: array[10] of Code[20];
    begin
        AlvysSetup.Get();
        TableID[1] := Database::Customer;
        AccountNo[1] := SalesInvoiceHeader."Bill-to Customer No.";
        TableID[2] := Database::"G/L Account";
        AccountNo[2] := AlvysSetup."Bal. Account No.";
        TableID[3] := Database::"G/L Account";
        AccountNo[3] := ReceivablesAccountNo(SalesInvoiceHeader."Bill-to Customer No.");
        exit(DimensionManagement.CheckDimValuePosting(TableID, AccountNo, SalesInvoiceHeader."Dimension Set ID"));
    end;

    local procedure ReceivablesAccountNo(CustomerNo: Code[20]): Code[20]
    var
        Customer: Record Customer;
        CustomerPostingGroup: Record "Customer Posting Group";
    begin
        if not Customer.Get(CustomerNo) then
            exit('');
        if not CustomerPostingGroup.Get(Customer."Customer Posting Group") then
            exit('');
        exit(CustomerPostingGroup."Receivables Account");
    end;

    local procedure LastCustLedgerEntryNo(): Integer
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
    begin
        if CustLedgerEntry.FindLast() then
            exit(CustLedgerEntry."Entry No.");
        exit(0);
    end;

    /// <summary>
    /// Sets auto-posting of settlements and returns what it was, so the caller can put the
    /// company's own setting back.
    /// </summary>
    local procedure SetAutoPostDeductions(AutoPost: Boolean) WasAutoPost: Boolean
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
    begin
        AlvysSetup.Get();
        WasAutoPost := AlvysSetup."Auto-Post Deductions";
        if WasAutoPost = AutoPost then
            exit;
        AlvysSetup."Auto-Post Deductions" := AutoPost;
        AlvysSetup.Modify();
    end;

    /// <summary>
    /// The settlement journal is company setup and is required, not seeded. Its No. Series is
    /// required only by the tests that number from it: codeunit isolation keeps data between tests,
    /// so a test that clears the series would otherwise fail the next one here. The batch is emptied:
    /// posting a settlement posts only its own line, but the numbering tests read what is in it.
    /// </summary>
    local procedure Initialize(var GenJournalBatch: Record "Gen. Journal Batch")
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        GenJournalLine: Record "Gen. Journal Line";
    begin
        AlvysSetup.Get();
        AlvysSetup.TestField("Payment Journal Template");
        AlvysSetup.TestField("Payment Journal Batch");
        AlvysSetup.TestField("Bal. Account No.");
        GenJournalBatch.Get(AlvysSetup."Payment Journal Template", AlvysSetup."Payment Journal Batch");

        GenJournalLine.SetRange("Journal Template Name", GenJournalBatch."Journal Template Name");
        GenJournalLine.SetRange("Journal Batch Name", GenJournalBatch.Name);
        GenJournalLine.DeleteAll(true);

        Clear(AlvysSalesMgt);
    end;

    local procedure SettlementAmount(): Decimal
    begin
        exit(-0.05);
    end;

    var
        Assert: Codeunit "BAASIT Assert";
        AlvysSalesMgt: Codeunit "BAASI Alvys Sales Mgt.";
}
