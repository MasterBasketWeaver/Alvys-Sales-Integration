codeunit 89985 "BAASIT Fleetrock Paid Sync"
{
    // [FEATURE] [Fleetrock Integration] [Paid Status]
    //
    // A posted invoice carrying a Fleetrock repair order number keeps the repair order's paid status
    // in step with the invoice: the payment that closes the invoice marks it Paid, and unapplying or
    // reversing that payment takes the paid status away again, whichever payment it was. The tests
    // drive real postings in Business Central against real repair orders on test.fleetrock.com.
    //
    // Each test takes an open posted invoice the company already has and points it at a repair
    // order it creates on truck TEST420. Payments are posted through the Alvys settlement batch,
    // which the company has set up to post against an invoice's own dimensions.

#if not PRODUCTION
    Subtype = Test;
    TestPermissions = Disabled;
#endif
    Permissions = tabledata "Sales Invoice Header" = RIMD;

#if not PRODUCTION
    [Test]
#endif
    procedure PayReversePayReverseKeepsRepairOrderInStep()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        ROId: Text;
        FirstPaymentEntryNo, SecondPaymentEntryNo : Integer;
        FirstPaidDate: Text;
    begin
        // [SCENARIO] Paying, reversing, paying again and reversing again keeps Fleetrock in step,
        // and the second payment sends its own date rather than being skipped as already sent.
        Initialize();

        // [GIVEN] An invoiced repair order and an open posted invoice for it
        ROId := CreateInvoicedRepairOrder();
        PrepareInvoice(SalesInvHeader, ROId);

        // [WHEN] A payment that closes the invoice is posted from a journal batch
        FirstPaymentEntryNo := PostPayment(SalesInvHeader, FirstPaymentDate(SalesInvHeader), 1);

        // [THEN] The repair order is Paid and the invoice records that payment as sent
        AssertSentPaid(SalesInvHeader."No.", FirstPaymentEntryNo, ROId);
        FirstPaidDate := PaidDate(ROId);

        // [WHEN] The payment is unapplied and reversed
        UnapplyPayment(FirstPaymentEntryNo);
        ReversePayment(FirstPaymentEntryNo);
        FleetrockMgt.SyncPaidRepairOrders();

        // [THEN] The repair order is no longer paid and the invoice no longer counts as sent
        AssertSentUnpaid(SalesInvHeader."No.", ROId);

        // [WHEN] Another payment closes the invoice
        SecondPaymentEntryNo := PostPayment(SalesInvHeader, SecondPaymentDate(SalesInvHeader), 1);

        // [THEN] Paid is sent again, for the new payment
        AssertSentPaid(SalesInvHeader."No.", SecondPaymentEntryNo, ROId);
        if SecondPaymentDate(SalesInvHeader) <> FirstPaymentDate(SalesInvHeader) then
            Assert.AreNotEqual(FirstPaidDate, PaidDate(ROId), 'The second payment should send its own paid date.');

        // [WHEN] That payment is unapplied and reversed too
        UnapplyPayment(SecondPaymentEntryNo);
        ReversePayment(SecondPaymentEntryNo);
        FleetrockMgt.SyncPaidRepairOrders();

        // [THEN] The repair order is no longer paid again
        AssertSentUnpaid(SalesInvHeader."No.", ROId);

        CleanUp(ROId);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure UnapplyWithoutReversalSetsUnpaidAndApplyEntriesPaysAgain()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        ROId: Text;
        PaymentEntryNo: Integer;
    begin
        // [SCENARIO] Unapplying a payment without reversing it reopens the invoice, so the repair
        // order loses its paid status; applying the same payment again later through Apply Entries,
        // not at posting, marks it Paid again without any journal batch being posted.
        Initialize();

        // [GIVEN] An invoice paid by a posted payment, sent to Fleetrock as Paid
        ROId := CreateInvoicedRepairOrder();
        PrepareInvoice(SalesInvHeader, ROId);
        PaymentEntryNo := PostPayment(SalesInvHeader, FirstPaymentDate(SalesInvHeader), 1);
        AssertSentPaid(SalesInvHeader."No.", PaymentEntryNo, ROId);

        // [WHEN] The payment is unapplied and left unapplied
        UnapplyPayment(PaymentEntryNo);
        FleetrockMgt.SyncPaidRepairOrders();

        // [THEN] The repair order is no longer paid
        AssertSentUnpaid(SalesInvHeader."No.", ROId);

        // [WHEN] The payment is applied to the invoice again through Apply Entries
        ApplyPaymentToInvoice(PaymentEntryNo, SalesInvHeader);

        // [THEN] Paid is sent by the application itself, for that payment
        AssertSentPaid(SalesInvHeader."No.", PaymentEntryNo, ROId);

        CleanUp(ROId);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure FlagLeftByAnEarlierPaymentFollowsTheCurrentOne()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        ROId: Text;
        PaymentEntryNo, NextPaymentEntryNo : Integer;
    begin
        // [SCENARIO] An invoice still flagged as sent by an earlier payment that was reversed before
        // this version (PSI-00051336 and the 12/4 invoices) and now closed by a different payment:
        // unapplying the current payment clears the paid status, and the next payment sends Paid.
        Initialize();

        // [GIVEN] An invoice closed by a payment, Paid in Fleetrock, flagged as sent with no record
        // of which payment the flag came from, as the earlier version left it
        ROId := CreateInvoicedRepairOrder();
        PrepareInvoice(SalesInvHeader, ROId);
        PaymentEntryNo := PostPayment(SalesInvHeader, FirstPaymentDate(SalesInvHeader), 1);
        AssertSentPaid(SalesInvHeader."No.", PaymentEntryNo, ROId);
        SetSentFlags(SalesInvHeader."No.", true, CreateDateTime(CalcDate('<-10D>', Today()), 120000T), 0);

        // [WHEN] The current closing payment is unapplied and reversed
        UnapplyPayment(PaymentEntryNo);
        ReversePayment(PaymentEntryNo);
        FleetrockMgt.SyncPaidRepairOrders();

        // [THEN] The repair order is no longer paid and the old flag is gone
        AssertSentUnpaid(SalesInvHeader."No.", ROId);

        // [WHEN] A new payment closes the invoice
        NextPaymentEntryNo := PostPayment(SalesInvHeader, SecondPaymentDate(SalesInvHeader), 1);

        // [THEN] Paid is sent for the new payment
        AssertSentPaid(SalesInvHeader."No.", NextPaymentEntryNo, ROId);

        CleanUp(ROId);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure RepairOrderPaidOutsideBCIsSetUnpaidOnUnapply()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        ROId: Text;
        PaymentEntryNo: Integer;
    begin
        // [SCENARIO] An invoice whose repair order was marked Paid in Fleetrock directly, so the
        // invoice was never flagged as sent (PSI-00055785, PSI-00055974): unapplying its closing
        // payment still clears the paid status.
        Initialize();

        // [GIVEN] An invoice closed by a payment, Paid in Fleetrock, but not flagged as sent
        ROId := CreateInvoicedRepairOrder();
        PrepareInvoice(SalesInvHeader, ROId);
        PaymentEntryNo := PostPayment(SalesInvHeader, FirstPaymentDate(SalesInvHeader), 1);
        AssertSentPaid(SalesInvHeader."No.", PaymentEntryNo, ROId);
        SetSentFlags(SalesInvHeader."No.", false, 0DT, 0);

        // [WHEN] The payment is unapplied
        UnapplyPayment(PaymentEntryNo);
        FleetrockMgt.SyncPaidRepairOrders();

        // [THEN] The repair order is no longer paid
        AssertSentUnpaid(SalesInvHeader."No.", ROId);

        CleanUp(ROId);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure PartialPaymentLeavesRepairOrderInvoiced()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        ImportEntry: Record "FRI Import/Export Entry";
        ROId: Text;
    begin
        // [SCENARIO] A payment that leaves part of the invoice open sends nothing.
        Initialize();

        // [GIVEN] An invoiced repair order and an open posted invoice for it
        ROId := CreateInvoicedRepairOrder();
        PrepareInvoice(SalesInvHeader, ROId);

        // [WHEN] Half of the invoice is paid
        PostPayment(SalesInvHeader, FirstPaymentDate(SalesInvHeader), 0.5);

        // [THEN] The invoice is not flagged, nothing was sent and the repair order is still Invoiced
        SalesInvHeader.Get(SalesInvHeader."No.");
        Assert.IsFalse(SalesInvHeader."FRI Sent Payment", 'A partial payment should not mark the invoice as sent.');
        ImportEntry.SetRange("Fleetrock ID", CopyStr(ROId, 1, MaxStrLen(ImportEntry."Fleetrock ID")));
        Assert.IsTrue(ImportEntry.IsEmpty(), 'A partial payment should not send anything to Fleetrock.');
        Assert.AreEqual('Invoiced', RepairOrderValue(ROId, 'status'), 'The repair order should still be Invoiced.');

        CleanUp(ROId);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure FleetrockFailureDoesNotBlockPostingOrReversal()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        ImportEntry: Record "FRI Import/Export Entry";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        PaymentEntryNo: Integer;
    begin
        // [SCENARIO] When Fleetrock refuses the update, the payment still posts and can still be
        // unapplied and reversed; the refusal is logged and the invoice is not flagged as sent.
        Initialize();

        // [GIVEN] An open posted invoice pointing at a repair order Fleetrock does not have; Fleetrock
        // answers "Invalid ro_id: does not exist" for it, which stands in for any refusal
        PrepareInvoice(SalesInvHeader, '0');

        // [WHEN] A payment that closes the invoice is posted
        PaymentEntryNo := PostPayment(SalesInvHeader, FirstPaymentDate(SalesInvHeader), 1);

        // [THEN] The payment posted and closed the invoice, the invoice is not flagged and the
        // refusal is in the Fleetrock log
        Assert.IsFalse(InvoiceIsOpen(SalesInvHeader), 'The payment should have posted and closed the invoice.');
        SalesInvHeader.Get(SalesInvHeader."No.");
        Assert.IsFalse(SalesInvHeader."FRI Sent Payment", 'A refused update should not mark the invoice as sent.');
        ImportEntry.SetRange("Fleetrock ID", '0');
        ImportEntry.SetRange("Event Type", ImportEntry."Event Type"::Paid);
        ImportEntry.SetRange(Success, false);
        Assert.IsFalse(ImportEntry.IsEmpty(), 'The refused Paid update should be logged.');

        // [WHEN] The payment is unapplied and reversed
        UnapplyPayment(PaymentEntryNo);
        ReversePayment(PaymentEntryNo);
        FleetrockMgt.SyncPaidRepairOrders();

        // [THEN] Both went through, the invoice is open and the refused unpaid update is logged
        CustLedgerEntry.Get(PaymentEntryNo);
        Assert.IsTrue(CustLedgerEntry.Reversed, 'The payment should have been reversed.');
        Assert.IsTrue(InvoiceIsOpen(SalesInvHeader), 'The invoice should be open again.');
        ImportEntry.SetRange("Event Type", ImportEntry."Event Type"::Unpaid);
        Assert.IsFalse(ImportEntry.IsEmpty(), 'The refused unpaid update should be logged.');
    end;

    local procedure Initialize()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
    begin
        FleetrockSetup.Get();
        FleetrockSetup.TestField("Integration URL");
        FleetrockSetup.TestField(Username);
        FleetrockSetup.TestField("API Key");
        FleetrockSetup.TestField("Vendor Username");
        AlvysSetup.Get();
        AlvysSetup.TestField("Payment Journal Template");
        AlvysSetup.TestField("Payment Journal Batch");
        AlvysSetup.TestField("Bal. Account No.");
        ClearSettlementBatch();
    end;

    local procedure CreateInvoicedRepairOrder() ROId: Text
    begin
        ROId := ROHelper.CreateRepairOrder(ROHelper.GetUnitVin('TEST420'));
        ROHelper.SetRepairOrderToInvoiced(ROId);
        Assert.AreEqual('Invoiced', RepairOrderValue(ROId, 'status'), 'The new repair order should be Invoiced.');
    end;

    /// <summary>
    /// Points an open posted invoice the company already has at the repair order, with nothing sent
    /// for it yet. The invoice is one a payment can post against on its own posting date.
    /// </summary>
    local procedure PrepareInvoice(var SalesInvHeader: Record "Sales Invoice Header"; ROId: Text)
    begin
        SalesInvHeader.Get(OpenPostedInvoiceNo());
        SalesInvHeader."FRI Fleetrock Repair Order No." := CopyStr(ROId, 1, MaxStrLen(SalesInvHeader."FRI Fleetrock Repair Order No."));
        SalesInvHeader."FRI Sent Payment" := false;
        SalesInvHeader."FRI Sent Payment DateTime" := 0DT;
        SalesInvHeader."FRI Sent Payment Entry No." := 0;
        SalesInvHeader.Modify();
    end;

    local procedure SetSentFlags(InvoiceNo: Code[20]; Sent: Boolean; SentAt: DateTime; SentEntryNo: Integer)
    var
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        SalesInvHeader.Get(InvoiceNo);
        SalesInvHeader."FRI Sent Payment" := Sent;
        SalesInvHeader."FRI Sent Payment DateTime" := SentAt;
        SalesInvHeader."FRI Sent Payment Entry No." := SentEntryNo;
        SalesInvHeader.Modify();
    end;

    /// <summary>
    /// Posts a payment of the given share of the invoice's remaining amount from the Alvys
    /// settlement batch, applied to the invoice, and returns its customer ledger entry. The line is
    /// built the way the settlement poll builds one, so it posts against the invoice's dimensions.
    /// </summary>
    local procedure PostPayment(var SalesInvHeader: Record "Sales Invoice Header"; PostingDate: Date; Share: Decimal): Integer
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        GenJnlLine, LastGenJnlLine : Record "Gen. Journal Line";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        LastEntryNo, ReservedLineNo, LineNo : Integer;
        DocumentNo: Code[20];
    begin
        AlvysSetup.Get();
        ClearSettlementBatch();
        LastEntryNo := LastCustLedgerEntryNo();

        GenJnlLine.Init();
        GenJnlLine.Validate("Journal Template Name", AlvysSetup."Payment Journal Template");
        GenJnlLine.Validate("Journal Batch Name", AlvysSetup."Payment Journal Batch");
        GenJnlLine."Line No." := 10000;
        GenJnlLine.SetUpNewLine(LastGenJnlLine, 0, true);
        if GenJnlLine."Document No." = '' then
            GenJnlLine."Document No." := CopyStr('BAASIT-' + Format(LastEntryNo), 1, MaxStrLen(GenJnlLine."Document No."));
        ReservedLineNo := GenJnlLine."Line No.";
        GenJnlLine.Insert(true);
        // As in the settlement poll: inserting can leave a second, empty line behind under the
        // reserved number, which would post with the batch.
        if GenJnlLine."Line No." <> ReservedLineNo then
            if LastGenJnlLine.Get(GenJnlLine."Journal Template Name", GenJnlLine."Journal Batch Name", ReservedLineNo) then
                LastGenJnlLine.Delete(true);
        GenJnlLine.Validate("Posting Date", PostingDate);
        GenJnlLine.Validate("Document Type", GenJnlLine."Document Type"::Payment);
        GenJnlLine.Validate("Account Type", GenJnlLine."Account Type"::Customer);
        GenJnlLine.Validate("Account No.", SalesInvHeader."Bill-to Customer No.");
        GenJnlLine.Validate("Bal. Account Type", GenJnlLine."Bal. Account Type"::"G/L Account");
        GenJnlLine.Validate("Bal. Account No.", AlvysSetup."Bal. Account No.");
        GenJnlLine.Validate(Amount, -Round(InvoiceRemainingAmount(SalesInvHeader) * Share));
        GenJnlLine.Validate("Dimension Set ID", SalesInvHeader."Dimension Set ID");
        GenJnlLine.Validate("Applies-to Doc. Type", GenJnlLine."Applies-to Doc. Type"::Invoice);
        GenJnlLine.Validate("Applies-to Doc. No.", SalesInvHeader."No.");
        // What the Alvys MEM App does for settlement lines (OnBeforeGenJnlLineModify): MEM's batch
        // posting, and Nalashaa's apply check with it, filter on BssiOriginalEntityID <> '', and MEM
        // leaves it blank in a company without a MEM license, so the line would be skipped silently.
        if GenJnlLine."Shortcut Dimension 1 Code" <> '' then begin
            GenJnlLine.Validate(BssiEntityID, GenJnlLine."Shortcut Dimension 1 Code");
            GenJnlLine.BssiOriginalEntityID := GenJnlLine.BssiEntityID;
        end;
        GenJnlLine.Modify(true);
        Assert.IsTrue(GenJnlLine.IsApplied(), StrSubstNo('The payment line should be applied to invoice %1.', SalesInvHeader."No."));
        DocumentNo := GenJnlLine."Document No.";
        LineNo := GenJnlLine."Line No.";

        // Gen. Jnl.-Post Batch raises OnBeforeCode before it filters to the line's batch, and
        // Nalashaa ApplicationCheckJournals refuses the posting there if any line its record's
        // filters reach is unapplied; unfiltered, that is every journal line in the company. The
        // journal page passes its batch filters, so the record carries them here too.
        GenJnlLine.SetRange("Journal Template Name", AlvysSetup."Payment Journal Template");
        GenJnlLine.SetRange("Journal Batch Name", AlvysSetup."Payment Journal Batch");

        // Codeunit.Run rolls its own work back on failure, so the line is committed first; test
        // isolation still rolls the run back afterwards.
        Commit();
        Assert.IsTrue(Codeunit.Run(Codeunit::"Gen. Jnl.-Post Batch", GenJnlLine), StrSubstNo('The payment should post: %1', GetLastErrorText()));

        // Batch posting skips lines its filters leave out without an error, so a line still in the
        // batch means nothing was posted.
        Assert.IsFalse(LastGenJnlLine.Get(AlvysSetup."Payment Journal Template", AlvysSetup."Payment Journal Batch", LineNo),
            StrSubstNo('Batch %1/%2 posted without posting payment line %3 (Document No. %4, customer %5, entity %6/%7).',
                AlvysSetup."Payment Journal Template", AlvysSetup."Payment Journal Batch", LineNo, DocumentNo, SalesInvHeader."Bill-to Customer No.",
                LastGenJnlLine.BssiEntityID, LastGenJnlLine.BssiOriginalEntityID));

        CustLedgerEntry.SetFilter("Entry No.", '>%1', LastEntryNo);
        CustLedgerEntry.SetRange("Customer No.", SalesInvHeader."Bill-to Customer No.");
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::Payment);
        Assert.IsTrue(CustLedgerEntry.FindFirst(),
            StrSubstNo('No Payment customer ledger entry after entry %1 for customer %2 (journal Document No. %3, applied to invoice %4).',
                LastEntryNo, SalesInvHeader."Bill-to Customer No.", DocumentNo, SalesInvHeader."No."));
        exit(CustLedgerEntry."Entry No.");
    end;

    local procedure UnapplyPayment(PaymentEntryNo: Integer)
    var
        DtldCustLedgEntry: Record "Detailed Cust. Ledg. Entry";
        ApplyUnapplyParameters: Record "Apply Unapply Parameters";
        CustEntryApplyPostedEntries: Codeunit "CustEntry-Apply Posted Entries";
    begin
        Assert.IsTrue(DtldCustLedgEntry.Get(CustEntryApplyPostedEntries.FindLastApplEntry(PaymentEntryNo)), 'The payment should have an application to unapply.');
        ApplyUnapplyParameters."Document No." := DtldCustLedgEntry."Document No.";
        ApplyUnapplyParameters."Posting Date" := DtldCustLedgEntry."Posting Date";
        CustEntryApplyPostedEntries.PostUnApplyCustomerCommit(DtldCustLedgEntry, ApplyUnapplyParameters, true);
    end;

    local procedure ReversePayment(PaymentEntryNo: Integer)
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
        ReversalEntry: Record "Reversal Entry";
    begin
        CustLedgerEntry.Get(PaymentEntryNo);
        ReversalEntry.SetHideWarningDialogs();
        ReversalEntry.ReverseTransaction(CustLedgerEntry."Transaction No.");
        CustLedgerEntry.Get(PaymentEntryNo);
        Assert.IsTrue(CustLedgerEntry.Reversed, 'The payment should have been reversed.');
    end;

    /// <summary>
    /// Applies the posted payment to the invoice the way the Apply Customer Entries page does, so
    /// the invoice closes through an application made after posting.
    /// </summary>
    local procedure ApplyPaymentToInvoice(PaymentEntryNo: Integer; var SalesInvHeader: Record "Sales Invoice Header")
    var
        PaymentEntry, InvoiceEntry : Record "Cust. Ledger Entry";
        ApplyUnapplyParameters: Record "Apply Unapply Parameters";
        GLSetup: Record "General Ledger Setup";
        CustEntryApplyPostedEntries: Codeunit "CustEntry-Apply Posted Entries";
        ApplicationId: Code[50];
    begin
        ApplicationId := CopyStr(UserId(), 1, MaxStrLen(ApplicationId));
        FindInvoiceEntry(SalesInvHeader, InvoiceEntry);
        InvoiceEntry.CalcFields("Remaining Amount");
        InvoiceEntry."Applies-to ID" := ApplicationId;
        InvoiceEntry."Amount to Apply" := InvoiceEntry."Remaining Amount";
        Codeunit.Run(Codeunit::"Cust. Entry-Edit", InvoiceEntry);

        PaymentEntry.Get(PaymentEntryNo);
        PaymentEntry.CalcFields("Remaining Amount");
        PaymentEntry."Applies-to ID" := ApplicationId;
        PaymentEntry."Applying Entry" := true;
        PaymentEntry."Amount to Apply" := PaymentEntry."Remaining Amount";
        Codeunit.Run(Codeunit::"Cust. Entry-Edit", PaymentEntry);

        ApplyUnapplyParameters."Document No." := PaymentEntry."Document No.";
        // What the Apply Customer Entries page asks for when the company makes journal templates
        // mandatory.
        GLSetup.Get();
        if GLSetup."Journal Templ. Name Mandatory" then begin
            ApplyUnapplyParameters."Journal Template Name" := GLSetup."Apply Jnl. Template Name";
            ApplyUnapplyParameters."Journal Batch Name" := GLSetup."Apply Jnl. Batch Name";
        end;
        Assert.IsTrue(CustEntryApplyPostedEntries.Apply(PaymentEntry, ApplyUnapplyParameters), 'The payment should apply to the invoice.');
        Assert.IsFalse(InvoiceIsOpen(SalesInvHeader), 'The application should close the invoice.');
    end;

    local procedure AssertSentPaid(InvoiceNo: Code[20]; PaymentEntryNo: Integer; ROId: Text)
    var
        SalesInvHeader: Record "Sales Invoice Header";
        ROObj: JsonObject;
    begin
        SalesInvHeader.Get(InvoiceNo);
        Assert.IsFalse(InvoiceIsOpen(SalesInvHeader), 'The payment should close the invoice.');
        Assert.IsTrue(SalesInvHeader."FRI Sent Payment", StrSubstNo('The payment should be sent to Fleetrock: %1', LastLoggedError(ROId)));
        Assert.AreEqual(PaymentEntryNo, SalesInvHeader."FRI Sent Payment Entry No.", 'The invoice should record the payment whose Paid was sent.');
        ROObj := ROHelper.GetRepairOrder(ROId);
        Assert.AreEqual('Paid', JsonMgt.GetJsonValueAsText(ROObj, 'status'), 'The repair order should be Paid in Fleetrock.');
        Assert.AreNotEqual('', JsonMgt.GetJsonValueAsText(ROObj, 'date_invoice_paid'), 'The repair order should have a paid date.');
    end;

    local procedure AssertSentUnpaid(InvoiceNo: Code[20]; ROId: Text)
    var
        SalesInvHeader: Record "Sales Invoice Header";
        ImportEntry: Record "FRI Import/Export Entry";
        ROObj: JsonObject;
    begin
        SalesInvHeader.Get(InvoiceNo);
        Assert.IsTrue(InvoiceIsOpen(SalesInvHeader), 'The invoice should be open again.');
        Assert.IsFalse(SalesInvHeader."FRI Sent Payment", 'The invoice should no longer count as sent.');
        Assert.AreEqual(0, SalesInvHeader."FRI Sent Payment Entry No.", 'The invoice should no longer record a sent payment.');
        ImportEntry.SetRange("Fleetrock ID", CopyStr(ROId, 1, MaxStrLen(ImportEntry."Fleetrock ID")));
        ImportEntry.SetRange("Event Type", ImportEntry."Event Type"::Unpaid);
        ImportEntry.SetRange(Success, true);
        Assert.IsFalse(ImportEntry.IsEmpty(), StrSubstNo('Clearing the paid status should be logged as sent: %1', LastLoggedError(ROId)));
        ROObj := ROHelper.GetRepairOrder(ROId);
        Assert.AreEqual('Invoiced', JsonMgt.GetJsonValueAsText(ROObj, 'status'), 'The repair order should be back to Invoiced in Fleetrock.');
        Assert.AreEqual('', JsonMgt.GetJsonValueAsText(ROObj, 'date_invoice_paid'), 'The repair order should have no paid date.');
    end;

    local procedure LastLoggedError(ROId: Text): Text
    var
        ImportEntry: Record "FRI Import/Export Entry";
    begin
        ImportEntry.SetRange("Fleetrock ID", CopyStr(ROId, 1, MaxStrLen(ImportEntry."Fleetrock ID")));
        ImportEntry.SetRange(Success, false);
        if ImportEntry.FindLast() then
            exit(ImportEntry."Error Message");
    end;

    local procedure PaidDate(ROId: Text): Text
    begin
        exit(RepairOrderValue(ROId, 'date_invoice_paid'));
    end;

    local procedure RepairOrderValue(ROId: Text; FieldName: Text): Text
    var
        ROObj: JsonObject;
    begin
        ROObj := ROHelper.GetRepairOrder(ROId);
        exit(JsonMgt.GetJsonValueAsText(ROObj, FieldName));
    end;

    local procedure FirstPaymentDate(var SalesInvHeader: Record "Sales Invoice Header"): Date
    begin
        exit(SalesInvHeader."Posting Date");
    end;

    // The work date when posting allows it, so the second payment closes the invoice on a different
    // date from the first and the paid date it sends can be told apart.
    local procedure SecondPaymentDate(var SalesInvHeader: Record "Sales Invoice Header"): Date
    var
        UserSetupMgt: Codeunit "User Setup Management";
    begin
        if (WorkDate() > SalesInvHeader."Posting Date") and UserSetupMgt.IsPostingDateValid(WorkDate()) then
            exit(WorkDate());
        exit(SalesInvHeader."Posting Date");
    end;

    local procedure InvoiceIsOpen(var SalesInvHeader: Record "Sales Invoice Header"): Boolean
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
    begin
        FindInvoiceEntry(SalesInvHeader, CustLedgerEntry);
        exit(CustLedgerEntry.Open);
    end;

    local procedure InvoiceRemainingAmount(var SalesInvHeader: Record "Sales Invoice Header"): Decimal
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
    begin
        FindInvoiceEntry(SalesInvHeader, CustLedgerEntry);
        CustLedgerEntry.CalcFields("Remaining Amount");
        exit(CustLedgerEntry."Remaining Amount");
    end;

    local procedure FindInvoiceEntry(var SalesInvHeader: Record "Sales Invoice Header"; var CustLedgerEntry: Record "Cust. Ledger Entry")
    begin
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::Invoice);
        CustLedgerEntry.SetRange("Document No.", SalesInvHeader."No.");
        CustLedgerEntry.SetRange("Customer No.", SalesInvHeader."Bill-to Customer No.");
        Assert.IsTrue(CustLedgerEntry.FindFirst(), StrSubstNo('Invoice %1 should have a customer ledger entry.', SalesInvHeader."No."));
    end;

    local procedure LastCustLedgerEntryNo(): Integer
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
    begin
        if CustLedgerEntry.FindLast() then
            exit(CustLedgerEntry."Entry No.");
    end;

    local procedure ClearSettlementBatch()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        GenJnlLine: Record "Gen. Journal Line";
    begin
        AlvysSetup.Get();
        GenJnlLine.SetRange("Journal Template Name", AlvysSetup."Payment Journal Template");
        GenJnlLine.SetRange("Journal Batch Name", AlvysSetup."Payment Journal Batch");
        GenJnlLine.DeleteAll(true);
    end;

    /// <summary>
    /// An open posted sales invoice in local currency that a payment can post against on its own
    /// posting date, with dimensions both the customer and the settlement balancing account accept.
    /// </summary>
    local procedure OpenPostedInvoiceNo(): Code[20]
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
        SalesInvHeader: Record "Sales Invoice Header";
        UserSetupMgt: Codeunit "User Setup Management";
    begin
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::Invoice);
        CustLedgerEntry.SetRange(Open, true);
        CustLedgerEntry.SetRange("Currency Code", '');
        CustLedgerEntry.SetAutoCalcFields("Remaining Amount");
        if CustLedgerEntry.FindSet() then
            repeat
                if CustLedgerEntry."Remaining Amount" > 0 then
                    if SalesInvHeader.Get(CustLedgerEntry."Document No.") then
                        if UserSetupMgt.IsPostingDateValid(SalesInvHeader."Posting Date") then
                            if PaymentDimensionsWouldPost(SalesInvHeader) then
                                exit(SalesInvHeader."No.");
            until CustLedgerEntry.Next() = 0;
        Assert.Fail('The company needs an open posted sales invoice dated inside the allowed posting range whose dimensions satisfy both the customer and the settlement balancing account.');
    end;

    local procedure PaymentDimensionsWouldPost(var SalesInvHeader: Record "Sales Invoice Header"): Boolean
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        Customer: Record Customer;
        CustPostingGroup: Record "Customer Posting Group";
        DimMgt: Codeunit DimensionManagement;
        TableID: array[10] of Integer;
        AccountNo: array[10] of Code[20];
    begin
        AlvysSetup.Get();
        TableID[1] := Database::Customer;
        AccountNo[1] := SalesInvHeader."Bill-to Customer No.";
        TableID[2] := Database::"G/L Account";
        AccountNo[2] := AlvysSetup."Bal. Account No.";
        if Customer.Get(SalesInvHeader."Bill-to Customer No.") then
            if CustPostingGroup.Get(Customer."Customer Posting Group") then begin
                TableID[3] := Database::"G/L Account";
                AccountNo[3] := CustPostingGroup."Receivables Account";
            end;
        exit(DimMgt.CheckDimValuePosting(TableID, AccountNo, SalesInvHeader."Dimension Set ID"));
    end;

    local procedure CleanUp(ROId: Text)
    begin
        if not TestMode.GetKeepData() then
            ROHelper.DeleteRepairOrder(ROId);
    end;

    var
        FleetrockSetup: Record "FRI Fleetrock Setup";
        Assert: Codeunit "BAASIT Assert";
        FleetrockMgt: Codeunit "FRI Fleetrock Mgt.";
        JsonMgt: Codeunit "FRI Json Mgt.";
        ROHelper: Codeunit "BAASIT Fleetrock RO Helper";
        TestMode: Codeunit "BAASIT Test Mode";
}
