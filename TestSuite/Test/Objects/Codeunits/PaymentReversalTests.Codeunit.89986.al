codeunit 89986 "BAASIT Payment Reversal Tests"
{
    // [FEATURE] [Alvys Sales Integration] [Payment Reversal]
    //
    // A settled Alvys deduction has been taken from the owner operator's pay and Alvys cannot take
    // it back. When a payment applied to its invoice is unapplied or reversed, the deduction is
    // flagged, its settlement no longer counts as posted, and one Alvys sales entry says what to do;
    // closing the invoice again clears all of that. The tests drive real postings in Business
    // Central: a payment from the Alvys settlement batch against an open posted invoice the company
    // already has, carrying deductions the test logs on it.
    //
    // The warning dialogs cannot be shown over SOAP, so their texts are checked through the
    // procedures that build them.
    //
    // Not part of the PRODUCTION suite (see "BAASIT Test Run Mgt.".SuiteCodeunits): they post,
    // unapply and reverse payments and run the settlement poll.

#if not PRODUCTION
    Subtype = Test;
    TestPermissions = Disabled;
#endif
    Permissions = tabledata "Sales Invoice Header" = RIMD;

#if not PRODUCTION
    [Test]
#endif
    procedure UnapplyFlagsSettledDeductionAndLogsOneEntry()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        PaymentEntryNo: Integer;
        InvoiceAmount: Decimal;
    begin
        // [SCENARIO] Unapplying the payment that closed an invoice with a settled deduction reopens
        // the invoice; the deduction is flagged, no longer counts as posted, and one entry says so.
        Initialize();

        // [GIVEN] An invoice with a settled deduction, closed by a payment
        PrepareInvoice(SalesInvHeader);
        InvoiceAmount := InvoiceRemainingAmount(SalesInvHeader);
        SettledDeduction(SalesInvHeader."No.", -InvoiceAmount, 0, false, AlvysDeduction);
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");
        AssertNotFlagged(AlvysDeduction, true);

        // [WHEN] The payment is unapplied
        UnapplyPayment(PaymentEntryNo);

        // [THEN] The deduction is flagged and one entry carries the unapply text
        Assert.IsTrue(InvoiceIsOpen(SalesInvHeader), 'The invoice should be open again.');
        AssertFlagged(AlvysDeduction, ExpectedEntryText(PaymentNo(PaymentEntryNo), AlvysDeduction, 'unapplied', InvoiceAmount));
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ReversingTheUnappliedPaymentRewordsTheSameEntry()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        PaymentEntryNo: Integer;
        InvoiceAmount: Decimal;
    begin
        // [SCENARIO] Business Central reverses a payment only once it is unapplied. The reversal
        // keeps the one entry the unapply logged, now saying the payment was reversed.
        Initialize();

        // [GIVEN] An invoice with a settled deduction whose payment has been unapplied
        PrepareInvoice(SalesInvHeader);
        InvoiceAmount := InvoiceRemainingAmount(SalesInvHeader);
        SettledDeduction(SalesInvHeader."No.", -InvoiceAmount, 0, false, AlvysDeduction);
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");
        UnapplyPayment(PaymentEntryNo);

        // [WHEN] The payment is reversed
        ReversePayment(PaymentEntryNo);

        // [THEN] Still one entry, with the reversal text, and the deduction stays flagged
        AssertFlagged(AlvysDeduction, ExpectedEntryText(PaymentNo(PaymentEntryNo), AlvysDeduction, 'reversed', InvoiceAmount));
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ReversalFlagsDeductionTheUnapplyLeftUnflagged()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        PaymentEntryNo: Integer;
        InvoiceAmount: Decimal;
    begin
        // [SCENARIO] A payment unapplied before the deduction could be flagged (by an earlier
        // version of the app) is reversed: the reversal flags the deduction and logs the entry.
        Initialize();

        // [GIVEN] An invoice reopened by an unapply that left its settled deduction unflagged
        PrepareInvoice(SalesInvHeader);
        InvoiceAmount := InvoiceRemainingAmount(SalesInvHeader);
        SettledDeduction(SalesInvHeader."No.", -InvoiceAmount, 0, false, AlvysDeduction);
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");
        UnapplyPayment(PaymentEntryNo);
        UndoFlag(AlvysDeduction);

        // [WHEN] The payment is reversed
        ReversePayment(PaymentEntryNo);

        // [THEN] The deduction is flagged and one entry carries the reversal text
        AssertFlagged(AlvysDeduction, ExpectedEntryText(PaymentNo(PaymentEntryNo), AlvysDeduction, 'reversed', InvoiceAmount));
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ApplyEntriesClosingTheInvoiceClearsTheFlag()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        PaymentEntryNo: Integer;
    begin
        // [SCENARIO] Applying the unapplied payment to the invoice again through Apply Entries
        // closes it, which clears the flag, counts the settlement as posted and resolves the entry.
        Initialize();

        // [GIVEN] A flagged deduction on an invoice reopened by an unapply
        PrepareInvoice(SalesInvHeader);
        SettledDeduction(SalesInvHeader."No.", -InvoiceRemainingAmount(SalesInvHeader), 0, false, AlvysDeduction);
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");
        UnapplyPayment(PaymentEntryNo);
        AssertFlaggedOnly(AlvysDeduction);

        // [WHEN] The payment is applied to the invoice again
        ApplyPaymentToInvoice(PaymentEntryNo, SalesInvHeader);

        // [THEN] The flag is cleared and the entry resolved
        AssertNotFlagged(AlvysDeduction, true);
        AssertEntryResolved(AlvysDeduction);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure NewPaymentClosingTheInvoiceClearsTheFlag()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        PaymentEntryNo: Integer;
    begin
        // [SCENARIO] After the payment is unapplied and reversed, a new payment posted against the
        // invoice closes it again, which clears the flag and resolves the entry.
        Initialize();

        // [GIVEN] A flagged deduction whose payment was unapplied and reversed
        PrepareInvoice(SalesInvHeader);
        SettledDeduction(SalesInvHeader."No.", -InvoiceRemainingAmount(SalesInvHeader), 0, false, AlvysDeduction);
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");
        UnapplyPayment(PaymentEntryNo);
        ReversePayment(PaymentEntryNo);
        AssertFlaggedOnly(AlvysDeduction);

        // [WHEN] A new payment for the invoice is posted
        PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");

        // [THEN] The flag is cleared and the entry resolved
        Assert.IsFalse(InvoiceIsOpen(SalesInvHeader), 'The new payment should close the invoice.');
        AssertNotFlagged(AlvysDeduction, true);
        AssertEntryResolved(AlvysDeduction);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure InvoiceWithoutSettledDeductionTriggersNothing()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        DetailedCustLedgEntry: Record "Detailed Cust. Ledg. Entry";
        CustEntryApplyPostedEntries: Codeunit "CustEntry-Apply Posted Entries";
        PaymentEntryNo: Integer;
    begin
        // [SCENARIO] A deduction on the invoice that Alvys has not settled yet is not affected by its
        // payment being unapplied or reversed, and no warning would be shown for it.
        Initialize();

        // [GIVEN] An invoice whose deduction is not settled, closed by a payment
        PrepareInvoice(SalesInvHeader);
        SettledDeduction(SalesInvHeader."No.", -InvoiceRemainingAmount(SalesInvHeader), 0, false, AlvysDeduction);
        AlvysDeduction."Settlement Applied" := false;
        AlvysDeduction."Settlement Posted" := false;
        AlvysDeduction.Modify();
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");

        // [THEN] No warning would be shown
        DetailedCustLedgEntry.Get(CustEntryApplyPostedEntries.FindLastApplEntry(PaymentEntryNo));
        Assert.AreEqual('', PaymentReversalMgt.UnapplyWarning(DetailedCustLedgEntry), 'No unapply warning is expected without a settled deduction.');
        Assert.AreEqual('', PaymentReversalMgt.ReversalWarning(PaymentEntryNo), 'No reversal warning is expected without a settled deduction.');

        // [WHEN] The payment is unapplied and reversed, and paid again
        UnapplyPayment(PaymentEntryNo);
        ReversePayment(PaymentEntryNo);
        PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");

        // [THEN] The deduction is untouched and nothing is logged for it
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsFalse(AlvysDeduction."Payment Reversed", 'A deduction not settled should not be flagged.');
        Assert.IsFalse(AlvysDeduction."Settlement Posted", 'A deduction not settled should keep Settlement Posted off.');
        AlvysEntry.SetRange("Deduction Id", AlvysDeduction.Id);
        Assert.IsTrue(AlvysEntry.IsEmpty(), 'Nothing should be logged for a deduction not settled.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SplitPartsOnOneInvoiceAreEachFlagged()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        SplitDeduction, FirstPart, SecondPart : Record "BAASI Alvys Deduction";
        PaymentEntryNo: Integer;
        InvoiceAmount, FirstPartAmount : Decimal;
        Payment: Code[20];
    begin
        // [SCENARIO] A deduction split in Alvys is settled by its parts. Unapplying the invoice's
        // payment flags each settled part with an entry of its own; the deduction they were split
        // from is not flagged, but no longer counts as posted either until the invoice closes again.
        Initialize();

        // [GIVEN] An invoice with a deduction split into two settled parts, closed by a payment
        PrepareInvoice(SalesInvHeader);
        InvoiceAmount := InvoiceRemainingAmount(SalesInvHeader);
        FirstPartAmount := Round(InvoiceAmount / 2);
        SettledDeduction(SalesInvHeader."No.", -InvoiceAmount, 0, false, SplitDeduction);
        SplitDeduction."Split in Alvys" := true;
        SplitDeduction.Modify();
        SettledDeduction(SalesInvHeader."No.", -FirstPartAmount, SplitDeduction."Entry No.", false, FirstPart);
        SettledDeduction(SalesInvHeader."No.", -(InvoiceAmount - FirstPartAmount), SplitDeduction."Entry No.", false, SecondPart);
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");
        Payment := PaymentNo(PaymentEntryNo);

        // [WHEN] The payment is unapplied
        UnapplyPayment(PaymentEntryNo);

        // [THEN] Each part is flagged with its own entry; the split deduction rolls up as not posted
        AssertFlagged(FirstPart, ExpectedEntryText(Payment, FirstPart, 'unapplied', InvoiceAmount));
        AssertFlagged(SecondPart, ExpectedEntryText(Payment, SecondPart, 'unapplied', InvoiceAmount));
        SplitDeduction.Get(SplitDeduction."Entry No.");
        Assert.IsFalse(SplitDeduction."Payment Reversed", 'The deduction the parts were split from should not be flagged itself.');
        Assert.IsFalse(SplitDeduction."Settlement Posted", 'The split deduction should not count as posted while its parts do not.');

        // [WHEN] The payment is applied again
        ApplyPaymentToInvoice(PaymentEntryNo, SalesInvHeader);

        // [THEN] Both parts are cleared and the split deduction counts as posted again
        AssertNotFlagged(FirstPart, true);
        AssertNotFlagged(SecondPart, true);
        AssertEntryResolved(FirstPart);
        AssertEntryResolved(SecondPart);
        SplitDeduction.Get(SplitDeduction."Entry No.");
        Assert.IsTrue(SplitDeduction."Settlement Posted", 'The split deduction should count as posted again.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure HandPaidDeductionIsFlaggedAndCleared()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        PaymentEntryNo: Integer;
        InvoiceAmount: Decimal;
    begin
        // [SCENARIO] A deduction whose invoice was paid by hand before Alvys settled it ("Invoice
        // Already Closed") is flagged when that payment is unapplied too. Closing the invoice again
        // clears the flag and leaves Settlement Posted off, as no settlement line was ever posted.
        Initialize();

        // [GIVEN] An invoice paid by hand, with a deduction settled on it as already closed
        PrepareInvoice(SalesInvHeader);
        InvoiceAmount := InvoiceRemainingAmount(SalesInvHeader);
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");
        SettledDeduction(SalesInvHeader."No.", -InvoiceAmount, 0, true, AlvysDeduction);

        // [WHEN] The payment is unapplied
        UnapplyPayment(PaymentEntryNo);

        // [THEN] The deduction is flagged with the unapply text
        AssertFlagged(AlvysDeduction, ExpectedEntryText(PaymentNo(PaymentEntryNo), AlvysDeduction, 'unapplied', InvoiceAmount));

        // [WHEN] The payment is applied again
        ApplyPaymentToInvoice(PaymentEntryNo, SalesInvHeader);

        // [THEN] The flag is cleared, Settlement Posted stays off and the entry is resolved
        AssertNotFlagged(AlvysDeduction, false);
        AssertEntryResolved(AlvysDeduction);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure PollLeavesFlaggedDeductionAlone()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        GenJnlLine: Record "Gen. Journal Line";
        PaymentEntryNo: Integer;
    begin
        // [SCENARIO] A flagged deduction is still settled as far as the settlement poll is
        // concerned: the poll does not apply or post it again.
        Initialize();

        // [GIVEN] A flagged deduction on an invoice reopened by an unapply
        PrepareInvoice(SalesInvHeader);
        SettledDeduction(SalesInvHeader."No.", -InvoiceRemainingAmount(SalesInvHeader), 0, false, AlvysDeduction);
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");
        UnapplyPayment(PaymentEntryNo);
        AssertFlaggedOnly(AlvysDeduction);

        // [WHEN] The settlement poll runs as the job queue runs it
        Commit();
        Assert.IsTrue(Codeunit.Run(Codeunit::"BAASI Alvys Settlement Poll"), StrSubstNo('The scheduled poll should end normally: %1', GetLastErrorText()));

        // [THEN] Nothing is written for the deduction, and it stays flagged on an open invoice
        GenJnlLine.SetRange("BAASI Alvys Deduction Id", AlvysDeduction.Id);
        Assert.IsTrue(GenJnlLine.IsEmpty(), 'The poll should not write a settlement line for a flagged deduction.');
        Assert.IsTrue(InvoiceIsOpen(SalesInvHeader), 'The poll should not close the invoice again.');
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Settlement Applied", 'The deduction should stay applied.');
        Assert.IsTrue(AlvysDeduction."Payment Reversed", 'The deduction should stay flagged.');
        AlvysEntry.SetRange("Deduction Id", AlvysDeduction.Id);
        Assert.AreEqual(1, AlvysEntry.Count(), 'The poll should log nothing more for the deduction.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ApplyByHandRefusedWhileThePaymentIsUnapplied()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction, StaleDeduction : Record "BAASI Alvys Deduction";
        GenJnlLine: Record "Gen. Journal Line";
        PaymentEntryNo, LastEntryNo : Integer;
        InvoiceAmount: Decimal;
        ErrorText: Text;
    begin
        // [SCENARIO] The unapplied payment is still an open credit on the customer, so Apply Settled
        // Deduction must not write a second payment for the reopened invoice. Once the payment is
        // applied again, the action behaves as before: the settlement is posted, so it is refused.
        Initialize();

        // [GIVEN] A flagged deduction on an invoice reopened by an unapply, and the deduction as the
        // page showed it before the unapply
        PrepareInvoice(SalesInvHeader);
        InvoiceAmount := InvoiceRemainingAmount(SalesInvHeader);
        SettledDeduction(SalesInvHeader."No.", -InvoiceAmount, 0, false, AlvysDeduction);
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");
        StaleDeduction.Get(AlvysDeduction."Entry No.");
        UnapplyPayment(PaymentEntryNo);
        AssertFlaggedOnly(AlvysDeduction);
        LastEntryNo := LastCustLedgerEntryNo();

        // [WHEN] The action's checks and the settlement it runs are tried, on the current and on the
        // stale record
        // [THEN] Each is refused with the text that says what to do
        Assert.IsFalse(TryTestCanApplyByHand(AlvysDeduction), 'Apply Settled Deduction should be refused while the payment is unapplied.');
        Assert.ExpectedError(PaymentReversedText(SalesInvHeader."No."));
        Assert.IsFalse(TryTestCanApplyByHand(StaleDeduction), 'Apply Settled Deduction should be refused on a record read before the unapply.');
        Assert.ExpectedError(PaymentReversedText(SalesInvHeader."No."));
        Assert.IsFalse(TryApplySettledDeduction(AlvysDeduction), 'The settlement should be refused while the payment is unapplied.');
        Assert.ExpectedError(PaymentReversedText(SalesInvHeader."No."));

        // [THEN] Nothing was written or posted, and the deduction stays flagged with its one entry
        GenJnlLine.SetRange("BAASI Alvys Deduction Id", AlvysDeduction.Id);
        Assert.IsTrue(GenJnlLine.IsEmpty(), 'No settlement line should be written for the reopened invoice.');
        Assert.AreEqual(LastEntryNo, LastCustLedgerEntryNo(), 'Nothing should be posted.');
        Assert.IsTrue(InvoiceIsOpen(SalesInvHeader), 'The invoice should stay open.');
        AssertFlagged(AlvysDeduction, ExpectedEntryText(PaymentNo(PaymentEntryNo), AlvysDeduction, 'unapplied', InvoiceAmount));

        // [WHEN] The original payment is applied to the invoice again
        ApplyPaymentToInvoice(PaymentEntryNo, SalesInvHeader);
        AssertNotFlagged(AlvysDeduction, true);

        // [THEN] The action is refused as for any posted settlement, not for the unapply
        Assert.IsFalse(TryTestCanApplyByHand(AlvysDeduction), 'Apply Settled Deduction should be refused once the settlement counts as posted again.');
        ErrorText := GetLastErrorText();
        Assert.IsTrue(StrPos(ErrorText, AlvysDeduction.FieldCaption("Settlement Posted")) > 0, StrSubstNo('The refusal should be about Settlement Posted: %1', ErrorText));
        Assert.AreEqual(0, StrPos(ErrorText, 'unapplied or reversed'), StrSubstNo('The refusal should no longer mention the unapply: %1', ErrorText));
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ApplyByHandRefusedOnceThePaymentIsReversed()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        GenJnlLine: Record "Gen. Journal Line";
        PaymentEntryNo, LastEntryNo : Integer;
        InvoiceAmount: Decimal;
    begin
        // [SCENARIO] After the payment is unapplied and reversed, Apply Settled Deduction is still
        // refused: whoever posts the new payment decides it, not the action.
        Initialize();

        // [GIVEN] A flagged deduction whose payment was unapplied and reversed
        PrepareInvoice(SalesInvHeader);
        InvoiceAmount := InvoiceRemainingAmount(SalesInvHeader);
        SettledDeduction(SalesInvHeader."No.", -InvoiceAmount, 0, false, AlvysDeduction);
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");
        UnapplyPayment(PaymentEntryNo);
        ReversePayment(PaymentEntryNo);
        LastEntryNo := LastCustLedgerEntryNo();

        // [WHEN] The action's checks and the settlement it runs are tried
        // [THEN] Both are refused, nothing is written or posted, and the deduction stays flagged
        Assert.IsFalse(TryTestCanApplyByHand(AlvysDeduction), 'Apply Settled Deduction should be refused once the payment is reversed.');
        Assert.ExpectedError(PaymentReversedText(SalesInvHeader."No."));
        Assert.IsFalse(TryApplySettledDeduction(AlvysDeduction), 'The settlement should be refused once the payment is reversed.');
        Assert.ExpectedError(PaymentReversedText(SalesInvHeader."No."));
        GenJnlLine.SetRange("BAASI Alvys Deduction Id", AlvysDeduction.Id);
        Assert.IsTrue(GenJnlLine.IsEmpty(), 'No settlement line should be written for the reopened invoice.');
        Assert.AreEqual(LastEntryNo, LastCustLedgerEntryNo(), 'Nothing should be posted.');
        AssertFlagged(AlvysDeduction, ExpectedEntryText(PaymentNo(PaymentEntryNo), AlvysDeduction, 'reversed', InvoiceAmount));
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure WarningTextForOneInvoice()
    var
        TempAlvysDeduction: Record "BAASI Alvys Deduction" temporary;
    begin
        // [SCENARIO] The warning for a payment on one invoice names the payment and the invoice, in
        // the wording for a reversal and for an unapply.
        // [GIVEN] Two settled deductions (parts of one split) on the same invoice
        TempDeduction(TempAlvysDeduction, 1, 'PSI-00051336', -500, '7450');
        TempDeduction(TempAlvysDeduction, 2, 'PSI-00051336', -538.72, '7450');

        // [THEN] The one-invoice texts
        Assert.AreEqual(
            'Payment RCT004022 for sales invoice PSI-00051336 has a settled Alvys deduction.\Reversing the payment will not reverse the related Alvys deduction, do you want to continue?',
            PaymentReversalMgt.WarningText('RCT004022', TempAlvysDeduction, false), 'Reversal warning for one invoice');
        Assert.AreEqual(
            'Payment RCT004022 for sales invoice PSI-00051336 has a settled Alvys deduction.\Unapplying the payment will not reverse the related Alvys deduction, do you want to continue?',
            PaymentReversalMgt.WarningText('RCT004022', TempAlvysDeduction, true), 'Unapply warning for one invoice');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure WarningTextForSeveralInvoices()
    var
        TempAlvysDeduction: Record "BAASI Alvys Deduction" temporary;
    begin
        // [SCENARIO] The warning for a payment on several invoices lists each invoice once, with the
        // total its settled deductions took and its truck.
        // [GIVEN] One deduction on one invoice and two split parts on another
        TempDeduction(TempAlvysDeduction, 1, 'PSI-00051336', -1038.72, '7450');
        TempDeduction(TempAlvysDeduction, 2, 'PSI-00055785', -100, 'TEST420');
        TempDeduction(TempAlvysDeduction, 3, 'PSI-00055785', -38.72, 'TEST420');

        // [THEN] The several-invoices texts
        Assert.AreEqual(
            'Payment RCT004022 for the following sales invoices, has one or more settled Alvys deductions.\Reversing the payment will not reverse the related Alvys deductions, do you want to continue?\PSI-00051336 (1,038.72, truck 7450)\PSI-00055785 (138.72, truck TEST420)',
            PaymentReversalMgt.WarningText('RCT004022', TempAlvysDeduction, false), 'Reversal warning for several invoices');
        Assert.AreEqual(
            'Payment RCT004022 for the following sales invoices, has one or more settled Alvys deductions.\Unapplying the payment will not reverse the related Alvys deductions, do you want to continue?\PSI-00051336 (1,038.72, truck 7450)\PSI-00055785 (138.72, truck TEST420)',
            PaymentReversalMgt.WarningText('RCT004022', TempAlvysDeduction, true), 'Unapply warning for several invoices');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure WarningsNameThePaymentAndItsInvoice()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        DetailedCustLedgEntry: Record "Detailed Cust. Ledg. Entry";
        CustEntryApplyPostedEntries: Codeunit "CustEntry-Apply Posted Entries";
        PaymentEntryNo: Integer;
        Payment: Code[20];
    begin
        // [SCENARIO] The warnings are built from the ledger: the unapply warning from the
        // application about to be unapplied, the reversal warning from the invoices the payment was
        // applied to, which it no longer is once unapplied.
        Initialize();

        // [GIVEN] An invoice with a settled deduction, closed by a payment
        PrepareInvoice(SalesInvHeader);
        SettledDeduction(SalesInvHeader."No.", -InvoiceRemainingAmount(SalesInvHeader), 0, false, AlvysDeduction);
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");
        Payment := PaymentNo(PaymentEntryNo);

        // [THEN] Unapplying it would warn about the invoice
        DetailedCustLedgEntry.Get(CustEntryApplyPostedEntries.FindLastApplEntry(PaymentEntryNo));
        Assert.AreEqual(
            StrSubstNo('Payment %1 for sales invoice %2 has a settled Alvys deduction.\Unapplying the payment will not reverse the related Alvys deduction, do you want to continue?', Payment, SalesInvHeader."No."),
            PaymentReversalMgt.UnapplyWarning(DetailedCustLedgEntry), 'Unapply warning');

        // [WHEN] It is unapplied
        UnapplyPayment(PaymentEntryNo);

        // [THEN] Reversing it would warn about the invoice it was applied to
        Assert.AreEqual(
            StrSubstNo('Payment %1 for sales invoice %2 has a settled Alvys deduction.\Reversing the payment will not reverse the related Alvys deduction, do you want to continue?', Payment, SalesInvHeader."No."),
            PaymentReversalMgt.ReversalWarning(PaymentEntryNo), 'Reversal warning');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure PostingGoesThroughWhenTheBookkeepingFails()
    var
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        FailDeductionModify: Codeunit "BAASIT Fail Deduction Modify";
        PaymentEntryNo: Integer;
    begin
        // [SCENARIO] The bookkeeping never stops a posting: with every change to the deduction
        // refused, the unapply and the application that follows both post, and nothing is logged.
        Initialize();

        // [GIVEN] An invoice with a settled deduction, closed by a payment
        PrepareInvoice(SalesInvHeader);
        SettledDeduction(SalesInvHeader."No.", -InvoiceRemainingAmount(SalesInvHeader), 0, false, AlvysDeduction);
        PaymentEntryNo := PostPayment(SalesInvHeader, SalesInvHeader."Posting Date");

        // [WHEN] The payment is unapplied while the deduction cannot be changed
        BindSubscription(FailDeductionModify);
        UnapplyPayment(PaymentEntryNo);
        UnbindSubscription(FailDeductionModify);

        // [THEN] The unapply posted, the deduction is not flagged and nothing is logged
        Assert.IsTrue(InvoiceIsOpen(SalesInvHeader), 'The unapply should post.');
        AssertNotFlagged(AlvysDeduction, true);
        AlvysEntry.SetRange("Deduction Id", AlvysDeduction.Id);
        Assert.IsTrue(AlvysEntry.IsEmpty(), 'Nothing should be logged when the deduction cannot be flagged.');

        // [GIVEN] The payment applied again and unapplied, flagging the deduction
        ApplyPaymentToInvoice(PaymentEntryNo, SalesInvHeader);
        UnapplyPayment(PaymentEntryNo);
        AssertFlaggedOnly(AlvysDeduction);

        // [WHEN] The payment is applied again while the deduction cannot be changed
        BindSubscription(FailDeductionModify);
        ApplyPaymentToInvoice(PaymentEntryNo, SalesInvHeader);
        UnbindSubscription(FailDeductionModify);

        // [THEN] The application posted and the deduction stays flagged
        Assert.IsFalse(InvoiceIsOpen(SalesInvHeader), 'The application should post.');
        AssertFlaggedOnly(AlvysDeduction);
    end;

    [TryFunction]
    local procedure TryTestCanApplyByHand(var AlvysDeduction: Record "BAASI Alvys Deduction")
    var
        AlvysSettlementPoll: Codeunit "BAASI Alvys Settlement Poll";
    begin
        AlvysSettlementPoll.TestCanApplyByHand(AlvysDeduction);
    end;

    [TryFunction]
    local procedure TryApplySettledDeduction(var AlvysDeduction: Record "BAASI Alvys Deduction")
    var
        AlvysSettlementPoll: Codeunit "BAASI Alvys Settlement Poll";
    begin
        AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);
    end;

    local procedure Initialize()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
    begin
        AlvysSetup.Get();
        AlvysSetup.TestField("Payment Journal Template");
        AlvysSetup.TestField("Payment Journal Batch");
        AlvysSetup.TestField("Bal. Account No.");
        ClearSettlementBatch();
    end;

    /// <summary>
    /// An open posted invoice the company already has, with no Alvys deduction of its own, cleared
    /// of its Fleetrock repair order so its payments are not sent to Fleetrock.
    /// </summary>
    local procedure PrepareInvoice(var SalesInvHeader: Record "Sales Invoice Header")
    begin
        SalesInvHeader.Get(OpenPostedInvoiceNo());
        SalesInvHeader."FRI Fleetrock Repair Order No." := '';
        SalesInvHeader."FRI Sent Payment" := false;
        SalesInvHeader."FRI Sent Payment DateTime" := 0DT;
        SalesInvHeader."FRI Sent Payment Entry No." := 0;
        SalesInvHeader.Modify();
    end;

    /// <summary>
    /// Logs a deduction on the posted invoice that Alvys has settled and whose settlement counts as
    /// posted, or, for one settled on an invoice already closed, as nothing posted.
    /// </summary>
    local procedure SettledDeduction(InvoiceNo: Code[20]; Amount: Decimal; SplitFromEntryNo: Integer; InvoiceAlreadyClosed: Boolean; var AlvysDeduction: Record "BAASI Alvys Deduction")
    var
        AlvysDeduction2: Record "BAASI Alvys Deduction";
        EntryNo: Integer;
    begin
        if AlvysDeduction2.FindLast() then
            EntryNo := AlvysDeduction2."Entry No.";
        AlvysDeduction.Init();
        AlvysDeduction."Entry No." := EntryNo + 1;
        AlvysDeduction.Id := CopyStr(LowerCase(DelChr(Format(CreateGuid()), '=', '{}')), 1, MaxStrLen(AlvysDeduction.Id));
        AlvysDeduction.Description := CopyStr('BAASIT payment reversal ' + AlvysDeduction.Id, 1, MaxStrLen(AlvysDeduction.Description));
        AlvysDeduction.Amount := Amount;
        AlvysDeduction.Date := WorkDate();
        AlvysDeduction."Truck Number" := 'TEST420';
        AlvysDeduction."Document Type" := AlvysDeduction."Document Type"::"Sales Invoice";
        AlvysDeduction."Posted Document No." := InvoiceNo;
        AlvysDeduction."Split From Entry No." := SplitFromEntryNo;
        AlvysDeduction."Is Paid" := true;
        AlvysDeduction."Statement No." := 1;
        AlvysDeduction."Statement Date" := WorkDate();
        AlvysDeduction."Settlement Applied" := true;
        AlvysDeduction."Settlement Applied At" := CurrentDateTime();
        AlvysDeduction."Invoice Already Closed" := InvoiceAlreadyClosed;
        AlvysDeduction."Settlement Posted" := not InvoiceAlreadyClosed;
        if AlvysDeduction."Settlement Posted" then
            AlvysDeduction."Posted DateTime" := CurrentDateTime();
        AlvysDeduction.Insert(true);
    end;

    local procedure TempDeduction(var TempAlvysDeduction: Record "BAASI Alvys Deduction" temporary; EntryNo: Integer; InvoiceNo: Code[20]; Amount: Decimal; TruckNumber: Text[50])
    begin
        TempAlvysDeduction.Init();
        TempAlvysDeduction."Entry No." := EntryNo;
        TempAlvysDeduction."Posted Document No." := InvoiceNo;
        TempAlvysDeduction.Amount := Amount;
        TempAlvysDeduction."Truck Number" := TruckNumber;
        TempAlvysDeduction."Settlement Applied" := true;
        TempAlvysDeduction.Insert();
    end;

    /// <summary>
    /// Puts the deduction back as it was before the unapply flagged it, as an unapply posted by an
    /// earlier version of the app would have left it.
    /// </summary>
    local procedure UndoFlag(var AlvysDeduction: Record "BAASI Alvys Deduction")
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        AlvysDeduction."Payment Reversed" := false;
        AlvysDeduction."Payment Reversed At" := 0DT;
        AlvysDeduction."Settlement Posted" := true;
        AlvysDeduction.Modify();
        AlvysEntry.SetRange("Deduction Id", AlvysDeduction.Id);
        AlvysEntry.DeleteAll();
    end;

    local procedure ExpectedEntryText(Payment: Code[20]; var AlvysDeduction: Record "BAASI Alvys Deduction"; ActionWord: Text; InvoiceRemaining: Decimal): Text
    begin
        exit(StrSubstNo('Payment %1 for the settled Alvys deduction on sales invoice %2 (%3, truck %4) was %5 by %6 on %7. The invoice is open again with %8 remaining, but Alvys still shows the deduction paid. Post a new payment for the invoice, or credit the driver in Alvys if the deduction itself was wrong.',
            Payment, AlvysDeduction."Posted Document No.", AmountText(AlvysDeduction.Amount), AlvysDeduction."Truck Number", ActionWord, UserId(), Format(Today()), AmountText(InvoiceRemaining)));
    end;

    local procedure PaymentReversedText(InvoiceNo: Code[20]): Text
    begin
        exit(StrSubstNo('The payment for this deduction was unapplied or reversed. Re-apply the original payment to sales invoice %1 (Apply Entries), or, only if that payment was reversed, post a new payment for the invoice by hand.', InvoiceNo));
    end;

    local procedure AmountText(Amount: Decimal): Text
    begin
        exit(Format(Abs(Amount), 0, '<Precision,2:2><Standard Format,0>'));
    end;

    local procedure AssertFlagged(var AlvysDeduction: Record "BAASI Alvys Deduction"; ExpectedText: Text)
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        AssertFlaggedOnly(AlvysDeduction);
        AlvysEntry.SetRange("Deduction Id", AlvysDeduction.Id);
        Assert.AreEqual(1, AlvysEntry.Count(), StrSubstNo('One entry should be logged for deduction %1.', AlvysDeduction."Entry No."));
        AlvysEntry.FindFirst();
        Assert.AreEqual(ExpectedText, AlvysEntry."Error Message", 'Entry text');
        Assert.IsTrue(AlvysEntry."Document Type" = AlvysEntry."Document Type"::"Posted Sales Invoice", 'The entry should point at the posted invoice.');
        Assert.AreEqual(AlvysDeduction."Posted Document No.", AlvysEntry."Document No.", 'The entry should name the invoice.');
        Assert.AreEqual(0DT, AlvysEntry."Resolved At", 'The entry should be open while the invoice is.');
    end;

    local procedure AssertFlaggedOnly(var AlvysDeduction: Record "BAASI Alvys Deduction")
    begin
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Payment Reversed", StrSubstNo('Deduction %1 should be flagged Payment Reversed.', AlvysDeduction."Entry No."));
        Assert.AreNotEqual(0DT, AlvysDeduction."Payment Reversed At", 'Payment Reversed At should be filled in.');
        Assert.IsFalse(AlvysDeduction."Settlement Posted", 'The settlement should no longer count as posted.');
        Assert.IsTrue(AlvysDeduction."Settlement Applied", 'The deduction should stay applied, out of the poll''s work.');
    end;

    local procedure AssertNotFlagged(var AlvysDeduction: Record "BAASI Alvys Deduction"; ExpectedSettlementPosted: Boolean)
    begin
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsFalse(AlvysDeduction."Payment Reversed", StrSubstNo('Deduction %1 should not be flagged Payment Reversed.', AlvysDeduction."Entry No."));
        Assert.AreEqual(0DT, AlvysDeduction."Payment Reversed At", 'Payment Reversed At should be blank.');
        Assert.AreEqual(ExpectedSettlementPosted, AlvysDeduction."Settlement Posted", 'Settlement Posted');
        Assert.IsTrue(AlvysDeduction."Settlement Applied", 'The deduction should stay applied.');
    end;

    local procedure AssertEntryResolved(var AlvysDeduction: Record "BAASI Alvys Deduction")
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        AlvysEntry.SetRange("Deduction Id", AlvysDeduction.Id);
        Assert.AreEqual(1, AlvysEntry.Count(), 'Closing the invoice again should log no further entry.');
        AlvysEntry.FindFirst();
        Assert.AreNotEqual(0DT, AlvysEntry."Resolved At", 'The entry should be resolved once the invoice is closed again.');
    end;

    local procedure PaymentNo(PaymentEntryNo: Integer): Code[20]
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
    begin
        CustLedgerEntry.Get(PaymentEntryNo);
        exit(CustLedgerEntry."Document No.");
    end;

    /// <summary>
    /// Posts a payment of the invoice's remaining amount from the Alvys settlement batch, applied
    /// to the invoice, and returns its customer ledger entry; built as in "BAASIT Fleetrock Paid
    /// Sync", which explains the MEM entity fields and the batch filters.
    /// </summary>
    local procedure PostPayment(var SalesInvHeader: Record "Sales Invoice Header"; PostingDate: Date): Integer
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        GenJnlLine, LastGenJnlLine : Record "Gen. Journal Line";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        LastEntryNo, ReservedLineNo, LineNo : Integer;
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
        if GenJnlLine."Line No." <> ReservedLineNo then
            if LastGenJnlLine.Get(GenJnlLine."Journal Template Name", GenJnlLine."Journal Batch Name", ReservedLineNo) then
                LastGenJnlLine.Delete(true);
        GenJnlLine.Validate("Posting Date", PostingDate);
        GenJnlLine.Validate("Document Type", GenJnlLine."Document Type"::Payment);
        GenJnlLine.Validate("Account Type", GenJnlLine."Account Type"::Customer);
        GenJnlLine.Validate("Account No.", SalesInvHeader."Bill-to Customer No.");
        GenJnlLine.Validate("Bal. Account Type", GenJnlLine."Bal. Account Type"::"G/L Account");
        GenJnlLine.Validate("Bal. Account No.", AlvysSetup."Bal. Account No.");
        GenJnlLine.Validate(Amount, -InvoiceRemainingAmount(SalesInvHeader));
        GenJnlLine.Validate("Dimension Set ID", SalesInvHeader."Dimension Set ID");
        GenJnlLine.Validate("Applies-to Doc. Type", GenJnlLine."Applies-to Doc. Type"::Invoice);
        GenJnlLine.Validate("Applies-to Doc. No.", SalesInvHeader."No.");
        if GenJnlLine."Shortcut Dimension 1 Code" <> '' then begin
            GenJnlLine.Validate(BssiEntityID, GenJnlLine."Shortcut Dimension 1 Code");
            GenJnlLine.BssiOriginalEntityID := GenJnlLine.BssiEntityID;
        end;
        GenJnlLine.Modify(true);
        Assert.IsTrue(GenJnlLine.IsApplied(), StrSubstNo('The payment line should be applied to invoice %1.', SalesInvHeader."No."));
        LineNo := GenJnlLine."Line No.";
        GenJnlLine.SetRange("Journal Template Name", AlvysSetup."Payment Journal Template");
        GenJnlLine.SetRange("Journal Batch Name", AlvysSetup."Payment Journal Batch");

        Commit();
        Assert.IsTrue(Codeunit.Run(Codeunit::"Gen. Jnl.-Post Batch", GenJnlLine), StrSubstNo('The payment should post: %1', GetLastErrorText()));
        Assert.IsFalse(LastGenJnlLine.Get(AlvysSetup."Payment Journal Template", AlvysSetup."Payment Journal Batch", LineNo),
            StrSubstNo('Batch %1/%2 posted without posting payment line %3.', AlvysSetup."Payment Journal Template", AlvysSetup."Payment Journal Batch", LineNo));

        CustLedgerEntry.SetFilter("Entry No.", '>%1', LastEntryNo);
        CustLedgerEntry.SetRange("Customer No.", SalesInvHeader."Bill-to Customer No.");
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::Payment);
        Assert.IsTrue(CustLedgerEntry.FindFirst(), StrSubstNo('No payment customer ledger entry after entry %1 for invoice %2.', LastEntryNo, SalesInvHeader."No."));
        Assert.IsFalse(InvoiceIsOpen(SalesInvHeader), 'The payment should close the invoice.');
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
    /// Applies the posted payment to the invoice the way the Apply Customer Entries page does.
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
        GLSetup.Get();
        if GLSetup."Journal Templ. Name Mandatory" then begin
            ApplyUnapplyParameters."Journal Template Name" := GLSetup."Apply Jnl. Template Name";
            ApplyUnapplyParameters."Journal Batch Name" := GLSetup."Apply Jnl. Batch Name";
        end;
        Assert.IsTrue(CustEntryApplyPostedEntries.Apply(PaymentEntry, ApplyUnapplyParameters), 'The payment should apply to the invoice.');
        Assert.IsFalse(InvoiceIsOpen(SalesInvHeader), 'The application should close the invoice.');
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
    /// An open posted sales invoice in local currency, with no Alvys deduction logged on it, that a
    /// payment can post against on its own posting date.
    /// </summary>
    local procedure OpenPostedInvoiceNo(): Code[20]
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
        SalesInvHeader: Record "Sales Invoice Header";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        UserSetupMgt: Codeunit "User Setup Management";
    begin
        AlvysDeduction.SetCurrentKey("Posted Document No.");
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::Invoice);
        CustLedgerEntry.SetRange(Open, true);
        CustLedgerEntry.SetRange("Currency Code", '');
        CustLedgerEntry.SetAutoCalcFields("Remaining Amount");
        if CustLedgerEntry.FindSet() then
            repeat
                if CustLedgerEntry."Remaining Amount" > 0 then
                    if SalesInvHeader.Get(CustLedgerEntry."Document No.") then
                        if UserSetupMgt.IsPostingDateValid(SalesInvHeader."Posting Date") then begin
                            AlvysDeduction.SetRange("Posted Document No.", SalesInvHeader."No.");
                            if AlvysDeduction.IsEmpty() then
                                if PaymentDimensionsWouldPost(SalesInvHeader) then
                                    exit(SalesInvHeader."No.");
                        end;
            until CustLedgerEntry.Next() = 0;
        Assert.Fail('The company needs an open posted sales invoice with no Alvys deduction, dated inside the allowed posting range, whose dimensions satisfy both the customer and the settlement balancing account.');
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

    var
        Assert: Codeunit "BAASIT Assert";
        PaymentReversalMgt: Codeunit "BAASI Payment Reversal Mgt.";
}
