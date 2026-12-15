codeunit 89960 "BAASIT Alvys Sales Tests"
{
    // [FEATURE] [Alvys Sales Integration]
    //
    // These are integration tests: they call the live Alvys API with the credentials seeded by
    // Initialize(). Business Central data is rolled back when the test run ends, but deductions
    // created here stay in the Alvys tenant, so they are all written against the "Test" category.

#if not PRODUCTION
    Subtype = Test;
    TestPermissions = Disabled;
#endif

#if not PRODUCTION
    [Test]
#endif
    procedure GetBearerTokenReturnsAccessToken()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        AccessToken: Text;
    begin
        // [SCENARIO] Requesting a bearer token returns a token and stores it on the setup record.
        Initialize();

        // [WHEN] A bearer token is requested
        AccessToken := AlvysSalesMgt.GetBearerToken();

        // [THEN] A token is returned and cached with an expiry in the future
        Assert.AreNotEqual('', AccessToken, 'GetBearerToken should return an access token.');
        AlvysSetup.Get();
        Assert.AreEqual(AccessToken, AlvysSetup.GetAccessToken(), 'The returned token should be stored on the setup record.');
        Assert.IsTrue(AlvysSetup."Access Token Expiry Date" > CurrentDateTime(), 'The stored token should not be expired.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure CheckToGetAccessTokenReusesCachedToken()
    var
        FirstToken, SecondToken : Text;
    begin
        // [SCENARIO] A cached, unexpired token is reused instead of requesting a new one.
        Initialize();

        // [GIVEN] A token has already been fetched
        FirstToken := AlvysSalesMgt.GetBearerToken();

        // [WHEN] A token is requested again through the caching entry point
        SecondToken := AlvysSalesMgt.CheckToGetAccessToken();

        // [THEN] The cached token is handed back unchanged
        Assert.AreEqual(FirstToken, SecondToken, 'The cached token should be reused while it is still valid.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure GetTruckIDReturnsTruckForTruckNumber()
    var
        TruckID: Text;
    begin
        // [SCENARIO] A truck number is resolved to the Alvys truck Id. Alvys pages are 0-indexed,
        // so a search that asks for page 1 returns nothing and this test fails.
        Initialize();

        // [WHEN] The truck number is looked up
        TruckID := AlvysSalesMgt.GetTruckID('1');

        // [THEN] The matching truck Id is returned
        Assert.AreEqual('TR2516627931370728085', TruckID, 'GetTruckID should resolve truck number 1 to its Alvys Id.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure GetTruckIDWithBlankTruckNumberFails()
    begin
        // [SCENARIO] A truck cannot be looked up without a truck number.
        Initialize();

        // [WHEN] The truck is looked up with a blank number
        Assert.IsFalse(TryGetTruckID(''), 'A blank truck number should be refused.');

        // [THEN] The call is rejected before it reaches Alvys
        Assert.ExpectedError('The truck number cannot be blank.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure CreateDeductionForTruckCreatesDeduction()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        DeductionID: Text;
    begin
        // [SCENARIO] Creating a truck deduction posts it to Alvys and logs it in Business Central.
        Initialize();

        // [WHEN] A deduction is created for a truck
        DeductionID := AlvysSalesMgt.CreateDeductionForTruck('TR2516627931370728085', '1', WorkDate(), -1.25, 'Test', 'BC test app - truck deduction');

        // [THEN] Alvys returns an Id and the deduction is logged against the truck
        Assert.AreNotEqual('', DeductionID, 'CreateDeductionForTruck should return the Alvys deduction Id.');
        AlvysDeduction.SetRange(Id, CopyStr(DeductionID, 1, MaxStrLen(AlvysDeduction.Id)));
        Assert.IsTrue(AlvysDeduction.FindLast(), 'The created deduction should be logged in the Alvys Deduction table.');
        Assert.AreEqual('TR2516627931370728085', AlvysDeduction."Truck Id", 'The logged deduction should carry the truck Id.');
        Assert.AreEqual('1', AlvysDeduction."Truck Number", 'The logged deduction should carry the truck number it was created for.');
        Assert.AreEqual('', AlvysDeduction."Driver Id", 'A truck deduction should not carry a driver Id.');
        Assert.AreEqual(-1.25, AlvysDeduction.Amount, 'The logged deduction should carry the requested amount.');
        Assert.AreEqual('Test', AlvysDeduction.Category, 'The logged deduction should carry the requested category.');

        CleanUpDeduction(DeductionID);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure CreateDeductionForDriverCreatesDeduction()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        DeductionID: Text;
    begin
        // [SCENARIO] Creating a driver deduction posts it to Alvys and logs it in Business Central.
        Initialize();

        // [WHEN] A deduction is created for a driver
        DeductionID := AlvysSalesMgt.CreateDeductionForDriver('DR2516627925609719241', WorkDate(), -2.5, 'Test', 'BC test app - driver deduction');

        // [THEN] Alvys returns an Id and the deduction is logged against the driver
        Assert.AreNotEqual('', DeductionID, 'CreateDeductionForDriver should return the Alvys deduction Id.');
        AlvysDeduction.SetRange(Id, CopyStr(DeductionID, 1, MaxStrLen(AlvysDeduction.Id)));
        Assert.IsTrue(AlvysDeduction.FindLast(), 'The created deduction should be logged in the Alvys Deduction table.');
        Assert.AreEqual('DR2516627925609719241', AlvysDeduction."Driver Id", 'The logged deduction should carry the driver Id.');
        Assert.AreEqual('', AlvysDeduction."Truck Id", 'A driver deduction should not carry a truck Id.');
        Assert.AreEqual('', AlvysDeduction."Truck Number", 'A driver deduction should not carry a truck number.');
        Assert.AreEqual(-2.5, AlvysDeduction.Amount, 'The logged deduction should carry the requested amount.');

        CleanUpDeduction(DeductionID);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure CreateDeductionForTruckFromPostedInvoiceLinksBothDocuments()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SalesHeader: Record "Sales Header";
        SalesInvHeader: Record "Sales Invoice Header";
        DeductionID: Text;
    begin
        // [SCENARIO] The deduction created for a posted invoice resolves its truck from the invoice
        // dimension and is logged against both the order it posted from and the posted invoice.
        Initialize();

        // [GIVEN] An order and the invoice it posted to, carrying the tractor code of truck number 1
        SalesHeader."Document Type" := SalesHeader."Document Type"::Order;
        SalesHeader."No." := 'ALVYS-TEST-ORD';
        SalesInvHeader."No." := 'ALVYS-TEST-INV';
        SalesInvHeader."Dimension Set ID" := TractorCodeDimensionSetID('1');

        // [WHEN] A deduction is created for the posted invoice
        DeductionID := AlvysSalesMgt.CreateDeductionForTruck(SalesHeader, SalesInvHeader, WorkDate(), -4.5, 'Test', 'BC test app - posted invoice deduction', false);

        // [THEN] The deduction is created against the truck the dimension resolves to
        Assert.AreNotEqual('', DeductionID, 'CreateDeductionForTruck should return the Alvys deduction Id.');
        AlvysDeduction.SetRange(Id, CopyStr(DeductionID, 1, MaxStrLen(AlvysDeduction.Id)));
        Assert.IsTrue(AlvysDeduction.FindLast(), 'The created deduction should be logged in the Alvys Deduction table.');
        Assert.AreEqual('TR2516627931370728085', AlvysDeduction."Truck Id", 'The truck should be resolved from the tractor code dimension on the posted invoice.');
        Assert.AreEqual(-4.5, AlvysDeduction.Amount, 'The logged deduction should carry the requested amount.');

        // [THEN] The truck number the Id was resolved from is the tractor code on the posted invoice
        Assert.AreEqual('1', AlvysDeduction."Truck Number", 'The deduction should carry the tractor code dimension value from the posted invoice as its truck number.');

        // [THEN] Both the originating document and the posted invoice are recorded on it
        Assert.AreEqual(Enum::"BAASI Alvys Entry Doc. Type"::"Sales Order", AlvysDeduction."Document Type", 'The deduction should carry the document type it was posted from.');
        Assert.AreEqual('ALVYS-TEST-ORD', AlvysDeduction."Document No.", 'The deduction should carry the number of the document it was posted from.');
        Assert.AreEqual('ALVYS-TEST-INV', AlvysDeduction."Posted Document No.", 'The deduction should carry the posted invoice number.');

        CleanUpDeduction(DeductionID);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure CreateDeductionForTruckFromPostedInvoiceWithoutTractorCodeFails()
    var
        SalesHeader: Record "Sales Header";
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        // [SCENARIO] A posted invoice without the tractor code dimension has no truck to deduct from.
        Initialize();

        // [GIVEN] An order and an invoice that carry no dimensions at all
        SalesHeader."Document Type" := SalesHeader."Document Type"::Order;
        SalesHeader."No." := 'ALVYS-TEST-ORD';
        SalesInvHeader."No." := 'ALVYS-TEST-INV';
        SalesInvHeader."Dimension Set ID" := 0;

        // [WHEN] A deduction is created for the posted invoice
        Assert.IsFalse(TryCreateDeductionForInvoice(SalesHeader, SalesInvHeader, -4.5, 'BC test app - no tractor code'), 'An invoice without a tractor code should be refused.');

        // [THEN] The call is rejected before it reaches Alvys: without dimensions there is no
        // tractor code, so the truck number resolves to blank
        Assert.ExpectedError('The truck number cannot be blank.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure PostingInvoiceNotFromFleetrockCreatesNoDeduction()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SalesInvHeader: Record "Sales Invoice Header";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] Only invoices from a Fleetrock repair order become Alvys deductions: an invoice
        // entered by hand on a truck posts without the truck lookup or a deduction.
        Initialize();
        AlvysSetup.Get();
        AlvysSetup.TestField(Enabled);

        // [GIVEN] A hand-entered invoice on a truck Alvys does not know, with no repair order
        InvoiceNo := CreateTruckInvoice('NOTINALVYS', '');

        // [WHEN] It is posted
        PostInvoice(InvoiceNo, SalesInvHeader);

        // [THEN] Nothing was sent to Alvys for it
        AlvysDeduction.SetRange("Posted Document No.", SalesInvHeader."No.");
        Assert.IsTrue(AlvysDeduction.IsEmpty(), 'An invoice not from Fleetrock should not create an Alvys deduction.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure PostingInvoiceFromFleetrockCreatesDeduction()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SalesInvHeader: Record "Sales Invoice Header";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] The same invoice carrying a Fleetrock repair order number still becomes a deduction.
        Initialize();
        AlvysSetup.Get();
        AlvysSetup.TestField(Enabled);

        // [GIVEN] An invoice on truck TEST420 carrying a repair order number
        InvoiceNo := CreateTruckInvoice('TEST420', 'ALVYS-TEST-RO');

        // [WHEN] It is posted
        PostInvoice(InvoiceNo, SalesInvHeader);

        // [THEN] A deduction was created for the truck and linked to the posted invoice
        AlvysDeduction.SetRange("Posted Document No.", SalesInvHeader."No.");
        Assert.IsTrue(AlvysDeduction.FindFirst(), 'An invoice from Fleetrock should create an Alvys deduction.');
        Assert.AreEqual('TEST420', AlvysDeduction."Truck Number", 'The deduction should be for the truck on the invoice.');
        SalesInvHeader.CalcFields("Amount Including VAT");
        Assert.AreEqual(-SalesInvHeader."Amount Including VAT", AlvysDeduction.Amount, 'The deduction should be the invoice total, negated.');
        Assert.IsTrue(AlvysSalesMgt.DoesDeductionExist(AlvysDeduction.Id), 'The deduction should exist in Alvys.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure CreateDeductionWithBlankAssetIDFails()
    begin
        // [SCENARIO] A deduction cannot be created without a truck or driver Id.
        Initialize();

        // [WHEN] A deduction is created with a blank truck Id
        Assert.IsFalse(TryCreateDeductionForTruck('', '1', -1.25, 'BC test app - blank truck'), 'A blank truck Id should be refused.');

        // [THEN] The call is rejected before it reaches Alvys
        Assert.ExpectedError('The TruckId cannot be blank when creating a deduction.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure MapDocumentTypeMapsOrdersAndInvoices()
    var
        SalesHeader: Record "Sales Header";
    begin
        // [SCENARIO] The sales document types that have a counterpart in Alvys are mapped onto the
        // document type stored on the logged entry.
        Initialize();

        // [WHEN] An order and an invoice are mapped
        // [THEN] Each maps onto its matching entry document type
        Assert.AreEqual(
            Enum::"BAASI Alvys Entry Doc. Type"::"Sales Order",
            AlvysSalesMgt.MapDocumentType(SalesHeader."Document Type"::Order),
            'A sales order should map to the Sales Order entry document type.');
        Assert.AreEqual(
            Enum::"BAASI Alvys Entry Doc. Type"::"Sales Invoice",
            AlvysSalesMgt.MapDocumentType(SalesHeader."Document Type"::Invoice),
            'A sales invoice should map to the Sales Invoice entry document type.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure MapDocumentTypeRejectsUnsupportedDocumentTypes()
    var
        SalesHeader: Record "Sales Header";
    begin
        // [SCENARIO] Sales document types with no counterpart in Alvys are rejected rather than
        // silently logged against the wrong type. Quote doubles as the placeholder for calls that
        // have no sales document behind them, so it must not map to a real entry type either.
        Initialize();

        // [WHEN] A quote is mapped
        Assert.IsFalse(TryMapDocumentType(SalesHeader."Document Type"::Quote), 'A quote should not map.');

        // [THEN] The mapping is rejected
        Assert.ExpectedError('Sales documents of type Quote are not supported. Only orders and invoices can be sent to Alvys.');

        // [WHEN] A credit memo is mapped
        Assert.IsFalse(TryMapDocumentType(SalesHeader."Document Type"::"Credit Memo"), 'A credit memo should not map.');

        // [THEN] The mapping is rejected
        Assert.ExpectedError('Sales documents of type Credit Memo are not supported. Only orders and invoices can be sent to Alvys.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure GetDeductionReturnsCreatedDeduction()
    var
        AmountObj, ResponseObj : JsonObject;
        JsonTkn: JsonToken;
        DeductionID: Text;
    begin
        // [SCENARIO] A deduction created in Alvys can be read back by its Id.
        Initialize();

        // [GIVEN] A deduction created in Alvys
        DeductionID := AlvysSalesMgt.CreateDeductionForTruck('TR2516627931370728085', '1', WorkDate(), -3.75, 'Test', 'BC test app - read back');

        // [WHEN] The deduction is read back by Id
        ResponseObj := AlvysSalesMgt.GetDeduction(DeductionID);

        // [THEN] Alvys returns the same deduction
        Assert.AreEqual(DeductionID, JsonMgt.GetJsonValueAsText(ResponseObj, 'Id'), 'GetDeduction should return the requested deduction.');
        Assert.AreEqual('TR2516627931370728085', JsonMgt.GetJsonValueAsText(ResponseObj, 'TruckId'), 'The deduction should be linked to the truck it was created for.');
        Assert.AreEqual('BC test app - read back', JsonMgt.GetJsonValueAsText(ResponseObj, 'Description'), 'The deduction should carry the description it was created with.');
        Assert.IsTrue(ResponseObj.Get('Amount', JsonTkn), 'The deduction should carry an amount.');
        AmountObj := JsonTkn.AsObject();
        Assert.AreEqual(-3.75, JsonMgt.GetJsonValueAsDecimal(AmountObj, 'Amount'), 'The deduction should carry the amount it was created with.');

        CleanUpDeduction(DeductionID);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure GetDeductionWithBlankIDFails()
    begin
        // [SCENARIO] A deduction cannot be read back without an Id.
        Initialize();

        // [WHEN] A deduction is read back with a blank Id
        Assert.IsFalse(TryGetDeduction(''), 'A blank deduction Id should be refused.');

        // [THEN] The call is rejected before it reaches Alvys
        Assert.ExpectedError('The deduction Id cannot be blank.');
    end;

    // [Test]
    // procedure InboundAPIPageLogsEntryAsInbound()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
    // begin
        // // [SCENARIO] A driver pay call from Alvys is logged to the entry table as an inbound entry,
        // // with the method and URL of the endpoint it arrived on.
        // Initialize();
        // RequirePaymentJournalSetup();

        // // [WHEN] Alvys posts a driver pay payload to the API page
        // InsertInboundEntry(LoggedDeductionId(PostedSalesInvoiceNo()), AlvysEntry);

        // // [THEN] The entry is logged against the inbound direction, on the apply-deduction endpoint
        // Assert.AreEqual(AlvysEntry.Direction::Inbound, AlvysEntry.Direction, 'An entry created through the API page should be inbound.');
        // Assert.AreEqual('POST', AlvysEntry.Method, 'The inbound entry should be logged with the method of the endpoint.');
        // Assert.AreEqual('/api/tanager/alvys/v1.0/alvysApplyDeductions', AlvysEntry.URL, 'The inbound entry should be logged with the URL of the endpoint.');
        // Assert.AreEqual('', AlvysEntry."Error Message", 'A payload that matches a posted invoice should not log an error.');
    // end;

    // [Test]
    // procedure InboundAPIPageRebuildsPayloadFromParameters()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
        // JsonMgt: Codeunit "BAAPI Json Mgt.";
        // RequestBody: JsonObject;
        // DeductionId: Text;
    // begin
        // // [SCENARIO] The page takes the six driver pay fields rather than a payload, so the request
        // // body on the entry is rebuilt from them and has to carry every one back.
        // Initialize();
        // DeductionId := LoggedDeductionId(PostedSalesInvoiceNo());

        // // [WHEN] Alvys posts a driver pay payload to the API page
        // InsertInboundEntry(DeductionId, AlvysEntry);

        // // [THEN] Every parameter is logged, under the field name Alvys sends it as
        // Assert.IsTrue(RequestBody.ReadFrom(AlvysEntry.GetRequestBody()), 'The logged request body should be valid JSON.');
        // Assert.AreEqual(DeductionId, JsonMgt.GetJsonValueAsText(RequestBody, 'DeductionId'), 'The logged payload should carry the deduction Id.');
        // Assert.AreEqual('TR2516627931370728085', JsonMgt.GetJsonValueAsText(RequestBody, 'TruckId'), 'The logged payload should carry the truck Id.');
        // Assert.AreEqual('1', JsonMgt.GetJsonValueAsText(RequestBody, 'TruckNumber'), 'The logged payload should carry the truck number.');
        // Assert.AreEqual(-55.0, JsonMgt.GetJsonValueAsDecimal(RequestBody, 'Amount'), 'The logged payload should carry the amount.');
        // Assert.AreEqual(Format(WorkDate(), 0, 9), JsonMgt.GetJsonValueAsText(RequestBody, 'SettlementDate'), 'The logged payload should carry the settlement date.');
        // Assert.AreEqual('Settlement 12345', JsonMgt.GetJsonValueAsText(RequestBody, 'Description'), 'The logged payload should carry the description.');
    // end;

    // [Test]
    // procedure InboundAPIPageMatchesDeductionToPostedInvoice()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
        // PostedDocumentNo: Code[20];
    // begin
        // // [SCENARIO] Alvys sends the deduction Id and nothing that identifies the receivable, so the
        // // deduction is what the posted invoice on the entry is resolved from.
        // Initialize();

        // // [GIVEN] A deduction logged against a posted sales invoice
        // PostedDocumentNo := PostedSalesInvoiceNo();

        // // [WHEN] Alvys settles that deduction
        // InsertInboundEntry(LoggedDeductionId(PostedDocumentNo), AlvysEntry);

        // // [THEN] The entry points at the posted invoice the deduction was raised against
        // Assert.AreEqual(AlvysEntry."Document Type"::"Posted Sales Invoice", AlvysEntry."Document Type", 'An apply-deduction entry should be logged against a posted sales invoice.');
        // Assert.AreEqual(PostedDocumentNo, AlvysEntry."Document No.", 'The entry should carry the posted invoice the deduction was raised against.');
    // end;

    // [Test]
    // procedure InboundAPIPageLogsUnknownDeduction()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
    // begin
        // // [SCENARIO] A payload that cannot be matched is still logged, since the entry table is the
        // // record of what Alvys sent. The reason goes on the entry instead of the document number.
        // Initialize();

        // // [WHEN] Alvys settles a deduction Business Central has never seen
        // InsertInboundEntry('4ba92c0d-736d-4b44-85d0-12c9fc9bad71', AlvysEntry);

        // // [THEN] The call is logged, with no document and the reason it could not be matched
        // Assert.AreNotEqual(0, AlvysEntry."Entry No.", 'An unmatched payload should still be logged.');
        // Assert.AreEqual('', AlvysEntry."Document No.", 'An unmatched payload should not be pointed at a document.');
        // Assert.IsTrue(AlvysEntry."Error Message".Contains('4ba92c0d-736d-4b44-85d0-12c9fc9bad71'), 'The error should name the deduction that could not be found.');
    // end;

    // [Test]
    // procedure InboundAPIPageLogsUnpostedDeduction()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
        // DeductionId: Text;
    // begin
        // // [SCENARIO] A deduction still sitting on an unposted document has no posted invoice for the
        // // settlement to apply against, so the entry is refused for its missing posted document
        // // rather than guessing at one.
        // Initialize();

        // // [GIVEN] A deduction whose originating document has not been posted
        // DeductionId := LoggedDeductionId('');

        // // [WHEN] Alvys settles it
        // InsertInboundEntry(DeductionId, AlvysEntry);

        // // [THEN] The call is logged, with no document and the reason it could not be matched
        // Assert.AreEqual('', AlvysEntry."Document No.", 'A deduction with no posted invoice should not be pointed at a document.');
        // Assert.IsTrue(AlvysEntry."Error Message".Contains(PostedDocumentNoMissingTxt), 'The error should say the deduction has no posted document.');
    // end;

    // [Test]
    // procedure InboundAPIPageLogsBlankDeduction()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
    // begin
        // // [SCENARIO] A payload with no deduction Id has nothing to match on. It is logged with the
        // // reason, the same as any other payload that cannot be matched, so the API page refuses it.
        // Initialize();

        // // [WHEN] A payload arrives with no deduction Id
        // InsertInboundEntry('', AlvysEntry);

        // // [THEN] The call is logged, with no document and the reason it could not be matched
        // Assert.AreNotEqual(0, AlvysEntry."Entry No.", 'A payload with no deduction Id should still be logged.');
        // Assert.AreEqual('', AlvysEntry."Document No.", 'A payload with no deduction Id should not be pointed at a document.');
        // Assert.AreEqual('The payload has no deduction Id, so there is nothing to match it to a posted invoice.', AlvysEntry."Error Message", 'The error should say the deduction Id is blank.');
    // end;

    // [Test]
    // procedure InboundAPIPageRefusesPayloadNamingNoTruck()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
    // begin
        // // [SCENARIO] Alvys names the truck by either field, so a payload carrying neither identifies
        // // no truck at all and is refused.
        // Initialize();

        // // [WHEN] A payload arrives with a blank truck Id and a blank truck number
        // InsertInboundEntryWith(LoggedDeductionId(PostedSalesInvoiceNo()), '', '', -55.0, WorkDate(), AlvysEntry);

        // // [THEN] The call is logged with the reason it names no truck
        // Assert.AreEqual('The payload names no truck: the truck Id and the truck number are both blank.', AlvysEntry."Error Message", 'The error should say the payload names no truck.');
    // end;

    // [Test]
    // procedure InboundAPIPageAcceptsEitherTruckField()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
    // begin
        // // [SCENARIO] Either truck field on its own names the truck, so neither one alone is refused.
        // Initialize();
        // RequirePaymentJournalSetup();

        // // [WHEN] A payload arrives with the truck Id only, and another with the truck number only
        // InsertInboundEntryWith(LoggedDeductionId(PostedSalesInvoiceNo()), 'TR2516627931370728085', '', -55.0, WorkDate(), AlvysEntry);

        // // [THEN] Neither is refused
        // Assert.AreEqual('', AlvysEntry."Error Message", 'A payload naming the truck by Id should not be refused.');

        // InsertInboundEntryWith(LoggedDeductionId(PostedSalesInvoiceNo()), '', '1', -55.0, WorkDate(), AlvysEntry);
        // Assert.AreEqual('', AlvysEntry."Error Message", 'A payload naming the truck by number should not be refused.');
    // end;

    // [Test]
    // procedure InboundAPIPageRefusesAmountThatAppliesNothing()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
    // begin
        // // [SCENARIO] A settlement has to apply an amount. An amount left out of the payload arrives
        // // as zero, so a missing amount and one that would apply nothing are refused the same way.
        // Initialize();

        // // [WHEN] A payload arrives with no amount, and another with a positive one
        // InsertInboundEntryWith(LoggedDeductionId(PostedSalesInvoiceNo()), 'TR2516627931370728085', '1', 0, WorkDate(), AlvysEntry);

        // // [THEN] Both are logged with the reason the amount cannot be applied
        // Assert.IsTrue(AlvysEntry."Error Message".Contains('less than zero'), 'A payload with no amount should be refused.');

        // InsertInboundEntryWith(LoggedDeductionId(PostedSalesInvoiceNo()), 'TR2516627931370728085', '1', 55.0, WorkDate(), AlvysEntry);
        // Assert.IsTrue(AlvysEntry."Error Message".Contains('less than zero'), 'A payload with a positive amount should be refused.');
    // end;

    // [Test]
    // procedure InboundAPIPageRefusesPayloadWithNoSettlementDate()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
    // begin
        // // [SCENARIO] The settlement date is what the applied entry is dated by, so a payload without
        // // one is refused rather than dated on a guess.
        // Initialize();

        // // [WHEN] A payload arrives with no settlement date
        // InsertInboundEntryWith(LoggedDeductionId(PostedSalesInvoiceNo()), 'TR2516627931370728085', '1', -55.0, 0D, AlvysEntry);

        // // [THEN] The call is logged with the reason
        // Assert.AreEqual('The payload has no settlement date.', AlvysEntry."Error Message", 'The error should say the settlement date is missing.');
    // end;

    // [Test]
    // procedure InboundPayloadOmitsTruckFieldThatDidNotArrive()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
        // RequestBody: JsonObject;
        // JsonToken: JsonToken;
    // begin
        // // [SCENARIO] The logged body is the record of what Alvys sent, so a truck field that did not
        // // arrive is left out of it rather than written back as a blank Alvys never sent.
        // Initialize();

        // // [WHEN] A payload arrives naming the truck by number only
        // InsertInboundEntryWith(LoggedDeductionId(PostedSalesInvoiceNo()), '', '1', -55.0, WorkDate(), AlvysEntry);

        // // [THEN] The logged body carries the truck number and no truck Id key at all
        // Assert.IsTrue(RequestBody.ReadFrom(AlvysEntry.GetRequestBody()), 'The logged request body should be valid JSON.');
        // Assert.IsFalse(RequestBody.Get('TruckId', JsonToken), 'A truck Id that did not arrive should not be written to the logged body.');
        // Assert.IsTrue(RequestBody.Get('TruckNumber', JsonToken), 'The truck number that arrived should be written to the logged body.');
    // end;

    // [Test]
    // procedure InboundPayloadOmitsDescriptionThatDidNotArrive()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
        // RequestBody: JsonObject;
        // JsonToken: JsonToken;
    // begin
        // // [SCENARIO] The description is optional, so a payload without one logs a body without the
        // // key rather than a blank description.
        // Initialize();

        // // [WHEN] A payload arrives with no description
        // InsertInboundEntryWith(LoggedDeductionId(PostedSalesInvoiceNo()), 'TR2516627931370728085', '1', -55.0, WorkDate(), '', AlvysEntry);

        // // [THEN] The logged body has no description key
        // Assert.IsTrue(RequestBody.ReadFrom(AlvysEntry.GetRequestBody()), 'The logged request body should be valid JSON.');
        // Assert.IsFalse(RequestBody.Get('Description', JsonToken), 'A description that did not arrive should not be written to the logged body.');
    // end;

    // /// <summary>
    // /// The API page refuses every payload that logs a reason, so only a matched settlement is
    // /// answered 201. Which HTTP status comes back is a page-level concern and cannot be reached
    // /// from a test session; the OData contract test covers that. What is checked here is the
    // /// error text behind it, and that a matched settlement leaves none.
    // /// </summary>
    // [Test]
    // procedure MatchedDeductionLeavesNoErrorToRefuseOn()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
    // begin
        // // [SCENARIO] A payload that does match a posted invoice carries no error, so the API page
        // // has nothing to refuse it on and Alvys is answered 201.
        // Initialize();
        // RequirePaymentJournalSetup();

        // // [WHEN] Alvys settles a deduction that is linked to a posted invoice
        // InsertInboundEntry(LoggedDeductionId(PostedSalesInvoiceNo()), AlvysEntry);

        // // [THEN] The entry carries a document and no error
        // Assert.AreNotEqual('', AlvysEntry."Document No.", 'A matched deduction should be pointed at its posted invoice.');
        // Assert.AreEqual('', AlvysEntry."Error Message", 'A matched deduction should leave nothing for the page to refuse on.');
    // end;

    // [Test]
    // procedure UnpostedReasonNamesTheDeduction()
    // var
        // AlvysDeduction: Record "BAASI Alvys Deduction";
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
        // DeductionId: Text;
    // begin
        // // [SCENARIO] The settlement can be applied once the deduction's document is posted, so the
        // // reason names the deduction that is waiting on a posted document.
        // Initialize();

        // // [GIVEN] A deduction sitting on an unposted document
        // DeductionId := LoggedDeductionId('');
        // AlvysDeduction.SetRange(Id, CopyStr(DeductionId, 1, MaxStrLen(AlvysDeduction.Id)));
        // AlvysDeduction.FindLast();
        // AlvysDeduction."Document No." := 'S-INV1006';
        // AlvysDeduction.Modify(true);

        // // [WHEN] Alvys settles it
        // InsertInboundEntry(DeductionId, AlvysEntry);

        // // [THEN] The reason names the deduction and what it is missing
        // AlvysDeduction.FindLast();
        // Assert.IsTrue(AlvysEntry."Error Message".Contains(PostedDocumentNoMissingTxt), 'The reason should say the deduction has no posted document.');
        // Assert.IsTrue(AlvysEntry."Error Message".Contains(Format(AlvysDeduction."Entry No.")), 'The reason should name the deduction.');
    // end;

    // [Test]
    // procedure ReasonsFitTheErrorMessageField()
    // var
        // AlvysDeduction: Record "BAASI Alvys Deduction";
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
        // DeductionId: Text;
    // begin
        // // [SCENARIO] The reason is truncated into the entry field before it is raised, so the
        // // truncated text is what reaches Alvys. A reason that outgrows the field would be cut off
        // // mid-sentence on the wire, silently. Each one is checked against the ceiling here.
        // Initialize();

        // // [WHEN] A deduction is settled against a document that has not been posted
        // DeductionId := LoggedDeductionId('');
        // AlvysDeduction.SetRange(Id, CopyStr(DeductionId, 1, MaxStrLen(AlvysDeduction.Id)));
        // AlvysDeduction.FindLast();
        // AlvysDeduction."Document No." := 'S-INV1006';
        // AlvysDeduction.Modify(true);
        // InsertInboundEntry(DeductionId, AlvysEntry);

        // // [THEN] The reason fits, and so does every other one
        // Assert.IsTrue(StrLen(AlvysEntry."Error Message") < MaxStrLen(AlvysEntry."Error Message"), 'The unposted reason should fit the error message field without truncation.');

        // InsertInboundEntry('4ba92c0d-736d-4b44-85d0-12c9fc9bad71', AlvysEntry);
        // Assert.IsTrue(StrLen(AlvysEntry."Error Message") < MaxStrLen(AlvysEntry."Error Message"), 'The unknown deduction reason should fit the error message field without truncation.');

        // InsertInboundEntry('', AlvysEntry);
        // Assert.IsTrue(StrLen(AlvysEntry."Error Message") < MaxStrLen(AlvysEntry."Error Message"), 'The blank deduction reason should fit the error message field without truncation.');

        // // A posted invoice that no longer exists is not a reason: it stops the call outright, so
        // // there is no entry to fit.
        // asserterror InsertInboundEntry(LoggedDeductionId('S-INV-GONE'), AlvysEntry);
        // AssertMissingInvoiceError('S-INV-GONE');
    // end;

    // [Test]
    // procedure InboundAPIPageAssignsNextEntryNo()
    // var
        // FirstEntry, SecondEntry : Record "BAASI Alvys Sales Entry";
        // DeductionId: Text;
    // begin
        // // [SCENARIO] The API page numbers inbound entries itself, since the caller cannot.
        // Initialize();
        // DeductionId := LoggedDeductionId(PostedSalesInvoiceNo());

        // // [WHEN] Two driver pay payloads arrive
        // InsertInboundEntry(DeductionId, FirstEntry);
        // InsertInboundEntry(DeductionId, SecondEntry);

        // // [THEN] Each entry is given the next number in the log
        // Assert.AreNotEqual(0, FirstEntry."Entry No.", 'An inbound entry should be given an entry number.');
        // Assert.AreEqual(FirstEntry."Entry No." + 1, SecondEntry."Entry No.", 'The second inbound entry should take the next entry number.');
    // end;

#if not PRODUCTION
    [Test]
#endif
    procedure OutboundCallsAreLoggedAsOutbound()
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        // [SCENARIO] Calls Business Central sends to Alvys keep the outbound direction, so the log
        // separates the two legs.
        Initialize();

        // [WHEN] A truck is looked up in Alvys
        AlvysSalesMgt.GetTruckID('1');

        // [THEN] The call is logged as outbound
        AlvysEntry.FindLast();
        Assert.AreEqual(AlvysEntry.Direction::Outbound, AlvysEntry.Direction, 'A call sent to Alvys should be logged as outbound.');
    end;

    // [Test]
    // procedure InboundEntriesAreSeparableFromOutboundEntries()
    // var
        // AlvysEntry: Record "BAASI Alvys Sales Entry";
        // InboundEntry: Record "BAASI Alvys Sales Entry";
        // InboundEntryNo: Integer;
    // begin
        // // [SCENARIO] The direction filter the API page carries returns the inbound entries only,
        // // never the outbound log.
        // Initialize();

        // // [GIVEN] An outbound call and an inbound call have both been logged
        // AlvysSalesMgt.GetTruckID('1');
        // InsertInboundEntry(LoggedDeductionId(PostedSalesInvoiceNo()), InboundEntry);
        // InboundEntryNo := InboundEntry."Entry No.";

        // // [WHEN] The log is read through the filter the API page applies
        // AlvysEntry.SetRange(Direction, AlvysEntry.Direction::Inbound);

        // // [THEN] Only inbound entries come back, and the inbound entry is among them
        // Assert.IsTrue(AlvysEntry.FindSet(), 'The direction filter should return the inbound entry.');
        // repeat
            // Assert.AreEqual(AlvysEntry.Direction::Inbound, AlvysEntry.Direction, 'The API page filter should not expose outbound entries.');
        // until AlvysEntry.Next() = 0;

        // AlvysEntry.SetRange("Entry No.", InboundEntryNo);
        // Assert.IsFalse(AlvysEntry.IsEmpty(), 'The inbound entry should be readable through the page filter.');
    // end;

#if not PRODUCTION
    [Test]
#endif
    procedure SearchDeductionsFindsADeductionJustCreated()
    var
        ResponseObj: JsonObject;
        DeductionID: Text;
    begin
        // [SCENARIO] The search the poll runs returns a deduction that really exists in Alvys, so a
        // settlement can be matched back to the deduction Business Central raised.
        Initialize();

        // [GIVEN] A deduction created in Alvys today
        DeductionID := AlvysSalesMgt.CreateDeductionForTruck('TR2516627931370728085', '1', WorkDate(), -1.25, 'Test', 'BC test app - search');

        // [WHEN] The day it was created is searched
        ResponseObj := AlvysSalesMgt.SearchDeductions(WorkDate(), WorkDate(), false, 0, 100);

        // [THEN] The deduction is among the results, and no paid deduction is
        Assert.IsTrue(SearchReturnedDeduction(ResponseObj, DeductionID), 'The search should return the deduction that was just created.');
        AssertNoPaidDeductionsReturned(ResponseObj);

        CleanUpDeduction(DeductionID);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SearchDeductionsOnlyReturnsPaidWhenAskedTo()
    var
        ResponseObj: JsonObject;
        PaidTotal, UnpaidTotal : Integer;
    begin
        // [SCENARIO] IncludePaid is what makes a settled deduction visible, so the flag turning over
        // is something the poll can actually see.
        Initialize();

        // [WHEN] The same range is searched with paid deductions left out and then included
        ResponseObj := AlvysSalesMgt.SearchDeductions(20200101D, 20271231D, false, 0, 100);
        UnpaidTotal := JsonMgt.GetJsonValueAsInteger(ResponseObj, 'Total');
        AssertNoPaidDeductionsReturned(ResponseObj);

        ResponseObj := AlvysSalesMgt.SearchDeductions(20200101D, 20271231D, true, 0, 100);
        PaidTotal := JsonMgt.GetJsonValueAsInteger(ResponseObj, 'Total');

        // [THEN] Including them returns at least as many, and never fewer
        Assert.IsTrue(PaidTotal >= UnpaidTotal, 'Including paid deductions should not return fewer deductions than excluding them.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SearchDeductionsWithNoStartDateFails()
    begin
        // [SCENARIO] A search with no range to ask over is refused rather than sent.
        Initialize();

        Assert.IsFalse(TrySearchDeductions(0D, 0D), 'A search with no start date should be refused.');
        Assert.ExpectedError('A deduction search needs a date to start from.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure PolledSettlementPostsThePaymentAgainstTheInvoice()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        CustLedgEntry: Record "Cust. Ledger Entry";
        InvoiceNo: Code[20];
        RemainingBefore: Decimal;
    begin
        // [SCENARIO] A settled deduction is carried all the way through: the payment is written to
        // the journal, the batch is posted, and the open receivable is paid down by the settled
        // amount. This is the leg the matching tests stop short of.
        Initialize();
        RequireJournalSetup();

        // [GIVEN] An empty settlement batch. The matching tests leave their own lines in it, raised
        // against whichever invoice was last in the company rather than a postable one, and posting
        // a batch posts every line in it.
        ClearSettlementBatch();

        // [GIVEN] An open posted invoice, and a deduction created in Alvys against it and settled
        InvoiceNo := OpenPostedInvoiceNo();
        RemainingBefore := InvoiceRemainingAmount(InvoiceNo);
        SettledDeduction(InvoiceNo, AlvysDeduction);

        // [WHEN] The poll applies it and the batch is posted
        AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);
        AlvysEntry.FindLast();
        Assert.AreEqual('', AlvysEntry."Error Message", StrSubstNo('The settlement should apply cleanly: %1', AlvysEntry."Error Message"));
        PostSettlementBatch();

        // [THEN] A customer payment was posted for the settled amount
        CustLedgEntry.SetRange("Customer No.", BillToCustomerNo(InvoiceNo));
        CustLedgEntry.SetRange("Document Type", CustLedgEntry."Document Type"::Payment);
        Assert.IsTrue(CustLedgEntry.FindLast(), 'Posting the settlement should create a customer payment entry.');
        CustLedgEntry.CalcFields(Amount);
        Assert.AreEqual(AlvysDeduction.Amount, CustLedgEntry.Amount, 'The posted payment should carry the settled amount.');

        // [THEN] The receivable it was applied to is paid down by that amount
        Assert.AreEqual(RemainingBefore + AlvysDeduction.Amount, InvoiceRemainingAmount(InvoiceNo), 'The invoice should be paid down by the settled amount.');

        // [THEN] The deduction records that its settlement was posted, and when
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Settlement Posted", 'Posting the settlement journal line should mark the deduction posted.');
        Assert.AreNotEqual(0DT, AlvysDeduction."Posted DateTime", 'Posting the settlement journal line should record when it was posted.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SettlementPostedIsRolledBackWhenBatchPostingFails()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        GenJnlLine: Record "Gen. Journal Line";
        FailSettlBatchCommit: Codeunit "BAASIT Fail Settl Batch Commit";
    begin
        // [SCENARIO] The deduction is marked posted inside the posting transaction, before the batch
        // commits, so a batch that fails after the settlement line has posted leaves the deduction
        // unmarked rather than claiming a payment that was rolled back.
        Initialize();
        RequireJournalSetup();
        ClearSettlementBatch();

        // [GIVEN] A settled deduction on an open posted invoice, and a batch that will fail at its commit
        SettledDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        FailSettlBatchCommit.SetDeductionId(AlvysDeduction.Id);
        BindSubscription(FailSettlBatchCommit);

        // [WHEN] The settlement is applied and its batch posted, by the setup or by hand
        AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);
        AlvysSetup.Get();
        if not AlvysSetup."Auto-Post Deductions" then begin
            GenJnlLine.SetRange("Journal Template Name", AlvysSetup."Payment Journal Template");
            GenJnlLine.SetRange("Journal Batch Name", AlvysSetup."Payment Journal Batch");
            Assert.IsTrue(GenJnlLine.FindLast(), 'The settlement should have been written to the payment journal.');
            Commit();
            Assert.IsFalse(Codeunit.Run(Codeunit::"Gen. Jnl.-Post Batch", GenJnlLine), 'The bound subscriber should make the batch fail.');
        end;
        UnbindSubscription(FailSettlBatchCommit);

        // [THEN] The deduction had been marked posted by the time the batch reached its commit
        Assert.IsTrue(FailSettlBatchCommit.SettlementPostedBeforeCommit(), 'The deduction should be marked posted before the batch commits.');

        // [THEN] The failure rolled the mark back with the posting
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsFalse(AlvysDeduction."Settlement Posted", 'A batch that failed to commit should leave the deduction unmarked.');
        Assert.AreEqual(0DT, AlvysDeduction."Posted DateTime", 'A batch that failed to commit should leave no posted time.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SettledDeductionIsAppliedAndMarked()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        // [SCENARIO] A deduction Alvys has settled is applied to its posted invoice and marked, so
        // the poll does the same thing the inbound page does.
        Initialize();
        RequireJournalSetup();

        // [GIVEN] A deduction created in Alvys against an open posted invoice, and settled
        SettledDeduction(OpenPostedInvoiceNo(), AlvysDeduction);

        // [WHEN] The poll applies it
        AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);

        // [THEN] It is matched to the invoice, logged inbound, and marked applied
        AlvysEntry.FindLast();
        Assert.AreEqual('', AlvysEntry."Error Message", 'A settled deduction on a posted invoice should have nothing to refuse it on.');
        Assert.AreEqual(AlvysDeduction."Posted Document No.", AlvysEntry."Document No.", 'The entry should name the invoice the deduction was raised against.');
        Assert.AreEqual(AlvysEntry.Direction::Inbound, AlvysEntry.Direction, 'A settlement should be logged as inbound however it was found.');
        Assert.IsTrue(AlvysDeduction."Settlement Applied", 'An applied settlement should be marked applied.');
        Assert.AreNotEqual(0DT, AlvysDeduction."Settlement Applied At", 'An applied settlement should record when it was applied.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure PolledSettlementIsLoggedAsPolledNotAsAWebCall()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        // [SCENARIO] A settlement Business Central went and found does not claim to be an HTTP call
        // Alvys made, so the log tells the two apart.
        Initialize();
        RequireJournalSetup();

        // [GIVEN] A settled deduction on an open posted invoice
        SettledDeduction(OpenPostedInvoiceNo(), AlvysDeduction);

        // [WHEN] The poll applies it
        AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);

        // [THEN] The entry says where the settlement came from
        AlvysEntry.FindLast();
        Assert.AreEqual('GET', AlvysEntry.Method, 'A polled settlement should not be logged as a POST Alvys made.');
        Assert.IsTrue(AlvysEntry.URL.EndsWith('deductions/search'), 'A polled settlement should name the endpoint it was found on.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure AppliedSettlementIsNotAppliedTwice()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SecondDeduction: Record "BAASI Alvys Deduction";
    begin
        // [SCENARIO] A settlement already applied is out of the poll's reach, so a later run cannot
        // pay the same deduction down a second time.
        Initialize();
        RequireJournalSetup();

        // [GIVEN] A settled deduction that has been applied
        SettledDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);

        // [WHEN] The deductions the poll would pick up are read again
        SecondDeduction.SetRange("Is Paid", true);
        SecondDeduction.SetRange("Settlement Applied", false);
        SecondDeduction.SetRange("Entry No.", AlvysDeduction."Entry No.");

        // [THEN] The applied one is not among them
        Assert.IsTrue(SecondDeduction.IsEmpty(), 'An applied settlement should not be picked up by a later poll.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SettlementThatCannotBeAppliedStaysForTheNextRun()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        // [SCENARIO] A settlement whose invoice no longer exists raises an error, is logged once
        // however often the poll retries it, and is left unmarked, so fixing the cause is enough to
        // make the next run put it through.
        Initialize();
        RequireJournalSetup();

        // [GIVEN] A settled deduction whose posted invoice no longer exists
        SettledDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        AlvysDeduction."Posted Document No." := 'NOSUCHINVOICE';
        AlvysDeduction.Modify(true);

        // [WHEN] The poll tries to apply it on two runs, the way the job queue starts each attempt.
        // Applying commits the log entry before raising, which asserterror cannot hold.
        Commit();
        Assert.IsFalse(Codeunit.Run(Codeunit::"BAASI Apply Settled Deduction", AlvysDeduction), 'A settlement whose invoice no longer exists should raise an error.');
        AssertMissingInvoiceError('NOSUCHINVOICE');
        Commit();
        Assert.IsFalse(Codeunit.Run(Codeunit::"BAASI Apply Settled Deduction", AlvysDeduction), 'The retry should raise the same error.');

        // [THEN] The error is logged against the deduction exactly once
        AlvysEntry.SetRange("Deduction Id", AlvysDeduction.Id);
        Assert.AreEqual(1, AlvysEntry.Count(), 'The missing invoice should be logged once however often it is retried.');
        AlvysEntry.FindFirst();
        Assert.IsTrue(AlvysEntry."Error Message".Contains('NOSUCHINVOICE'), StrSubstNo('The logged error should name the missing invoice: %1', AlvysEntry."Error Message"));

        // [THEN] The deduction is still eligible for the next run
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsFalse(AlvysDeduction."Settlement Applied", 'A settlement that failed should be left for the next run to try again.');

        CleanUpDeduction(AlvysDeduction.Id);

        // The commits above put the deduction beyond the rollback the production build runs each
        // test under, and the poll would then raise on it in every later run. Any that an earlier,
        // interrupted run left behind go with it.
        AlvysDeduction.Reset();
        AlvysDeduction.SetRange("Posted Document No.", 'NOSUCHINVOICE');
        AlvysDeduction.DeleteAll(true);
        Commit();
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SettlementOnClosedInvoiceCountsAsSettled()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        GenJnlLine: Record "Gen. Journal Line";
    begin
        // [SCENARIO] An invoice that is already paid off has no receivable left to apply a
        // settlement to, so the settlement counts as done: logged once, nothing written to the
        // journal, and out of the poll's reach.
        Initialize();
        RequireJournalSetup();

        // [GIVEN] A settled deduction on a closed posted invoice
        SettledDeduction(ClosedPostedInvoiceNo(), AlvysDeduction);

        // [WHEN] The poll tries to apply it, and tries again on its next run
        AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);
        AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);

        // [THEN] It is logged once, no journal line is written and the deduction counts as settled
        AlvysEntry.SetRange("Deduction Id", AlvysDeduction.Id);
        Assert.AreEqual(1, AlvysEntry.Count(), 'The closed invoice should be logged once.');
        AlvysEntry.FindFirst();
        Assert.IsTrue(AlvysEntry."Error Message".Contains('was already closed'), StrSubstNo('The entry should say the invoice is closed: %1', AlvysEntry."Error Message"));
        GenJnlLine.SetRange("BAASI Alvys Deduction Id", AlvysDeduction.Id);
        Assert.IsTrue(GenJnlLine.IsEmpty(), 'No journal line should be written for a closed invoice.');
        Assert.IsTrue(AlvysDeduction."Settlement Applied", 'A deduction on a closed invoice should leave the poll''s work.');
        Assert.IsTrue(AlvysDeduction."Invoice Already Closed", 'The deduction should say its invoice was already closed.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SettlementLargerThanRemainingAmountIsRefused()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        GenJnlLine: Record "Gen. Journal Line";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] A settlement for more than the invoice still has outstanding would overpay it,
        // so it is logged with the reason and left unapplied.
        Initialize();
        RequireJournalSetup();

        // [GIVEN] A settled deduction for more than its open invoice has remaining
        InvoiceNo := OpenPostedInvoiceNo();
        SettledDeduction(InvoiceNo, AlvysDeduction);
        AlvysDeduction.Amount := -(InvoiceRemainingAmount(InvoiceNo) + 1);
        AlvysDeduction."Remaining Amount" := AlvysDeduction.Amount;
        AlvysDeduction.Modify(true);

        // [WHEN] The poll tries to apply it
        AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);

        // [THEN] The reason is logged, no journal line is written and the deduction stays unapplied
        AlvysEntry.FindLast();
        Assert.IsTrue(AlvysEntry."Error Message".Contains('remaining amount'), StrSubstNo('The entry should say the remaining amount is too small: %1', AlvysEntry."Error Message"));
        GenJnlLine.SetRange("BAASI Alvys Deduction Id", AlvysDeduction.Id);
        Assert.IsTrue(GenJnlLine.IsEmpty(), 'No journal line should be written for a settlement larger than the remaining amount.');
        Assert.IsFalse(AlvysDeduction."Settlement Applied", 'A refused settlement should not be marked applied.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure NewDeductionHasItsWholeAmountRemaining()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
    begin
        // [SCENARIO] Nothing has been applied for a deduction just created, so all of it is remaining.
        Initialize();

        // [WHEN] A deduction is created in Alvys
        UnpaidDeduction(OpenPostedInvoiceNo(), AlvysDeduction);

        // [THEN] Its whole amount is remaining, and it is neither a split nor a part of one
        Assert.AreEqual(AlvysDeduction.Amount, AlvysDeduction."Remaining Amount", 'A new deduction should have its whole amount remaining.');
        Assert.IsFalse(AlvysDeduction."Split in Alvys", 'A new deduction should not be marked split.');
        Assert.AreEqual(0, AlvysDeduction."Split From Entry No.", 'A new deduction should not point at a deduction it was split from.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure PollReadsASettlementFromTheDeductionItself()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        Items: JsonArray;
    begin
        // [SCENARIO] A deduction Alvys settled whole still comes back under its own Id, and is read
        // from it rather than from its group.
        Initialize();

        // [GIVEN] An unpaid deduction, and a search that returns it paid alongside another deduction
        // sharing its group
        UnpaidDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        AddSearchItem(Items, AlvysDeduction.Id, AlvysDeduction."Group Id", AlvysDeduction.Amount, true);
        AddSearchItem(Items, AlvysStyleId(), AlvysDeduction."Group Id", -0.75, true);

        // [WHEN] The poll reads the search
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [THEN] It is marked paid, and nothing was logged as a part of it
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Is Paid", 'A deduction returned paid should be marked paid.');
        Assert.IsFalse(AlvysDeduction."Split in Alvys", 'A deduction still returned under its own Id has not been split.');
        Assert.AreEqual(0, SplitPartCount(AlvysDeduction), 'A deduction still returned under its own Id should have no parts logged.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SplitDeductionIsLoggedAsADeductionPerPart()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        FirstPartId, SecondPartId : Text;
    begin
        // [SCENARIO] Splitting a deduction in Alvys deletes it and creates the parts under new Ids
        // in the same group. Each part is logged here as a deduction of its own, against the same
        // posted invoice, pointing back at the deduction it came from.
        Initialize();

        // [GIVEN] An unpaid deduction of -1.25 Alvys has split into -0.75 paid and -0.50 open
        UnpaidDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        FirstPartId := AlvysStyleId();
        SecondPartId := AlvysStyleId();
        AddSearchItem(Items, FirstPartId, AlvysDeduction."Group Id", -0.75, true);
        AddSearchItem(Items, SecondPartId, AlvysDeduction."Group Id", -0.5, false);

        // [WHEN] The poll reads the search
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [THEN] The deduction is marked split, and keeps its own Id and amount
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Split in Alvys", 'A deduction Alvys no longer returns under its own Id should be marked split.');
        Assert.AreEqual(-1.25, AlvysDeduction.Amount, 'A split deduction should keep the amount it was raised for.');
        Assert.IsFalse(AlvysDeduction."Is Paid", 'A split deduction with a part still open should not be marked paid.');
        Assert.AreEqual(-1.25, AlvysDeduction."Remaining Amount", 'Nothing has been applied, so the whole amount should still be remaining.');

        // [THEN] Both parts are logged against it, with their own Ids, amounts and paid flags
        Assert.AreEqual(2, SplitPartCount(AlvysDeduction), 'Both parts should be logged as deductions of their own.');
        FindSplitPart(AlvysDeduction, FirstPartId, SplitPart);
        Assert.AreEqual(-0.75, SplitPart.Amount, 'The first part should carry its own amount.');
        Assert.IsTrue(SplitPart."Is Paid", 'The first part should be marked paid.');
        Assert.AreEqual(AlvysDeduction."Posted Document No.", SplitPart."Posted Document No.", 'A part should be applied to the same invoice as the deduction it was split from.');
        Assert.AreEqual(AlvysDeduction."Group Id", SplitPart."Group Id", 'A part should keep the group the split deduction was in.');
        FindSplitPart(AlvysDeduction, SecondPartId, SplitPart);
        Assert.AreEqual(-0.5, SplitPart.Amount, 'The second part should carry its own amount.');
        Assert.IsFalse(SplitPart."Is Paid", 'The second part should still be open.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SplitPartsAreLoggedOnceHoweverOftenThePollRuns()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        FirstPartId, SecondPartId : Text;
    begin
        // [SCENARIO] The poll runs on a schedule and keeps returning the same parts, so a part
        // already logged is not logged again.
        Initialize();

        // [GIVEN] A split deduction whose parts have been logged
        UnpaidDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        FirstPartId := AlvysStyleId();
        SecondPartId := AlvysStyleId();
        AddSearchItem(Items, FirstPartId, AlvysDeduction."Group Id", -0.75, false);
        AddSearchItem(Items, SecondPartId, AlvysDeduction."Group Id", -0.5, false);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [WHEN] The poll runs again on the same search, with one part now paid
        Clear(Items);
        AddSearchItem(Items, FirstPartId, AlvysDeduction."Group Id", -0.75, true);
        AddSearchItem(Items, SecondPartId, AlvysDeduction."Group Id", -0.5, false);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [THEN] The parts are still two, and the settled one has been refreshed
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.AreEqual(2, SplitPartCount(AlvysDeduction), 'A part already logged should not be logged a second time.');
        Assert.IsTrue(SplitPartIsPaid(AlvysDeduction, FirstPartId), 'The part Alvys has settled should be marked paid.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure APartSplitAgainIsLoggedUnderThatPart()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        FirstPartId, SecondPartId : Text;
        PartEntryNo: Integer;
    begin
        // [SCENARIO] A part can be split again. The parts of that split belong to the part they came
        // from, not to the deduction above it, so the chain says where each amount came from.
        Initialize();

        // [GIVEN] A deduction split into -0.75 and -0.50, with both parts logged
        UnpaidDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        FirstPartId := AlvysStyleId();
        SecondPartId := AlvysStyleId();
        AddSearchItem(Items, FirstPartId, AlvysDeduction."Group Id", -0.75, false);
        AddSearchItem(Items, SecondPartId, AlvysDeduction."Group Id", -0.5, false);
        AlvysSettlementPoll.RefreshFromSearch(Items);
        FindSplitPart(AlvysDeduction, FirstPartId, SplitPart);
        PartEntryNo := SplitPart."Entry No.";

        // [WHEN] Alvys splits the -0.75 part into -0.50 and -0.25, and the poll runs again
        Clear(Items);
        AddSearchItem(Items, AlvysStyleId(), AlvysDeduction."Group Id", -0.5, false);
        AddSearchItem(Items, AlvysStyleId(), AlvysDeduction."Group Id", -0.25, false);
        AddSearchItem(Items, SecondPartId, AlvysDeduction."Group Id", -0.5, false);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [THEN] The two new parts hang off the part that was split, not off the deduction
        SplitPart.Get(PartEntryNo);
        Assert.IsTrue(SplitPart."Split in Alvys", 'A part Alvys no longer returns should be marked split.');
        Assert.AreEqual(2, SplitPartCount(SplitPart), 'The parts of the second split should be logged under the part that was split.');
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.AreEqual(2, SplitPartCount(AlvysDeduction), 'The deduction should keep the two parts of the first split.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure EachSettledPartIsPostedAsItsOwnPayment()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        Items: JsonArray;
        InvoiceNo: Code[20];
        FirstPartId, SecondPartId : Text;
        RemainingBefore: Decimal;
    begin
        // [SCENARIO] Each part is settled in its own right: its own journal line for its own amount,
        // marked applied and posted on the part, with the deduction it was split from following on
        // behind it.
        Initialize();
        RequireJournalSetup();
        ClearSettlementBatch();

        // [GIVEN] A deduction of -1.25 against an open invoice, split into -0.75 paid and -0.50 open
        InvoiceNo := OpenPostedInvoiceNo();
        RemainingBefore := InvoiceRemainingAmount(InvoiceNo);
        UnpaidDeduction(InvoiceNo, AlvysDeduction);
        FirstPartId := AlvysStyleId();
        SecondPartId := AlvysStyleId();
        AddSearchItem(Items, FirstPartId, AlvysDeduction."Group Id", -0.75, true);
        AddSearchItem(Items, SecondPartId, AlvysDeduction."Group Id", -0.5, false);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [WHEN] The settled part is applied and posted
        FindSplitPart(AlvysDeduction, FirstPartId, SplitPart);
        AlvysSettlementPoll.ApplySettledDeduction(SplitPart);
        AlvysEntry.FindLast();
        Assert.AreEqual('', AlvysEntry."Error Message", StrSubstNo('The first part should apply cleanly: %1', AlvysEntry."Error Message"));
        Assert.AreEqual(SplitPart.Id, AlvysEntry."Deduction Id", 'The settlement should be logged against the part Alvys settled.');
        PostSettlementBatch();

        // [THEN] A payment for the part's amount was posted against the invoice
        Assert.AreEqual(-0.75, LastPaymentAmount(InvoiceNo), 'The payment should be for the part, not for the whole deduction.');
        Assert.AreEqual(RemainingBefore - 0.75, InvoiceRemainingAmount(InvoiceNo), 'The invoice should be paid down by the part.');

        // [THEN] The part is applied and posted, while the deduction it came from still has the
        // other part outstanding
        FindSplitPart(AlvysDeduction, FirstPartId, SplitPart);
        Assert.IsTrue(SplitPart."Settlement Applied", 'The settled part should be marked applied.');
        Assert.IsTrue(SplitPart."Settlement Posted", 'The posted part should be marked posted.');
        Assert.AreEqual(0, SplitPart."Remaining Amount", 'An applied part should have nothing remaining.');
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsFalse(AlvysDeduction."Settlement Applied", 'A split deduction with a part still open should not be marked applied.');
        Assert.IsFalse(AlvysDeduction."Settlement Posted", 'A split deduction with a part still open should not be marked posted.');
        Assert.AreEqual(-0.5, AlvysDeduction."Remaining Amount", 'The open part should be what is left remaining.');

        // [WHEN] The second part is settled, applied and posted
        Clear(Items);
        AddSearchItem(Items, FirstPartId, AlvysDeduction."Group Id", -0.75, true);
        AddSearchItem(Items, SecondPartId, AlvysDeduction."Group Id", -0.5, true);
        AlvysSettlementPoll.RefreshFromSearch(Items);
        FindSplitPart(AlvysDeduction, SecondPartId, SplitPart);
        AlvysSettlementPoll.ApplySettledDeduction(SplitPart);
        AlvysEntry.FindLast();
        Assert.AreEqual('', AlvysEntry."Error Message", StrSubstNo('The second part should apply cleanly: %1', AlvysEntry."Error Message"));
        PostSettlementBatch();

        // [THEN] The second payment is for the second part, and the deduction is done
        Assert.AreEqual(-0.5, LastPaymentAmount(InvoiceNo), 'The second payment should be for the second part only.');
        Assert.AreEqual(RemainingBefore - 1.25, InvoiceRemainingAmount(InvoiceNo), 'The invoice should be paid down by the whole deduction.');
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Is Paid", 'A split deduction with every part paid should be marked paid.');
        Assert.IsTrue(AlvysDeduction."Settlement Applied", 'A split deduction with every part applied should be marked applied.');
        Assert.IsTrue(AlvysDeduction."Settlement Posted", 'A split deduction with every part posted should be marked posted.');
        Assert.AreEqual(0, AlvysDeduction."Remaining Amount", 'Nothing should remain once every part is applied.');
        Assert.AreNotEqual(0DT, AlvysDeduction."Settlement Applied At", 'A split deduction that has been applied should record when.');
        Assert.AreNotEqual(0DT, AlvysDeduction."Posted DateTime", 'A split deduction that has been posted should record when.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SplitDeductionIsNotAppliedAlongsideItsParts()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        GenJnlLine: Record "Gen. Journal Line";
        Items: JsonArray;
        FirstPartId, SecondPartId : Text;
    begin
        // [SCENARIO] A split deduction ends up paid once its parts are, but Alvys settled the parts,
        // not it, so the poll must not pay the invoice down for it a second time.
        Initialize();
        RequireJournalSetup();
        ClearSettlementBatch();

        // [GIVEN] A split deduction whose parts are both paid and applied
        UnpaidDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        FirstPartId := AlvysStyleId();
        SecondPartId := AlvysStyleId();
        AddSearchItem(Items, FirstPartId, AlvysDeduction."Group Id", -0.75, true);
        AddSearchItem(Items, SecondPartId, AlvysDeduction."Group Id", -0.5, true);
        AlvysSettlementPoll.RefreshFromSearch(Items);
        FindSplitPart(AlvysDeduction, FirstPartId, SplitPart);
        AlvysSettlementPoll.ApplySettledDeduction(SplitPart);
        FindSplitPart(AlvysDeduction, SecondPartId, SplitPart);
        AlvysSettlementPoll.ApplySettledDeduction(SplitPart);

        // [THEN] The deduction is paid and applied, but nothing was written to the journal for it
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Is Paid", 'A split deduction with every part paid should be marked paid.');
        Assert.IsTrue(AlvysDeduction."Settlement Applied", 'A split deduction whose parts are applied should be marked applied.');
        Assert.IsTrue(AlvysDeduction."Split in Alvys", 'The deduction should still be marked split.');
        GenJnlLine.SetRange("BAASI Alvys Deduction Id", AlvysDeduction.Id);
        Assert.IsTrue(GenJnlLine.IsEmpty(), 'A split deduction should have no journal line of its own.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SplitOfASplitPartIsSettledAndRollsUpBothLevels()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        Leaf: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        InvoiceNo: Code[20];
        PartId, SiblingId, FirstSubPartId, SecondSubPartId : Text;
        PartEntryNo: Integer;
        RemainingBefore: Decimal;
    begin
        // [SCENARIO] A part Alvys has already split can be split again. What the second split settles
        // is carried up through the part it came from to the deduction Business Central raised, and
        // the invoice is paid down once for each amount Alvys actually settled.
        Initialize();
        RequireJournalSetup();
        ClearSettlementBatch();

        // [GIVEN] A deduction of -1.25 split into a part of -0.75 and one of -0.50
        InvoiceNo := OpenPostedInvoiceNo();
        RemainingBefore := InvoiceRemainingAmount(InvoiceNo);
        UnpaidDeduction(InvoiceNo, AlvysDeduction);
        PartId := AlvysStyleId();
        SiblingId := AlvysStyleId();
        AddSearchItem(Items, PartId, AlvysDeduction."Group Id", -0.75, false);
        AddSearchItem(Items, SiblingId, AlvysDeduction."Group Id", -0.5, false);
        AlvysSettlementPoll.RefreshFromSearch(Items);
        FindSplitPart(AlvysDeduction, PartId, SplitPart);
        PartEntryNo := SplitPart."Entry No.";

        // [WHEN] Alvys splits the -0.75 part into -0.50 and -0.25
        FirstSubPartId := AlvysStyleId();
        SecondSubPartId := AlvysStyleId();
        Clear(Items);
        AddSearchItem(Items, FirstSubPartId, AlvysDeduction."Group Id", -0.5, false);
        AddSearchItem(Items, SecondSubPartId, AlvysDeduction."Group Id", -0.25, false);
        AddSearchItem(Items, SiblingId, AlvysDeduction."Group Id", -0.5, false);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [THEN] The second split hangs off the part, which keeps its place under the deduction
        SplitPart.Get(PartEntryNo);
        Assert.IsTrue(SplitPart."Split in Alvys", 'A part Alvys no longer returns should be marked split.');
        Assert.AreEqual(2, SplitPartCount(SplitPart), 'The parts of the second split should be logged under the part that was split.');
        Assert.AreEqual(AlvysDeduction."Entry No.", SplitPart."Split From Entry No.", 'The split part should still point at the deduction it came from.');
        FindSplitPart(SplitPart, FirstSubPartId, Leaf);
        Assert.AreEqual(SplitPart."Entry No.", Leaf."Split From Entry No.", 'A part of the second split should point at the part it came from.');
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.AreEqual(2, SplitPartCount(AlvysDeduction), 'The deduction should keep the two parts of the first split.');
        Assert.AreEqual(-1.25, AlvysDeduction."Remaining Amount", 'Splitting settles nothing, so the whole amount should still be remaining.');

        // [WHEN] Alvys settles all three open parts and each is applied
        Clear(Items);
        AddSearchItem(Items, FirstSubPartId, AlvysDeduction."Group Id", -0.5, true);
        AddSearchItem(Items, SecondSubPartId, AlvysDeduction."Group Id", -0.25, true);
        AddSearchItem(Items, SiblingId, AlvysDeduction."Group Id", -0.5, true);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        SplitPart.Get(PartEntryNo);
        Assert.IsTrue(SplitPart."Is Paid", 'A split part with every part of its own paid should be marked paid.');
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Is Paid", 'A deduction with every part paid, at whatever depth, should be marked paid.');

        FindSplitPart(SplitPart, FirstSubPartId, Leaf);
        AlvysSettlementPoll.ApplySettledDeduction(Leaf);
        SplitPart.Get(PartEntryNo);
        FindSplitPart(SplitPart, SecondSubPartId, Leaf);
        AlvysSettlementPoll.ApplySettledDeduction(Leaf);

        // [THEN] The part is applied once its own parts are, while the deduction waits for its other part
        SplitPart.Get(PartEntryNo);
        Assert.IsTrue(SplitPart."Settlement Applied", 'A split part whose parts are applied should be marked applied.');
        Assert.AreEqual(0, SplitPart."Remaining Amount", 'A split part whose parts are applied should have nothing remaining.');
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsFalse(AlvysDeduction."Settlement Applied", 'The deduction should wait for the part that is still open.');
        Assert.AreEqual(-0.5, AlvysDeduction."Remaining Amount", 'The open part should be what is left remaining.');

        // [WHEN] The last part is applied and the batch is posted
        FindSplitPart(AlvysDeduction, SiblingId, Leaf);
        AlvysSettlementPoll.ApplySettledDeduction(Leaf);
        PostSettlementBatch();

        // [THEN] The deduction is done, and the invoice was paid down by each settled amount once
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Settlement Applied", 'A deduction with every part applied should be marked applied.');
        Assert.IsTrue(AlvysDeduction."Settlement Posted", 'A deduction with every part posted should be marked posted.');
        Assert.AreEqual(0, AlvysDeduction."Remaining Amount", 'Nothing should remain once every part is applied.');
        SplitPart.Get(PartEntryNo);
        Assert.IsTrue(SplitPart."Settlement Posted", 'A split part whose parts are posted should be marked posted.');
        Assert.AreEqual(RemainingBefore - 1.25, InvoiceRemainingAmount(InvoiceNo), 'The invoice should be paid down by the deduction once over.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ASplitLogsOnlyThePartsInItsOwnGroup()
    var
        SplitDeduction, OtherDeduction : Record "BAASI Alvys Deduction";
        Items: JsonArray;
        InvoiceNos: List of [Code[20]];
        FirstPartId, SecondPartId : Text;
    begin
        // [SCENARIO] A split is read out of the group the deduction was in. Another deduction the
        // same search returns is in a group of its own and has nothing to do with the split, so
        // nothing of it is logged as a part.
        Initialize();

        // [GIVEN] Two deductions on two invoices, one of them split into two parts in its own group
        InvoiceNos := OpenPostedInvoiceNos(2);
        UnpaidDeduction(InvoiceNos.Get(1), SplitDeduction);
        UnpaidDeduction(InvoiceNos.Get(2), OtherDeduction);
        FirstPartId := AlvysStyleId();
        SecondPartId := AlvysStyleId();
        AddSearchItem(Items, FirstPartId, SplitDeduction."Group Id", -0.75, true);
        AddSearchItem(Items, SecondPartId, SplitDeduction."Group Id", -0.5, false);
        // The other deduction is still there under its own Id, unpaid, in its own group
        AddSearchItem(Items, OtherDeduction.Id, OtherDeduction."Group Id", OtherDeduction.Amount, false);

        // [WHEN] The poll reads the search
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [THEN] The split deduction has exactly its own two parts
        SplitDeduction.Get(SplitDeduction."Entry No.");
        Assert.IsTrue(SplitDeduction."Split in Alvys", 'The deduction Alvys no longer returns should be marked split.');
        Assert.AreEqual(2, SplitPartCount(SplitDeduction), 'Only the two parts in the deduction group should be logged against it.');
        Assert.AreEqual(1, DeductionRowCount(FirstPartId), 'The first part should be logged once.');
        Assert.AreEqual(1, DeductionRowCount(SecondPartId), 'The second part should be logged once.');

        // [THEN] The deduction on the other invoice is untouched
        OtherDeduction.Get(OtherDeduction."Entry No.");
        Assert.IsFalse(OtherDeduction."Split in Alvys", 'A deduction still returned under its own Id should not be marked split.');
        Assert.AreEqual(0, OtherDeduction."Split From Entry No.", 'A deduction of its own should not be logged as a part of another.');
        Assert.AreEqual(0, SplitPartCount(OtherDeduction), 'A deduction that was not split should have no parts.');
        Assert.AreEqual(1, DeductionRowCount(OtherDeduction.Id), 'A deduction that was not split should still be logged once.');

        CleanUpDeduction(SplitDeduction.Id);
        CleanUpDeduction(OtherDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure APartSplitAgainDoesNotLogItsSiblingASecondTime()
    var
        AlvysDeduction, SplitPart : Record "BAASI Alvys Deduction";
        Items: JsonArray;
        PartId, SiblingId, FirstSubPartId, SecondSubPartId : Text;
    begin
        // [SCENARIO] Splitting a part again leaves its sibling alone. The sibling is still in the
        // group and still returned by the search, and it is already logged, so the split being read
        // must not log it a second time -- a second row is applied a second time and pays the
        // invoice down twice.
        Initialize();

        // [GIVEN] A deduction split into two logged parts
        UnpaidDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        PartId := AlvysStyleId();
        SiblingId := AlvysStyleId();
        AddSearchItem(Items, PartId, AlvysDeduction."Group Id", -0.75, false);
        AddSearchItem(Items, SiblingId, AlvysDeduction."Group Id", -0.5, false);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [WHEN] Alvys splits one part again and the poll runs on a search that still carries the
        // sibling under its own Id
        FirstSubPartId := AlvysStyleId();
        SecondSubPartId := AlvysStyleId();
        Clear(Items);
        AddSearchItem(Items, FirstSubPartId, AlvysDeduction."Group Id", -0.5, false);
        AddSearchItem(Items, SecondSubPartId, AlvysDeduction."Group Id", -0.25, false);
        AddSearchItem(Items, SiblingId, AlvysDeduction."Group Id", -0.5, false);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [THEN] The sibling is logged once and still hangs off the deduction, not off the part
        Assert.AreEqual(1, DeductionRowCount(SiblingId), 'The sibling should not be logged a second time.');
        FindSplitPart(AlvysDeduction, SiblingId, SplitPart);
        Assert.AreEqual(AlvysDeduction."Entry No.", SplitPart."Split From Entry No.", 'The sibling should still point at the deduction it was split from.');

        // [THEN] The part that was split has only the two new parts, and the deduction still two
        FindDeduction(PartId, SplitPart);
        Assert.IsTrue(SplitPart."Split in Alvys", 'The part Alvys no longer returns should be marked split.');
        Assert.AreEqual(2, SplitPartCount(SplitPart), 'Only the two new parts should be logged under the part that was split.');
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.AreEqual(2, SplitPartCount(AlvysDeduction), 'The deduction should still have the two parts of the first split.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ADeductionSplitIntoManyPartsLogsEveryPartOnce()
    var
        AlvysDeduction, SplitPart : Record "BAASI Alvys Deduction";
        Items: JsonArray;
        PartIds: List of [Text];
        SubPartIds: List of [Text];
        PartId: Text;
        PartNo, SplitNo : Integer;
    begin
        // [SCENARIO] Alvys can split a deduction into more than two parts, and split more than one
        // of those again. Every part is logged once, under the record it came from.
        Initialize();

        // [GIVEN] A deduction of -1.25 split into five parts of -0.25
        UnpaidDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        for PartNo := 1 to 5 do begin
            PartId := AlvysStyleId();
            PartIds.Add(PartId);
            AddSearchItem(Items, PartId, AlvysDeduction."Group Id", -0.25, false);
        end;
        AlvysSettlementPoll.RefreshFromSearch(Items);

        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.AreEqual(5, SplitPartCount(AlvysDeduction), 'All five parts should be logged against the deduction.');

        // [WHEN] Two of those parts are split again, with the poll run after each split.
        //
        // A group is flat -- a part carries the group of the deduction it came from and nothing
        // saying which part it came from -- so the poll attributes the parts it has not seen before
        // to the record that went missing. One split per run is what that can resolve; two parts
        // disappearing in the same run cannot be told apart, and everything new would land under
        // whichever was reached first.
        for SplitNo := 1 to 2 do begin
            Clear(Items);
            for PartNo := 1 to 2 do begin
                PartId := AlvysStyleId();
                SubPartIds.Add(PartId);
                AddSearchItem(Items, PartId, AlvysDeduction."Group Id", -0.125, false);
            end;
            // Everything still standing under its own Id: the parts not split, and the sub-parts of
            // the split before this one
            for PartNo := SplitNo + 1 to 5 do
                AddSearchItem(Items, PartIds.Get(PartNo), AlvysDeduction."Group Id", -0.25, false);
            foreach PartId in SubPartIds do
                AddSearchItem(Items, PartId, AlvysDeduction."Group Id", -0.125, false);
            AlvysSettlementPoll.RefreshFromSearch(Items);
        end;

        // [THEN] Each of the two split parts carries the two parts of its own split
        for PartNo := 1 to 2 do begin
            FindDeduction(PartIds.Get(PartNo), SplitPart);
            Assert.IsTrue(SplitPart."Split in Alvys", StrSubstNo('Part %1 should be marked split.', PartNo));
            Assert.AreEqual(2, SplitPartCount(SplitPart), StrSubstNo('Part %1 should have the two parts of its own split.', PartNo));
        end;

        // [THEN] The deduction still has its five parts, and every Id is logged exactly once
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.AreEqual(5, SplitPartCount(AlvysDeduction), 'The deduction should keep the five parts of the first split.');
        foreach PartId in PartIds do
            Assert.AreEqual(1, DeductionRowCount(PartId), StrSubstNo('Part %1 should be logged once.', PartId));
        foreach PartId in SubPartIds do
            Assert.AreEqual(1, DeductionRowCount(PartId), StrSubstNo('Part %1 should be logged once.', PartId));

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SplitsOnSeveralDeductionsArePolledWithoutCrossingOver()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        InvoiceNos: List of [Code[20]];
        EntryNos: List of [Integer];
        PartIds: List of [Text];
        DeductionNo, PartNo : Integer;
        FirstPartId, SecondPartId : Text;
    begin
        // [SCENARIO] Three deductions on three invoices are each split in Alvys before the poll next
        // runs. One poll reads them all, and each split is logged only from its own group -- the
        // case a run that reads them one at a time never reaches.
        Initialize();

        // [GIVEN] Three deductions, each split into two parts in its own group
        InvoiceNos := OpenPostedInvoiceNos(3);
        for DeductionNo := 1 to 3 do begin
            UnpaidDeduction(InvoiceNos.Get(DeductionNo), AlvysDeduction);
            EntryNos.Add(AlvysDeduction."Entry No.");
            FirstPartId := AlvysStyleId();
            SecondPartId := AlvysStyleId();
            PartIds.Add(FirstPartId);
            PartIds.Add(SecondPartId);
            AddSearchItem(Items, FirstPartId, AlvysDeduction."Group Id", -0.75, false);
            AddSearchItem(Items, SecondPartId, AlvysDeduction."Group Id", -0.5, false);
        end;

        // [WHEN] One poll reads all three splits together
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [THEN] Each deduction has exactly its own two parts, each keeping its group
        for DeductionNo := 1 to 3 do begin
            AlvysDeduction.Get(EntryNos.Get(DeductionNo));
            Assert.IsTrue(AlvysDeduction."Split in Alvys", StrSubstNo('Deduction %1 should be marked split.', DeductionNo));
            Assert.AreEqual(2, SplitPartCount(AlvysDeduction), StrSubstNo('Deduction %1 should have two parts and nothing from another group.', DeductionNo));
            Assert.AreEqual(-1.25, AlvysDeduction."Remaining Amount", StrSubstNo('Deduction %1 should have its whole amount remaining.', DeductionNo));
            FindSplitPart(AlvysDeduction, PartIds.Get((DeductionNo - 1) * 2 + 1), SplitPart);
            Assert.AreEqual(AlvysDeduction."Group Id", SplitPart."Group Id", 'A part should keep the group of the deduction it came from.');
            Assert.AreEqual(AlvysDeduction."Posted Document No.", SplitPart."Posted Document No.", 'A part should carry the invoice of the deduction it came from.');
        end;

        // [THEN] Every part is logged exactly once across all three splits
        for PartNo := 1 to PartIds.Count() do
            Assert.AreEqual(1, DeductionRowCount(PartIds.Get(PartNo)), StrSubstNo('Part %1 should be logged once.', PartIds.Get(PartNo)));

        for DeductionNo := 1 to 3 do begin
            AlvysDeduction.Get(EntryNos.Get(DeductionNo));
            CleanUpDeduction(AlvysDeduction.Id);
        end;
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SplitsPolledOneAtATimeLeaveTheEarlierSplitsAlone()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        InvoiceNos: List of [Code[20]];
        EntryNos: List of [Integer];
        PartIds: List of [Text];
        DeductionNo, EarlierNo, PartNo : Integer;
        FirstPartId, SecondPartId : Text;
    begin
        // [SCENARIO] The same three deductions, but split one at a time with the poll run after each
        // split. A split already read must not be read again off a later search that still carries
        // its parts, and the deductions not yet split must be left alone.
        Initialize();

        // [GIVEN] Three deductions on three invoices
        InvoiceNos := OpenPostedInvoiceNos(3);
        for DeductionNo := 1 to 3 do begin
            UnpaidDeduction(InvoiceNos.Get(DeductionNo), AlvysDeduction);
            EntryNos.Add(AlvysDeduction."Entry No.");
            PartIds.Add(AlvysStyleId());
            PartIds.Add(AlvysStyleId());
        end;

        // [WHEN] Each is split in turn and the poll runs after every split. Every search carries the
        // parts of the splits before it, and the deductions not yet split under their own Ids.
        for DeductionNo := 1 to 3 do begin
            Clear(Items);
            for EarlierNo := 1 to DeductionNo do begin
                AlvysDeduction.Get(EntryNos.Get(EarlierNo));
                AddSearchItem(Items, PartIds.Get((EarlierNo - 1) * 2 + 1), AlvysDeduction."Group Id", -0.75, false);
                AddSearchItem(Items, PartIds.Get((EarlierNo - 1) * 2 + 2), AlvysDeduction."Group Id", -0.5, false);
            end;
            for EarlierNo := DeductionNo + 1 to 3 do begin
                AlvysDeduction.Get(EntryNos.Get(EarlierNo));
                AddSearchItem(Items, AlvysDeduction.Id, AlvysDeduction."Group Id", AlvysDeduction.Amount, false);
            end;
            AlvysSettlementPoll.RefreshFromSearch(Items);

            // [THEN] Each split read so far still has its own two parts, and nothing more
            for EarlierNo := 1 to DeductionNo do begin
                AlvysDeduction.Get(EntryNos.Get(EarlierNo));
                Assert.IsTrue(AlvysDeduction."Split in Alvys", StrSubstNo('Deduction %1 should be marked split after poll %2.', EarlierNo, DeductionNo));
                Assert.AreEqual(2, SplitPartCount(AlvysDeduction), StrSubstNo('Deduction %1 should still have two parts after poll %2.', EarlierNo, DeductionNo));
            end;

            // [THEN] The deductions not yet split are untouched
            for EarlierNo := DeductionNo + 1 to 3 do begin
                AlvysDeduction.Get(EntryNos.Get(EarlierNo));
                Assert.IsFalse(AlvysDeduction."Split in Alvys", StrSubstNo('Deduction %1 should not be marked split before it is split.', EarlierNo));
                Assert.AreEqual(0, SplitPartCount(AlvysDeduction), StrSubstNo('Deduction %1 should have no parts before it is split.', EarlierNo));
            end;
        end;

        // [THEN] Every part is logged exactly once, however many polls read it
        for PartNo := 1 to PartIds.Count() do
            Assert.AreEqual(1, DeductionRowCount(PartIds.Get(PartNo)), StrSubstNo('Part %1 should be logged once.', PartIds.Get(PartNo)));

        for DeductionNo := 1 to 3 do begin
            AlvysDeduction.Get(EntryNos.Get(DeductionNo));
            CleanUpDeduction(AlvysDeduction.Id);
        end;
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure FourSplitsDeepStillSettleTheDeductionOnce()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        Leaf: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        InvoiceNo: Code[20];
        LeafIds: List of [Text];
        SplitEntryNos: List of [Integer];
        SplitId, LeafId : Text;
        EntryNo, Depth : Integer;
        RemainingBefore: Decimal;
    begin
        // [SCENARIO] Alvys can go on splitting a part it has already split. Four splits deep, every
        // part still points back at the one it came from, and settling the leaves settles the
        // deduction Business Central raised exactly once.
        Initialize();
        RequireJournalSetup();
        ClearSettlementBatch();

        // [GIVEN] A deduction of -1.25 against an open invoice
        InvoiceNo := OpenPostedInvoiceNo();
        RemainingBefore := InvoiceRemainingAmount(InvoiceNo);
        UnpaidDeduction(InvoiceNo, AlvysDeduction);
        SplitId := AlvysStyleId();

        // [WHEN] It is split, and the part carrying the balance is split again three times over.
        // Each split leaves a -0.25 part behind and carries the rest into the next one.
        for Depth := 1 to 4 do begin
            LeafId := AlvysStyleId();
            LeafIds.Add(LeafId);
            SplitId := AlvysStyleId();
            Clear(Items);
            AddSearchItem(Items, LeafId, AlvysDeduction."Group Id", -0.25, false);
            // What is left of the deduction after the parts split off so far, carried into the
            // next split: -1.00, then -0.75, -0.50 and -0.25.
            AddSearchItem(Items, SplitId, AlvysDeduction."Group Id", -1.25 + (Depth * 0.25), false);
            AddOpenLeaves(Items, AlvysDeduction."Group Id", LeafIds, LeafId);
            AlvysSettlementPoll.RefreshFromSearch(Items);
            FindDeduction(SplitId, SplitPart);
            SplitEntryNos.Add(SplitPart."Entry No.");
        end;
        LeafIds.Add(SplitId);

        // [THEN] The chain runs from the last split back to the deduction, and each level is marked
        // split and has its two parts
        FindDeduction(SplitId, Leaf);
        for Depth := 4 downto 1 do begin
            if Depth = 1 then
                EntryNo := AlvysDeduction."Entry No."
            else
                EntryNo := SplitEntryNos.Get(Depth - 1);
            Assert.AreEqual(EntryNo, Leaf."Split From Entry No.", StrSubstNo('The part from split %1 should point at the deduction it was split from.', Depth));
            Leaf.Get(EntryNo);
            Assert.IsTrue(Leaf."Split in Alvys", StrSubstNo('The deduction split at level %1 should be marked split.', Depth));
            Assert.AreEqual(2, SplitPartCount(Leaf), StrSubstNo('Split %1 should have logged two parts.', Depth));
        end;

        // [WHEN] Alvys settles every leaf and each is applied
        Clear(Items);
        foreach LeafId in LeafIds do
            AddSearchItem(Items, LeafId, AlvysDeduction."Group Id", -0.25, true);
        AlvysSettlementPoll.RefreshFromSearch(Items);
        foreach LeafId in LeafIds do begin
            FindDeduction(LeafId, Leaf);
            AlvysSettlementPoll.ApplySettledDeduction(Leaf);
        end;
        PostSettlementBatch();

        // [THEN] The deduction is paid, applied and posted, and the invoice was paid down by its
        // amount once, not once per level
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Is Paid", 'A deduction settled four splits down should be marked paid.');
        Assert.IsTrue(AlvysDeduction."Settlement Applied", 'A deduction settled four splits down should be marked applied.');
        Assert.IsTrue(AlvysDeduction."Settlement Posted", 'A deduction settled four splits down should be marked posted.');
        Assert.AreEqual(0, AlvysDeduction."Remaining Amount", 'Nothing should remain once every leaf is applied.');
        Assert.AreEqual(RemainingBefore - 1.25, InvoiceRemainingAmount(InvoiceNo), 'The invoice should be paid down by the deduction once over.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SplitOfASplitPaysTheInvoiceALinePerSettledPart()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        Leaf: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        InvoiceNo, CustomerNo : Code[20];
        PartId, SiblingId, FirstSubPartId, SecondSubPartId : Text;
        PartEntryNo, LedgerWatermark, PaymentCount : Integer;
        RemainingBefore, PostedTotal : Decimal;
        WasAutoPost: Boolean;
    begin
        // [SCENARIO] Once every part of a split of a split is paid, each one is written to the
        // payment journal as its own line and posts as its own payment against the invoice, and
        // every record up the chain ends up saying so.
        Initialize();
        RequireJournalSetup();
        ClearSettlementBatch();
        // Auto-posting would post each line as it was written, leaving nothing in the journal to
        // look at, so the lines are posted here instead and the company's setting put back after.
        WasAutoPost := SetAutoPostDeductions(false);

        // [GIVEN] A deduction of -1.25 split into -0.75 and -0.50, with the -0.75 split again into
        // -0.50 and -0.25, and every part paid in Alvys
        InvoiceNo := OpenPostedInvoiceNo();
        CustomerNo := BillToCustomerNo(InvoiceNo);
        RemainingBefore := InvoiceRemainingAmount(InvoiceNo);
        UnpaidDeduction(InvoiceNo, AlvysDeduction);
        PartId := AlvysStyleId();
        SiblingId := AlvysStyleId();
        FirstSubPartId := AlvysStyleId();
        SecondSubPartId := AlvysStyleId();

        AddSearchItem(Items, PartId, AlvysDeduction."Group Id", -0.75, false);
        AddSearchItem(Items, SiblingId, AlvysDeduction."Group Id", -0.5, false);
        AlvysSettlementPoll.RefreshFromSearch(Items);
        FindSplitPart(AlvysDeduction, PartId, SplitPart);
        PartEntryNo := SplitPart."Entry No.";

        Clear(Items);
        AddSearchItem(Items, FirstSubPartId, AlvysDeduction."Group Id", -0.5, true);
        AddSearchItem(Items, SecondSubPartId, AlvysDeduction."Group Id", -0.25, true);
        AddSearchItem(Items, SiblingId, AlvysDeduction."Group Id", -0.5, true);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [WHEN] The poll applies everything it has to apply
        ApplyEverythingSettled(AlvysDeduction."Group Id");

        // [THEN] Each settled part has a journal line of its own, for its own amount, applied to the
        // invoice the deduction was raised against
        Assert.AreEqual(3, SettlementLineCount(), 'Each settled part should have a line of its own in the payment journal.');
        SplitPart.Get(PartEntryNo);
        FindSplitPart(SplitPart, FirstSubPartId, Leaf);
        AssertSettlementLine(Leaf.Id, -0.5, InvoiceNo, CustomerNo);
        SplitPart.Get(PartEntryNo);
        FindSplitPart(SplitPart, SecondSubPartId, Leaf);
        AssertSettlementLine(Leaf.Id, -0.25, InvoiceNo, CustomerNo);
        FindSplitPart(AlvysDeduction, SiblingId, Leaf);
        AssertSettlementLine(Leaf.Id, -0.5, InvoiceNo, CustomerNo);

        // [THEN] Nothing was written for the two records Alvys split, which it never settled
        AssertNoSettlementLine(AlvysDeduction.Id, 'the deduction that was split');
        SplitPart.Get(PartEntryNo);
        AssertNoSettlementLine(SplitPart.Id, 'the part that was split again');

        // [THEN] Before the batch is posted, everything is applied and nothing is posted
        AssertApplied(PartEntryNo, 'the part that was split again');
        AssertApplied(AlvysDeduction."Entry No.", 'the deduction');
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsFalse(AlvysDeduction."Settlement Posted", 'Nothing should be marked posted while the lines are still in the journal.');

        // [WHEN] The batch is posted
        LedgerWatermark := LastCustLedgerEntryNo();
        PostSettlementBatch();

        // [THEN] The journal is empty, and one payment per part was posted for the settled amounts
        Assert.AreEqual(0, SettlementLineCount(), 'Posting should leave no settlement lines behind.');
        PostedTotal := PostedPaymentTotal(CustomerNo, LedgerWatermark, PaymentCount);
        Assert.AreEqual(3, PaymentCount, 'Each part should have posted as a payment of its own.');
        Assert.AreEqual(-1.25, PostedTotal, 'The payments together should come to the deduction amount.');
        Assert.AreEqual(RemainingBefore - 1.25, InvoiceRemainingAmount(InvoiceNo), 'The invoice should be paid down by the deduction once over.');

        // [THEN] Every part, and every record above it, is marked posted with nothing remaining
        SplitPart.Get(PartEntryNo);
        FindSplitPart(SplitPart, FirstSubPartId, Leaf);
        AssertPosted(Leaf."Entry No.", 'the first part of the second split');
        SplitPart.Get(PartEntryNo);
        FindSplitPart(SplitPart, SecondSubPartId, Leaf);
        AssertPosted(Leaf."Entry No.", 'the second part of the second split');
        FindSplitPart(AlvysDeduction, SiblingId, Leaf);
        AssertPosted(Leaf."Entry No.", 'the part of the first split');
        AssertPosted(PartEntryNo, 'the part that was split again');
        AssertPosted(AlvysDeduction."Entry No.", 'the deduction');

        SetAutoPostDeductions(WasAutoPost);
        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure FourSplitsDeepPayTheInvoiceALinePerLeaf()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        Leaf: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        InvoiceNo, CustomerNo : Code[20];
        LeafIds: List of [Text];
        SplitEntryNos: List of [Integer];
        SplitId, LeafId : Text;
        EntryNo, Depth, LedgerWatermark, PaymentCount : Integer;
        RemainingBefore, PostedTotal : Decimal;
        WasAutoPost: Boolean;
    begin
        // [SCENARIO] The same four splits deep: five parts were settled, so five lines are written
        // and five payments posted, and the four records Alvys split along the way pay nothing
        // themselves but end up marked posted.
        Initialize();
        RequireJournalSetup();
        ClearSettlementBatch();
        WasAutoPost := SetAutoPostDeductions(false);

        // [GIVEN] A deduction of -1.25 split four times over, leaving a -0.25 part behind each time
        InvoiceNo := OpenPostedInvoiceNo();
        CustomerNo := BillToCustomerNo(InvoiceNo);
        RemainingBefore := InvoiceRemainingAmount(InvoiceNo);
        UnpaidDeduction(InvoiceNo, AlvysDeduction);
        for Depth := 1 to 4 do begin
            LeafId := AlvysStyleId();
            LeafIds.Add(LeafId);
            SplitId := AlvysStyleId();
            Clear(Items);
            AddSearchItem(Items, LeafId, AlvysDeduction."Group Id", -0.25, false);
            AddSearchItem(Items, SplitId, AlvysDeduction."Group Id", -1.25 + (Depth * 0.25), false);
            AddOpenLeaves(Items, AlvysDeduction."Group Id", LeafIds, LeafId);
            AlvysSettlementPoll.RefreshFromSearch(Items);
            FindDeduction(SplitId, SplitPart);
            SplitEntryNos.Add(SplitPart."Entry No.");
        end;
        LeafIds.Add(SplitId);

        // [GIVEN] Alvys settles every one of the five parts
        Clear(Items);
        foreach LeafId in LeafIds do
            AddSearchItem(Items, LeafId, AlvysDeduction."Group Id", -0.25, true);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [WHEN] The parts are applied one at a time, the way the poll reaches them

        // [THEN] Each one takes its own amount off what the deduction has left to apply, and off
        // every part it was split out of on the way up
        ApplyLeavesInTurn(AlvysDeduction."Entry No.", LeafIds, SplitEntryNos);
        Assert.AreEqual(0, SettledUnappliedCount(AlvysDeduction."Group Id"), 'The poll should have nothing left to apply.');

        // [THEN] Five lines were written, one per settled part, and none for the records that were
        // split
        Assert.AreEqual(5, SettlementLineCount(), 'Each settled part should have a line of its own in the payment journal.');
        foreach LeafId in LeafIds do begin
            FindDeduction(LeafId, Leaf);
            AssertSettlementLine(Leaf.Id, -0.25, InvoiceNo, CustomerNo);
        end;
        AssertNoSettlementLine(AlvysDeduction.Id, 'the deduction that was split');
        foreach EntryNo in SplitEntryNos do begin
            SplitPart.Get(EntryNo);
            if SplitPart."Split in Alvys" then
                AssertNoSettlementLine(SplitPart.Id, 'a part that was split again');
        end;

        // [WHEN] The batch is posted
        LedgerWatermark := LastCustLedgerEntryNo();
        PostSettlementBatch();

        // [THEN] The journal is empty and five payments were posted, together paying the deduction
        Assert.AreEqual(0, SettlementLineCount(), 'Posting should leave no settlement lines behind.');
        PostedTotal := PostedPaymentTotal(CustomerNo, LedgerWatermark, PaymentCount);
        Assert.AreEqual(5, PaymentCount, 'Each part should have posted as a payment of its own.');
        Assert.AreEqual(-1.25, PostedTotal, 'The payments together should come to the deduction amount.');
        Assert.AreEqual(RemainingBefore - 1.25, InvoiceRemainingAmount(InvoiceNo), 'The invoice should be paid down by the deduction once over.');

        // [THEN] Every part and every level above it is marked posted with nothing remaining
        foreach LeafId in LeafIds do begin
            FindDeduction(LeafId, Leaf);
            AssertPosted(Leaf."Entry No.", StrSubstNo('part %1', LeafId));
        end;
        foreach EntryNo in SplitEntryNos do
            AssertPosted(EntryNo, 'a part that was split again');
        AssertPosted(AlvysDeduction."Entry No.", 'the deduction');

        SetAutoPostDeductions(WasAutoPost);
        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SplitOfASplitPostsEachPartAsItIsAppliedWhenAutoPosting()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        Leaf: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        InvoiceNo, CustomerNo : Code[20];
        PartId, SiblingId, FirstSubPartId, SecondSubPartId : Text;
        PartEntryNo, LedgerWatermark, PaymentCount : Integer;
        RemainingBefore, PostedTotal : Decimal;
        WasAutoPost: Boolean;
    begin
        // [SCENARIO] The same chain with the setup posting settlements itself: each part is posted as
        // it is applied, so nothing is left in the journal for anyone to post by hand.
        Initialize();
        RequireJournalSetup();
        ClearSettlementBatch();
        WasAutoPost := SetAutoPostDeductions(true);

        // [GIVEN] A deduction of -1.25 split into -0.75 and -0.50, the -0.75 split again into -0.50
        // and -0.25, and every part paid in Alvys
        InvoiceNo := OpenPostedInvoiceNo();
        CustomerNo := BillToCustomerNo(InvoiceNo);
        RemainingBefore := InvoiceRemainingAmount(InvoiceNo);
        UnpaidDeduction(InvoiceNo, AlvysDeduction);
        PartId := AlvysStyleId();
        SiblingId := AlvysStyleId();
        FirstSubPartId := AlvysStyleId();
        SecondSubPartId := AlvysStyleId();

        AddSearchItem(Items, PartId, AlvysDeduction."Group Id", -0.75, false);
        AddSearchItem(Items, SiblingId, AlvysDeduction."Group Id", -0.5, false);
        AlvysSettlementPoll.RefreshFromSearch(Items);
        FindSplitPart(AlvysDeduction, PartId, SplitPart);
        PartEntryNo := SplitPart."Entry No.";

        Clear(Items);
        AddSearchItem(Items, FirstSubPartId, AlvysDeduction."Group Id", -0.5, true);
        AddSearchItem(Items, SecondSubPartId, AlvysDeduction."Group Id", -0.25, true);
        AddSearchItem(Items, SiblingId, AlvysDeduction."Group Id", -0.5, true);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [WHEN] The poll applies everything it has to apply
        LedgerWatermark := LastCustLedgerEntryNo();
        ApplyEverythingSettled(AlvysDeduction."Group Id");

        // [THEN] Nothing was left in the journal, and each part posted as its own payment
        Assert.AreEqual(0, SettlementLineCount(), 'Auto-posting should leave no settlement lines behind.');
        PostedTotal := PostedPaymentTotal(CustomerNo, LedgerWatermark, PaymentCount);
        Assert.AreEqual(3, PaymentCount, 'Each part should have posted as a payment of its own.');
        Assert.AreEqual(-1.25, PostedTotal, 'The payments together should come to the deduction amount.');
        Assert.AreEqual(RemainingBefore - 1.25, InvoiceRemainingAmount(InvoiceNo), 'The invoice should be paid down by the deduction once over.');

        // [THEN] Every part, and every record above it, is applied and posted with nothing remaining
        SplitPart.Get(PartEntryNo);
        FindSplitPart(SplitPart, FirstSubPartId, Leaf);
        AssertPosted(Leaf."Entry No.", 'the first part of the second split');
        SplitPart.Get(PartEntryNo);
        FindSplitPart(SplitPart, SecondSubPartId, Leaf);
        AssertPosted(Leaf."Entry No.", 'the second part of the second split');
        FindSplitPart(AlvysDeduction, SiblingId, Leaf);
        AssertPosted(Leaf."Entry No.", 'the part of the first split');
        AssertPosted(PartEntryNo, 'the part that was split again');
        AssertPosted(AlvysDeduction."Entry No.", 'the deduction');

        // [THEN] The records Alvys split paid nothing themselves
        AssertNoSettlementLine(AlvysDeduction.Id, 'the deduction that was split');
        SplitPart.Get(PartEntryNo);
        AssertNoSettlementLine(SplitPart.Id, 'the part that was split again');

        SetAutoPostDeductions(WasAutoPost);
        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure FourSplitsDeepPostEachLeafAsItIsAppliedWhenAutoPosting()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        Leaf: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        InvoiceNo, CustomerNo : Code[20];
        LeafIds: List of [Text];
        SplitEntryNos: List of [Integer];
        SplitId, LeafId : Text;
        EntryNo, Depth, LedgerWatermark, PaymentCount : Integer;
        RemainingBefore, PostedTotal : Decimal;
        WasAutoPost: Boolean;
    begin
        // [SCENARIO] Four splits deep with the setup posting settlements itself: the five parts post
        // as they are applied, and the four records Alvys split end up posted behind them.
        Initialize();
        RequireJournalSetup();
        ClearSettlementBatch();
        WasAutoPost := SetAutoPostDeductions(true);

        // [GIVEN] A deduction of -1.25 split four times over, every part settled in Alvys
        InvoiceNo := OpenPostedInvoiceNo();
        CustomerNo := BillToCustomerNo(InvoiceNo);
        RemainingBefore := InvoiceRemainingAmount(InvoiceNo);
        UnpaidDeduction(InvoiceNo, AlvysDeduction);
        for Depth := 1 to 4 do begin
            LeafId := AlvysStyleId();
            LeafIds.Add(LeafId);
            SplitId := AlvysStyleId();
            Clear(Items);
            AddSearchItem(Items, LeafId, AlvysDeduction."Group Id", -0.25, false);
            AddSearchItem(Items, SplitId, AlvysDeduction."Group Id", -1.25 + (Depth * 0.25), false);
            AddOpenLeaves(Items, AlvysDeduction."Group Id", LeafIds, LeafId);
            AlvysSettlementPoll.RefreshFromSearch(Items);
            FindDeduction(SplitId, SplitPart);
            SplitEntryNos.Add(SplitPart."Entry No.");
        end;
        LeafIds.Add(SplitId);

        Clear(Items);
        foreach LeafId in LeafIds do
            AddSearchItem(Items, LeafId, AlvysDeduction."Group Id", -0.25, true);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [WHEN] The parts are applied one at a time, the way the poll reaches them

        // [THEN] Each one takes its own amount off what the deduction has left to apply, and off
        // every part it was split out of on the way up, with the posting on each one changing none
        // of it
        LedgerWatermark := LastCustLedgerEntryNo();
        ApplyLeavesInTurn(AlvysDeduction."Entry No.", LeafIds, SplitEntryNos);
        Assert.AreEqual(0, SettledUnappliedCount(AlvysDeduction."Group Id"), 'The poll should have nothing left to apply.');

        // [THEN] Nothing was left in the journal, and each part posted as its own payment
        Assert.AreEqual(0, SettlementLineCount(), 'Auto-posting should leave no settlement lines behind.');
        PostedTotal := PostedPaymentTotal(CustomerNo, LedgerWatermark, PaymentCount);
        Assert.AreEqual(5, PaymentCount, 'Each part should have posted as a payment of its own.');
        Assert.AreEqual(-1.25, PostedTotal, 'The payments together should come to the deduction amount.');
        Assert.AreEqual(RemainingBefore - 1.25, InvoiceRemainingAmount(InvoiceNo), 'The invoice should be paid down by the deduction once over.');

        // [THEN] Every part and every level above it is posted, and the split records paid nothing
        foreach LeafId in LeafIds do begin
            FindDeduction(LeafId, Leaf);
            AssertPosted(Leaf."Entry No.", StrSubstNo('part %1', LeafId));
        end;
        foreach EntryNo in SplitEntryNos do begin
            AssertPosted(EntryNo, 'a part that was split again');
            SplitPart.Get(EntryNo);
            if SplitPart."Split in Alvys" then
                AssertNoSettlementLine(SplitPart.Id, 'a part that was split again');
        end;
        AssertPosted(AlvysDeduction."Entry No.", 'the deduction');
        AssertNoSettlementLine(AlvysDeduction.Id, 'the deduction that was split');

        SetAutoPostDeductions(WasAutoPost);
        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SettledDeductionIsLinkedToTheStatementThatPaidIt()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        Statements: JsonArray;
    begin
        // [SCENARIO] A statement line carries no deduction Id, so a paid deduction is found on its
        // owner operator's statement by its description and amount, and takes the statement's
        // number and date.
        Initialize();

        // [GIVEN] A settled deduction, and two statements for its owner operator, one listing it
        SettledDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        SetOwnerOperator(AlvysDeduction, OwnerOperatorTok);
        AddStatement(Statements, 990001, WorkDate() - 7, OwnerOperatorTok, 'Some other deduction', -1.25);
        AddStatement(Statements, 990002, WorkDate() - 1, OwnerOperatorTok, AlvysDeduction.Description, AlvysDeduction.Amount);

        // [WHEN] The poll matches the statements
        MatchOnly(AlvysDeduction, Statements);

        // [THEN] The deduction is linked to the statement that lists it
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.AreEqual(990002, AlvysDeduction."Statement No.", 'The deduction should be linked to the statement that lists it.');
        Assert.AreEqual(WorkDate() - 1, AlvysDeduction."Statement Date", 'The deduction should take the date of the statement that paid it.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure StatementLineIsNotMatchedAcrossOwnerOperatorsOrAmounts()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        Statements: JsonArray;
    begin
        // [SCENARIO] The description alone is not enough: a line on another owner operator's
        // statement, or for another amount, did not pay this deduction.
        Initialize();

        // [GIVEN] A settled deduction, and statements listing its description for another owner
        // operator and for another amount
        SettledDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        SetOwnerOperator(AlvysDeduction, OwnerOperatorTok);
        AddStatement(Statements, 990003, WorkDate(), 'DR0000000000000000099', AlvysDeduction.Description, AlvysDeduction.Amount);
        AddStatement(Statements, 990004, WorkDate(), OwnerOperatorTok, AlvysDeduction.Description, AlvysDeduction.Amount - 1);

        // [WHEN] The poll matches the statements
        MatchOnly(AlvysDeduction, Statements);

        // [THEN] Neither is taken as its statement
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.AreEqual(0, AlvysDeduction."Statement No.", 'A line for another owner operator or amount should not be matched.');
        Assert.AreEqual(0D, AlvysDeduction."Statement Date", 'An unmatched deduction should have no statement date.');

        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure PollKeepsTheDescriptionAlvysHasForADeduction()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        Items: JsonArray;
    begin
        // [SCENARIO] Alvys users edit a deduction's description after Business Central sends it.
        // The poll keeps the text Alvys has now, paid or not, beside the Description sent.
        Initialize();

        // [GIVEN] An unpaid deduction, and a search returning it still unpaid under an edited text
        LoggedDeduction(SentDescriptionTok, -465.12, false, AlvysDeduction);
        AddPartItem(Items, AlvysDeduction.Id, AlvysDeduction."Group Id", AlvysDeduction.Amount, false, EditedDescriptionTok);

        // [WHEN] The poll reads the search
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [THEN] The edited text is kept, and the Description sent is left as it was
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.AreEqual(EditedDescriptionTok, AlvysDeduction."Alvys Description", 'The poll should keep the description the deduction has in Alvys.');
        Assert.AreEqual(SentDescriptionTok, AlvysDeduction.Description, 'The description Business Central sent should be kept.');
        Assert.IsFalse(AlvysDeduction."Is Paid", 'A deduction returned unpaid should stay unpaid.');

        // [WHEN] A later search returns it paid under a text edited again
        Clear(Items);
        AddPartItem(Items, AlvysDeduction.Id, AlvysDeduction."Group Id", AlvysDeduction.Amount, true, EditedAgainDescriptionTok);
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [THEN] It is paid and carries the latest text
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Is Paid", 'A deduction returned paid should be marked paid.');
        Assert.AreEqual(EditedAgainDescriptionTok, AlvysDeduction."Alvys Description", 'The poll should keep the latest description Alvys has.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure StatementLineWithTheAlvysDescriptionLinksTheDeduction()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        Items, Statements : JsonArray;
    begin
        // [SCENARIO] A statement line carries the text the deduction has in Alvys, not the one
        // Business Central sent, so a deduction whose description was edited in Alvys is still
        // found on the statement that paid it.
        Initialize();

        // [GIVEN] A deduction the poll reads back paid under an edited text, and a statement whose
        // line carries that text
        LoggedDeduction(SentDescriptionTok, -465.12, false, AlvysDeduction);
        AddPartItem(Items, AlvysDeduction.Id, AlvysDeduction."Group Id", AlvysDeduction.Amount, true, EditedDescriptionTok);
        AlvysSettlementPoll.RefreshFromSearch(Items);
        AddStatement(Statements, 990030, WorkDate() - 4, OwnerOperatorTok, EditedDescriptionTok, AlvysDeduction.Amount);

        // [WHEN] The poll matches the statements
        MatchOnly(AlvysDeduction, Statements);

        // [THEN] The deduction is linked to that statement and takes its date
        Assert.AreEqual(990030, AlvysDeduction."Statement No.", 'A deduction edited in Alvys should be linked to the statement line carrying its Alvys text.');
        Assert.AreEqual(WorkDate() - 4, AlvysDeduction."Statement Date", 'The deduction should take the date of the statement that paid it.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure StatementLineWithTheDescriptionSentLinksTheDeduction()
    var
        WithoutAlvysText, EditedLater : Record "BAASI Alvys Deduction";
        Statements: JsonArray;
    begin
        // [SCENARIO] The description Business Central sent still links a deduction the poll has no
        // Alvys text for, and one edited in Alvys after its statement was generated.
        Initialize();

        // [GIVEN] A paid deduction with no Alvys description, one whose Alvys description differs
        // from the line, and a statement listing both under the descriptions sent
        LoggedDeduction(SentDescriptionTok, -12.34, true, WithoutAlvysText);
        LoggedDeduction(SentDescriptionTok, -56.78, true, EditedLater);
        EditedLater."Alvys Description" := EditedDescriptionTok;
        EditedLater.Modify(true);
        AddStatement(Statements, 990031, WorkDate() - 6, OwnerOperatorTok, SentDescriptionTok, WithoutAlvysText.Amount);
        AddStatementLine(Statements, 990031, SentDescriptionTok, EditedLater.Amount);

        // [WHEN] The poll matches the statements
        MatchOnly(WithoutAlvysText, Statements);
        MatchOnly(EditedLater, Statements);

        // [THEN] Both are linked through the description sent
        Assert.AreEqual(990031, WithoutAlvysText."Statement No.", 'A deduction without an Alvys description should be matched on the description sent.');
        Assert.AreEqual(WorkDate() - 6, WithoutAlvysText."Statement Date", 'The deduction should take the date of the statement that paid it.');
        Assert.AreEqual(990031, EditedLater."Statement No.", 'A statement line carrying the description sent should still be matched after an edit in Alvys.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SplitPartsKeepTheDescriptionAlvysGaveThem()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        Items: JsonArray;
        PartId: Text;
    begin
        // [SCENARIO] A part of a split is logged with the text Alvys gave it, which is what its
        // statement line carries.
        Initialize();

        // [GIVEN] A deduction Alvys has split, its parts named after the edited text
        LoggedDeduction(SentDescriptionTok, -1.25, false, AlvysDeduction);
        PartId := AlvysStyleId();
        AddPartItem(Items, PartId, AlvysDeduction."Group Id", -0.75, false, EditedDescriptionTok + ' (part 1)');
        AddPartItem(Items, AlvysStyleId(), AlvysDeduction."Group Id", -0.5, false, EditedDescriptionTok + ' (part 2)');

        // [WHEN] The poll reads the search
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [THEN] The part carries the text Alvys gave it
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        FindSplitPart(AlvysDeduction, PartId, SplitPart);
        Assert.AreEqual(EditedDescriptionTok + ' (part 1)', SplitPart."Alvys Description", 'A split part should keep the description Alvys gave it.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure DeductionNoStatementListsPostsOnTheWorkDate()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        GenJnlLine: Record "Gen. Journal Line";
        Statements: JsonArray;
        WasAutoPost: Boolean;
    begin
        // [SCENARIO] A deduction marked paid in Alvys without a statement is still applied, on the
        // work date of the run that applies it.
        Initialize();
        RequireJournalSetup();
        ClearSettlementBatch();
        WasAutoPost := SetAutoPostDeductions(false);

        // [GIVEN] A settled deduction that no statement lists
        SettledDeduction(OpenPostedInvoiceNo(), AlvysDeduction);
        SetOwnerOperator(AlvysDeduction, OwnerOperatorTok);
        AddStatement(Statements, 990005, WorkDate() - 3, OwnerOperatorTok, 'Some other deduction', -1.25);
        MatchOnly(AlvysDeduction, Statements);

        // [WHEN] It is applied
        AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);

        // [THEN] Its payment is dated the work date
        GenJnlLine.SetRange("BAASI Alvys Deduction Id", AlvysDeduction.Id);
        Assert.IsTrue(GenJnlLine.FindFirst(), 'The settlement should be written to the payment journal.');
        Assert.AreEqual(WorkDate(), GenJnlLine."Posting Date", 'A settlement no statement lists should post on the work date.');

        SetAutoPostDeductions(WasAutoPost);
        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SettlementOnAFutureStatementDatePostsWithoutAWarning()
    begin
        // [SCENARIO] A statement is dated at the end of its pay period, which can be after the day
        // the poll finds it. The payment posts on that date, with nothing asked of a user: the job
        // queue has nobody to answer a confirmation, and this session raises on one.
        Initialize();
        PostOnStatementDate(OpenPostedInvoiceNo(), WorkDate() + 9, WorkDate() + 9);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SettlementOnAStatementDatedBeforeTheInvoicePostsOnTheInvoiceDate()
    var
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        // [SCENARIO] A statement can be generated for a pay period that ended before the invoice was
        // posted, and Business Central refuses to apply a payment to an invoice posted after it. So
        // the payment posts on the invoice's own date instead.
        Initialize();
        SalesInvHeader.Get(OpenPostedInvoiceNoPostableOnItsOwnDate());
        PostOnStatementDate(SalesInvHeader."No.", SalesInvHeader."Posting Date" - 30, SalesInvHeader."Posting Date");
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure SplitPartsAreLinkedToTheStatementsThatPaidThem()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        Leaf: Record "BAASI Alvys Deduction";
        CustLedgEntry: Record "Cust. Ledger Entry";
        Items, Statements : JsonArray;
        InvoiceNo: Code[20];
        PartId, SiblingId, FirstSubPartId, SecondSubPartId, Description : Text;
        FirstDate, SecondDate : Date;
        WasAutoPost: Boolean;
        Watermark: Integer;
    begin
        // [SCENARIO] Each part of a split, at any depth, is its own line on whichever statement paid
        // it, named after the deduction with a "(part n)" for every split it went through. Each is
        // linked to its own statement and posts on that statement's date; the parts that were split
        // again have no statement of their own.
        Initialize();
        RequireJournalSetup();
        ClearSettlementBatch();
        WasAutoPost := SetAutoPostDeductions(true);

        // [GIVEN] A deduction of -1.25 split into -0.75 and -0.50, and the -0.75 split into -0.50
        // and -0.25, the way Alvys names the parts
        InvoiceNo := OpenPostedInvoiceNo();
        UnpaidDeduction(InvoiceNo, AlvysDeduction);
        SetOwnerOperator(AlvysDeduction, OwnerOperatorTok);
        Description := AlvysDeduction.Description;
        PartId := AlvysStyleId();
        SiblingId := AlvysStyleId();
        AddPartItem(Items, PartId, AlvysDeduction."Group Id", -0.75, false, Description + '  (part 1)');
        AddPartItem(Items, SiblingId, AlvysDeduction."Group Id", -0.5, false, Description + '  (part 2)');
        AlvysSettlementPoll.RefreshFromSearch(Items);
        FirstSubPartId := AlvysStyleId();
        SecondSubPartId := AlvysStyleId();
        Clear(Items);
        AddPartItem(Items, FirstSubPartId, AlvysDeduction."Group Id", -0.5, false, Description + '  (part 1) (part 1)');
        AddPartItem(Items, SecondSubPartId, AlvysDeduction."Group Id", -0.25, false, Description + '  (part 1) (part 2)');
        AddPartItem(Items, SiblingId, AlvysDeduction."Group Id", -0.5, false, Description + '  (part 2)');
        AlvysSettlementPoll.RefreshFromSearch(Items);

        // [GIVEN] All three leaves paid, two on one statement and the third on a later one
        Clear(Items);
        AddPartItem(Items, FirstSubPartId, AlvysDeduction."Group Id", -0.5, true, Description + '  (part 1) (part 1)');
        AddPartItem(Items, SecondSubPartId, AlvysDeduction."Group Id", -0.25, true, Description + '  (part 1) (part 2)');
        AddPartItem(Items, SiblingId, AlvysDeduction."Group Id", -0.5, true, Description + '  (part 2)');
        AlvysSettlementPoll.RefreshFromSearch(Items);
        FirstDate := WorkDate() - 2;
        SecondDate := WorkDate() + 5;
        AddStatement(Statements, 990010, FirstDate, OwnerOperatorTok, Description + '  (part 1) (part 1)', -0.5);
        AddStatementLine(Statements, 990010, Description + '  (part 2)', -0.5);
        AddStatement(Statements, 990011, SecondDate, OwnerOperatorTok, Description + '  (part 1) (part 2)', -0.25);

        // [WHEN] The poll matches the statements over what it would apply
        Leaf.SetRange("Group Id", AlvysDeduction."Group Id");
        Leaf.SetRange("Is Paid", true);
        Leaf.SetRange("Settlement Applied", false);
        Leaf.SetRange("Split in Alvys", false);
        AlvysSettlementPoll.MatchStatements(Leaf, Statements);

        // [THEN] Each leaf is linked to its own statement
        AssertLinked(AlvysDeduction, FirstSubPartId, PartId, 990010, FirstDate);
        AssertLinked(AlvysDeduction, SecondSubPartId, PartId, 990011, SecondDate);
        AssertLinked(AlvysDeduction, SiblingId, '', 990010, FirstDate);

        // [THEN] Neither the deduction nor the part split again is linked: they were never on a statement
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.AreEqual(0, AlvysDeduction."Statement No.", 'The deduction that was split should not be linked to a statement.');
        FindSplitPart(AlvysDeduction, PartId, SplitPart);
        Assert.AreEqual(0, SplitPart."Statement No.", 'A part that was split again should not be linked to a statement.');

        // [WHEN] Each leaf is applied and posted
        Watermark := LastCustLedgerEntryNo();
        Leaf.FindSet();
        repeat
            AlvysSettlementPoll.ApplySettledDeduction(Leaf);
        until Leaf.Next() = 0;

        // [THEN] Each payment is posted on the date of the statement that paid its part
        CustLedgEntry.SetRange("Customer No.", BillToCustomerNo(InvoiceNo));
        CustLedgEntry.SetRange("Document Type", CustLedgEntry."Document Type"::Payment);
        CustLedgEntry.SetFilter("Entry No.", '>%1', Watermark);
        Assert.AreEqual(3, CustLedgEntry.Count(), 'Each leaf should be posted as its own payment.');
        CustLedgEntry.SetRange("Posting Date", FirstDate);
        Assert.AreEqual(2, CustLedgEntry.Count(), 'The two leaves on the first statement should post on its date.');
        CustLedgEntry.SetRange("Posting Date", SecondDate);
        Assert.AreEqual(1, CustLedgEntry.Count(), 'The leaf on the later statement should post on its date.');

        SetAutoPostDeductions(WasAutoPost);
        CleanUpDeduction(AlvysDeduction.Id);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure DriverStatementSearchReturnsFinalizedStatements()
    var
        ResponseObj, StatementObj : JsonObject;
        JsonTkn: JsonToken;
        ErrorText: Text;
        StatementDate: Date;
    begin
        // [SCENARIO] The live statement search answers for an owner operator with statements, in the
        // shape the poll reads.
        Initialize();

        // [WHEN] The sandbox's test owner operator's statements are searched
        Assert.IsTrue(AlvysSalesMgt.SearchDriverStatements(SandboxOwnerOperatorTok, 20200101D, 20301231D, 0, 100, ResponseObj, ErrorText), StrSubstNo('The statement search should succeed: %1', ErrorText));

        // [THEN] Statements come back with a number and a date
        Assert.IsTrue(JsonMgt.GetJsonValueAsInteger(ResponseObj, 'Total') > 0, 'The test owner operator should have settlement statements.');
        ResponseObj.Get('Items', JsonTkn);
        JsonTkn.AsArray().Get(0, JsonTkn);
        StatementObj := JsonTkn.AsObject();
        Assert.AreNotEqual(0, JsonMgt.GetJsonValueAsInteger(StatementObj, 'Number'), 'A statement should carry its number.');
        Assert.IsTrue(Evaluate(StatementDate, JsonMgt.GetJsonValueAsText(StatementObj, 'StatementDate'), 9), 'A statement date should read as a date.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure LiveSplitAndMultiSplitPartsFindTheirStatements()
    var
        Deductions: Record "BAASI Alvys Deduction";
        ResponseObj: JsonObject;
        JsonTkn: JsonToken;
        Items: JsonArray;
        SingleEntryNo, MultiEntryNo, WholeEntryNo : Integer;
    begin
        // [SCENARIO] Against the live sandbox, with nothing simulated: deductions split once and split
        // twice in the Alvys UI, and settled on two real statements, are logged part by part and each
        // leaf is linked to the statement that actually paid it.
        //
        // The fixture was built on 2026-09-18 on Adam Test's truck 12345 and is permanent, since a
        // paid deduction cannot be deleted in Alvys:
        //   PROBE01 -100 split into -60 / -40
        //   PROBE02 -300 split into -200 / -100, and the -200 split again into -120 / -80
        //   PROBE03 -25 never split
        // Statement 1000017 (dated 2026-09-20) paid PROBE01 part 1, PROBE02 part 1 part 1 and PROBE03;
        // statement 1000018 (dated 2026-09-27) paid the other three leaves.
        Initialize();

        // [GIVEN] The probe deductions as Business Central would have logged them when it raised them
        ResponseObj := AlvysSalesMgt.SearchDeductions(20260918D, 20260918D, true, 0, 100);
        ResponseObj.Get('Items', JsonTkn);
        Items := JsonTkn.AsArray();
        SingleEntryNo := InsertProbeDeduction(Items, 'PSI-PROBE01 FR Repair Order 99901', -100, false);
        MultiEntryNo := InsertProbeDeduction(Items, 'PSI-PROBE02 FR Repair Order 99902', -300, false);
        WholeEntryNo := InsertProbeDeduction(Items, 'PSI-PROBE03 FR Repair Order 99903', -25, true);

        // [WHEN] The poll refreshes them from the live search and links them to the live statements.
        // The fixture predates the setup's "Ignore Deductions Before", so the refresh is run with no
        // cutoff.
        AlvysSettlementPoll.RefreshFromSearch(Items, 0D);
        Deductions.SetFilter("Entry No.", '>=%1', SingleEntryNo);
        Deductions.SetRange("Is Paid", true);
        Deductions.SetRange("Split in Alvys", false);
        AlvysSettlementPoll.LinkStatements(Deductions);

        // [THEN] Each leaf is linked to the statement that paid it
        AssertProbeLeaf(SingleEntryNo, '(part 1)', 1000017, 20260920D);
        AssertProbeLeaf(SingleEntryNo, '(part 2)', 1000018, 20260927D);
        AssertProbeLeaf(MultiEntryNo, '(part 1) (part 1)', 1000017, 20260920D);
        AssertProbeLeaf(MultiEntryNo, '(part 1) (part 2)', 1000018, 20260927D);
        AssertProbeLeaf(MultiEntryNo, '(part 2)', 1000018, 20260927D);
        Deductions.Reset();
        Deductions.Get(WholeEntryNo);
        Assert.AreEqual(1000017, Deductions."Statement No.", 'The deduction never split should be linked to the statement that paid it.');
        Assert.AreEqual(20260920D, Deductions."Statement Date", 'The deduction never split should take its statement''s date.');

        // [THEN] The deductions that were split carry no statement of their own
        Deductions.Get(SingleEntryNo);
        Assert.AreEqual(0, Deductions."Statement No.", 'A split deduction should not be linked to a statement.');
        Deductions.Get(MultiEntryNo);
        Assert.AreEqual(0, Deductions."Statement No.", 'A split deduction should not be linked to a statement.');
    end;

    /// <summary>
    /// Logs a probe deduction the way posting an invoice would have. A deduction that was split no
    /// longer exists in Alvys under any Id, so it is given one of its own and found again by its
    /// group, which its parts keep; the one never split keeps its real Id.
    /// </summary>
    local procedure InsertProbeDeduction(var Items: JsonArray; DescriptionTail: Text; Amount: Decimal; Whole: Boolean): Integer
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        ItemObj: JsonObject;
        ItemTkn: JsonToken;
        EntryNo: Integer;
        Description: Text;
    begin
        Description := 'BC Invoice TTG ' + DescriptionTail + ' ';
        foreach ItemTkn in Items do begin
            ItemObj := ItemTkn.AsObject();
            if JsonMgt.GetJsonValueAsText(ItemObj, 'Description').StartsWith(Description.Trim()) then begin
                if AlvysDeduction.FindLast() then
                    EntryNo := AlvysDeduction."Entry No.";
                AlvysDeduction.Init();
                AlvysDeduction."Entry No." := EntryNo + 1;
                if Whole then
                    AlvysDeduction.Id := CopyStr(JsonMgt.GetJsonValueAsText(ItemObj, 'Id'), 1, MaxStrLen(AlvysDeduction.Id))
                else
                    AlvysDeduction.Id := CopyStr(AlvysStyleId(), 1, MaxStrLen(AlvysDeduction.Id));
                AlvysDeduction."Group Id" := CopyStr(JsonMgt.GetJsonValueAsText(ItemObj, 'GroupId'), 1, MaxStrLen(AlvysDeduction."Group Id"));
                AlvysDeduction.Description := CopyStr(Description, 1, MaxStrLen(AlvysDeduction.Description));
                AlvysDeduction.Amount := Amount;
                AlvysDeduction."Remaining Amount" := Amount;
                AlvysDeduction.Date := 20260918D;
                AlvysDeduction."Owner Operator Id" := SandboxOwnerOperatorTok;
                AlvysDeduction."Document Type" := AlvysDeduction."Document Type"::"Sales Invoice";
                AlvysDeduction."Posted Document No." := OpenPostedInvoiceNo();
                AlvysDeduction.Insert(true);
                exit(AlvysDeduction."Entry No.");
            end;
        end;
        Assert.Fail(StrSubstNo('The live probe deduction %1 was not returned by the deduction search.', DescriptionTail));
    end;

    /// <summary>
    /// Alvys names a part by adding " (part n)" to the description of what it split, and the
    /// description Business Central sends ends in a space, so the spacing is compared loosely.
    /// </summary>
    local procedure AssertProbeLeaf(DeductionEntryNo: Integer; PartSuffix: Text; StatementNo: Integer; StatementDate: Date)
    var
        Split, Leaf : Record "BAASI Alvys Deduction";
        Found: Boolean;
    begin
        Split.Get(DeductionEntryNo);
        Leaf.SetRange("Split From Entry No.", DeductionEntryNo);
        if Leaf.FindSet() then
            repeat
                Found := DelChr(Leaf.Description, '=', ' ') = DelChr(Split.Description + PartSuffix, '=', ' ');
                if not Found then
                    if Leaf.Next() = 0 then
                        break;
            until Found;
        Assert.IsTrue(Found, StrSubstNo('Part %1 %2 should be logged.', Split.Description, PartSuffix));
        Assert.AreEqual(StatementNo, Leaf."Statement No.", StrSubstNo('%1 should be linked to statement %2.', Leaf.Description, StatementNo));
        Assert.AreEqual(StatementDate, Leaf."Statement Date", StrSubstNo('%1 should take the date of statement %2.', Leaf.Description, StatementNo));
    end;

    local procedure PostOnStatementDate(InvoiceNo: Code[20]; StatementDate: Date; ExpectedPostingDate: Date)
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        CustLedgEntry: Record "Cust. Ledger Entry";
        Statements: JsonArray;
        WasAutoPost: Boolean;
    begin
        Initialize();
        RequireJournalSetup();
        ClearSettlementBatch();
        WasAutoPost := SetAutoPostDeductions(true);

        // [GIVEN] A settled deduction whose statement is dated as given
        SettledDeduction(InvoiceNo, AlvysDeduction);
        SetOwnerOperator(AlvysDeduction, OwnerOperatorTok);
        AddStatement(Statements, 990020, StatementDate, OwnerOperatorTok, AlvysDeduction.Description, AlvysDeduction.Amount);
        MatchOnly(AlvysDeduction, Statements);

        // [WHEN] It is applied, with the batch posted straight away the way a scheduled run does
        AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);

        // [THEN] It posted cleanly, on the date expected
        AlvysEntry.FindLast();
        Assert.AreEqual('', AlvysEntry."Error Message", StrSubstNo('A settlement dated %1 should post cleanly: %2', StatementDate, AlvysEntry."Error Message"));
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Settlement Posted", 'The settlement should have been posted.');
        CustLedgEntry.SetRange("Customer No.", BillToCustomerNo(InvoiceNo));
        CustLedgEntry.SetRange("Document Type", CustLedgEntry."Document Type"::Payment);
        Assert.IsTrue(CustLedgEntry.FindLast(), 'Posting the settlement should create a customer payment entry.');
        Assert.AreEqual(ExpectedPostingDate, CustLedgEntry."Posting Date", StrSubstNo('A settlement on a statement dated %1 should post on %2.', StatementDate, ExpectedPostingDate));

        SetAutoPostDeductions(WasAutoPost);
        CleanUpDeduction(AlvysDeduction.Id);
    end;

    /// <summary>
    /// A deduction logged against a posted invoice without raising it in Alvys, for tests that
    /// only read a search or statements built by the test and so never reach Alvys or the invoice.
    /// </summary>
    local procedure LoggedDeduction(Description: Text; Amount: Decimal; IsPaid: Boolean; var AlvysDeduction: Record "BAASI Alvys Deduction")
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
        AlvysDeduction.Description := CopyStr(Description, 1, MaxStrLen(AlvysDeduction.Description));
        AlvysDeduction.Amount := Amount;
        AlvysDeduction."Remaining Amount" := Amount;
        AlvysDeduction.Date := WorkDate();
        AlvysDeduction."Is Paid" := IsPaid;
        AlvysDeduction."Owner Operator Id" := OwnerOperatorTok;
        AlvysDeduction."Document Type" := AlvysDeduction."Document Type"::"Sales Invoice";
        AlvysDeduction."Posted Document No." := LoggedInvoiceNoTok;
        AlvysDeduction.Insert(true);
    end;

    local procedure MatchOnly(var AlvysDeduction: Record "BAASI Alvys Deduction"; var Statements: JsonArray)
    var
        Deductions: Record "BAASI Alvys Deduction";
    begin
        Deductions.SetRange("Entry No.", AlvysDeduction."Entry No.");
        AlvysSettlementPoll.MatchStatements(Deductions, Statements);
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
    end;

    local procedure SetOwnerOperator(var AlvysDeduction: Record "BAASI Alvys Deduction"; OwnerOperatorId: Text)
    begin
        AlvysDeduction."Owner Operator Id" := CopyStr(OwnerOperatorId, 1, MaxStrLen(AlvysDeduction."Owner Operator Id"));
        AlvysDeduction.Modify(true);
    end;

    local procedure AssertLinked(var AlvysDeduction: Record "BAASI Alvys Deduction"; LeafId: Text; ParentPartId: Text; StatementNo: Integer; StatementDate: Date)
    var
        Parent, Leaf : Record "BAASI Alvys Deduction";
    begin
        if ParentPartId = '' then
            FindSplitPart(AlvysDeduction, LeafId, Leaf)
        else begin
            FindSplitPart(AlvysDeduction, ParentPartId, Parent);
            FindSplitPart(Parent, LeafId, Leaf);
        end;
        Assert.AreEqual(StatementNo, Leaf."Statement No.", StrSubstNo('%1 should be linked to statement %2.', Leaf.Description, StatementNo));
        Assert.AreEqual(StatementDate, Leaf."Statement Date", StrSubstNo('%1 should take the date of statement %2.', Leaf.Description, StatementNo));
    end;

    /// <summary>
    /// A part of a split in the shape deductions/search returns it, with the description and owner
    /// operator a statement is matched on.
    /// </summary>
    local procedure AddPartItem(var Items: JsonArray; Id: Text; GroupId: Text; Amount: Decimal; IsPaid: Boolean; Description: Text)
    var
        ItemObj, AmountObj : JsonObject;
    begin
        AmountObj.Add('Amount', Amount);
        AmountObj.Add('Currency', 840);
        ItemObj.Add('Id', Id);
        ItemObj.Add('Type', 'Deduction');
        ItemObj.Add('GroupId', GroupId);
        ItemObj.Add('Description', Description);
        ItemObj.Add('OwnerOperatorId', OwnerOperatorTok);
        ItemObj.Add('Amount', AmountObj);
        ItemObj.Add('IsPaid', IsPaid);
        Items.Add(ItemObj);
    end;

    /// <summary>
    /// A statement in the shape driver-settlement-statements/search returns it, with one deduction
    /// line. Alvys has no API to generate a statement, so they are simulated here.
    /// </summary>
    local procedure AddStatement(var Statements: JsonArray; Number: Integer; StatementDate: Date; DriverId: Text; Description: Text; Amount: Decimal)
    var
        StatementObj, DriverObj, LineObj : JsonObject;
        LineItems, SubLines : JsonArray;
    begin
        DriverObj.Add('Id', DriverId);
        DriverObj.Add('Type', 'OWNER_OPERATOR');
        LineObj.Add('Category', 'Deduction');
        LineObj.Add('Title', 'Owner Operator Invoice - Deduction');
        LineObj.Add('SubLines', SubLines);
        LineItems.Add(LineObj);
        StatementObj.Add('Number', Number);
        StatementObj.Add('Status', 'Processed');
        StatementObj.Add('StatementDate', Format(StatementDate, 0, 9));
        StatementObj.Add('Driver', DriverObj);
        StatementObj.Add('LineItems', LineItems);
        Statements.Add(StatementObj);
        AddStatementLine(Statements, Number, Description, Amount);
    end;

    local procedure AddStatementLine(var Statements: JsonArray; Number: Integer; Description: Text; Amount: Decimal)
    var
        StatementObj, LineObj, SubLineObj, AmountObj : JsonObject;
        StatementTkn, JsonTkn : JsonToken;
    begin
        AmountObj.Add('Amount', Amount);
        AmountObj.Add('Currency', 840);
        SubLineObj.Add('Description', Description);
        SubLineObj.Add('Quantity', '1');
        SubLineObj.Add('Amount', AmountObj);
        foreach StatementTkn in Statements do begin
            StatementObj := StatementTkn.AsObject();
            if JsonMgt.GetJsonValueAsInteger(StatementObj, 'Number') = Number then begin
                StatementObj.Get('LineItems', JsonTkn);
                JsonTkn.AsArray().Get(0, JsonTkn);
                LineObj := JsonTkn.AsObject();
                LineObj.Get('SubLines', JsonTkn);
                JsonTkn.AsArray().Add(SubLineObj);
                exit;
            end;
        end;
        Assert.Fail(StrSubstNo('No statement %1 to add a line to.', Number));
    end;

    /// <summary>
    /// Applies the parts of a four-deep chain one at a time, checking after each what is left to
    /// apply on the part itself, on every part it was split out of, and on the deduction Business
    /// Central raised. The parts are all -0.25 of a -1.25 deduction, so the deduction comes down a
    /// quarter at a time and each level comes down with whichever of its own parts was paid.
    /// </summary>
    local procedure ApplyLeavesInTurn(DeductionEntryNo: Integer; var LeafIds: List of [Text]; var SplitEntryNos: List of [Integer])
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        Leaf: Record "BAASI Alvys Deduction";
        SplitPart: Record "BAASI Alvys Deduction";
        LeafId: Text;
        Applied, Level : Integer;
    begin
        for Applied := 1 to LeafIds.Count() do begin
            LeafId := LeafIds.Get(Applied);
            FindDeduction(LeafId, Leaf);
            Assert.AreEqual(-0.25, Leaf."Remaining Amount", StrSubstNo('Part %1 should have its whole amount left to apply before it is applied.', Applied));
            AlvysSettlementPoll.ApplySettledDeduction(Leaf);

            FindDeduction(LeafId, Leaf);
            Assert.AreEqual(0, Leaf."Remaining Amount", StrSubstNo('Part %1 should have nothing left to apply once it is applied.', Applied));

            for Level := 1 to SplitEntryNos.Count() do begin
                SplitPart.Get(SplitEntryNos.Get(Level));
                Assert.AreEqual(ExpectedSplitRemaining(Level, Applied, LeafIds.Count()), SplitPart."Remaining Amount",
                    StrSubstNo('With %1 of the %2 parts applied, the part split at level %3 should have this much left to apply.', Applied, LeafIds.Count(), Level));
            end;

            AlvysDeduction.Get(DeductionEntryNo);
            Assert.AreEqual(-0.25 * (LeafIds.Count() - Applied), AlvysDeduction."Remaining Amount",
                StrSubstNo('With %1 of the %2 parts applied, the deduction should have the rest left to apply.', Applied, LeafIds.Count()));
            Assert.AreEqual(Applied = LeafIds.Count(), AlvysDeduction."Settlement Applied",
                StrSubstNo('The deduction should be marked applied only once all %1 parts are.', LeafIds.Count()));
        end;
    end;

    /// <summary>
    /// What the part split at the given level still has to apply. Each split left one part behind
    /// and carried the rest into the next one, so the level holds the parts below it: the ones the
    /// splits after it left, plus the last split's own remainder. They are applied in the order they
    /// were split off, so the first Level of them are not under this level at all.
    /// </summary>
    local procedure ExpectedSplitRemaining(Level: Integer; Applied: Integer; LeafCount: Integer): Decimal
    var
        PartsBelow, PartsApplied : Integer;
    begin
        PartsBelow := LeafCount - Level;
        PartsApplied := Applied - Level;
        if PartsApplied < 0 then
            PartsApplied := 0;
        exit(-0.25 * (PartsBelow - PartsApplied));
    end;

    /// <summary>
    /// How many deductions of one group the poll would still apply, so a run can say it left
    /// nothing behind.
    /// </summary>
    local procedure SettledUnappliedCount(GroupId: Text): Integer
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
    begin
        AlvysDeduction.SetRange("Group Id", CopyStr(GroupId, 1, MaxStrLen(AlvysDeduction."Group Id")));
        AlvysDeduction.SetRange("Is Paid", true);
        AlvysDeduction.SetRange("Settlement Applied", false);
        AlvysDeduction.SetRange("Split in Alvys", false);
        AlvysDeduction.SetFilter("Posted Document No.", '<>%1', '');
        exit(AlvysDeduction.Count());
    end;

    /// <summary>
    /// Applies every deduction of one group the poll would apply, the way a scheduled run reaches
    /// them: paid, not applied yet, and not one Alvys split into parts of its own. Scoped to the
    /// group so a run picks up its own chain only -- the company holds deductions from earlier runs
    /// that are waiting on invoices that no longer exist.
    /// </summary>
    local procedure ApplyEverythingSettled(GroupId: Text)
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        EntryNos: List of [Integer];
        EntryNo: Integer;
    begin
        AlvysDeduction.SetRange("Group Id", CopyStr(GroupId, 1, MaxStrLen(AlvysDeduction."Group Id")));
        AlvysDeduction.SetRange("Is Paid", true);
        AlvysDeduction.SetRange("Settlement Applied", false);
        AlvysDeduction.SetRange("Split in Alvys", false);
        AlvysDeduction.SetFilter("Posted Document No.", '<>%1', '');
        if AlvysDeduction.FindSet() then
            repeat
                EntryNos.Add(AlvysDeduction."Entry No.");
            until AlvysDeduction.Next() = 0;

        foreach EntryNo in EntryNos do begin
            AlvysDeduction.Get(EntryNo);
            AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);
        end;
    end;

    /// <summary>
    /// Checks the line the settlement wrote for one deduction: a customer payment for the settled
    /// amount, applied to the invoice the deduction was raised against and balanced against the
    /// account the setup names.
    /// </summary>
    local procedure AssertSettlementLine(DeductionId: Text; ExpectedAmount: Decimal; InvoiceNo: Code[20]; CustomerNo: Code[20])
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        GenJnlLine: Record "Gen. Journal Line";
    begin
        AlvysSetup.Get();
        GenJnlLine.SetRange("BAASI Alvys Deduction Id", CopyStr(DeductionId, 1, MaxStrLen(GenJnlLine."BAASI Alvys Deduction Id")));
        Assert.AreEqual(1, GenJnlLine.Count(), StrSubstNo('Deduction %1 should have written a single journal line.', DeductionId));
        GenJnlLine.FindFirst();
        Assert.AreEqual(AlvysSetup."Payment Journal Template", GenJnlLine."Journal Template Name", 'The line should be in the journal the setup names.');
        Assert.AreEqual(AlvysSetup."Payment Journal Batch", GenJnlLine."Journal Batch Name", 'The line should be in the batch the setup names.');
        Assert.AreEqual(GenJnlLine."Document Type"::Payment, GenJnlLine."Document Type", 'A settlement should be written as a payment.');
        Assert.AreEqual(GenJnlLine."Account Type"::Customer, GenJnlLine."Account Type", 'A settlement should be written against the customer.');
        Assert.AreEqual(CustomerNo, GenJnlLine."Account No.", 'The line should name the customer the invoice was billed to.');
        Assert.AreEqual(GenJnlLine."Bal. Account Type"::"G/L Account", GenJnlLine."Bal. Account Type", 'The balancing side should be a G/L account.');
        Assert.AreEqual(AlvysSetup."Bal. Account No.", GenJnlLine."Bal. Account No.", 'The balancing account should be the one the setup names.');
        Assert.AreEqual(ExpectedAmount, GenJnlLine.Amount, StrSubstNo('The line for deduction %1 should carry its own amount.', DeductionId));
        Assert.AreEqual(GenJnlLine."Applies-to Doc. Type"::Invoice, GenJnlLine."Applies-to Doc. Type", 'The payment should be applied to an invoice.');
        Assert.AreEqual(InvoiceNo, GenJnlLine."Applies-to Doc. No.", 'The payment should be applied to the invoice the deduction was raised against.');
        Assert.AreEqual(WorkDate(), GenJnlLine."Posting Date", 'A settlement posts under the work date of the run that found it.');
        Assert.AreNotEqual('', GenJnlLine."Document No.", 'The line should have taken a document number from the batch.');
    end;

    local procedure AssertNoSettlementLine(DeductionId: Text; What: Text)
    var
        GenJnlLine: Record "Gen. Journal Line";
    begin
        GenJnlLine.SetRange("BAASI Alvys Deduction Id", CopyStr(DeductionId, 1, MaxStrLen(GenJnlLine."BAASI Alvys Deduction Id")));
        Assert.IsTrue(GenJnlLine.IsEmpty(), StrSubstNo('No journal line should be written for %1.', What));
    end;

    local procedure AssertApplied(EntryNo: Integer; What: Text)
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
    begin
        AlvysDeduction.Get(EntryNo);
        Assert.IsTrue(AlvysDeduction."Is Paid", StrSubstNo('%1 should be marked paid.', What));
        Assert.IsTrue(AlvysDeduction."Settlement Applied", StrSubstNo('%1 should be marked applied.', What));
        Assert.AreNotEqual(0DT, AlvysDeduction."Settlement Applied At", StrSubstNo('%1 should record when it was applied.', What));
        Assert.AreEqual(0, AlvysDeduction."Remaining Amount", StrSubstNo('%1 should have nothing remaining.', What));
    end;

    local procedure AssertPosted(EntryNo: Integer; What: Text)
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
    begin
        AssertApplied(EntryNo, What);
        AlvysDeduction.Get(EntryNo);
        Assert.IsTrue(AlvysDeduction."Settlement Posted", StrSubstNo('%1 should be marked posted.', What));
        Assert.AreNotEqual(0DT, AlvysDeduction."Posted DateTime", StrSubstNo('%1 should record when it was posted.', What));
    end;

    local procedure SettlementLineCount(): Integer
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        GenJnlLine: Record "Gen. Journal Line";
    begin
        AlvysSetup.Get();
        GenJnlLine.SetRange("Journal Template Name", AlvysSetup."Payment Journal Template");
        GenJnlLine.SetRange("Journal Batch Name", AlvysSetup."Payment Journal Batch");
        exit(GenJnlLine.Count());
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

    local procedure LastCustLedgerEntryNo(): Integer
    var
        CustLedgEntry: Record "Cust. Ledger Entry";
    begin
        if CustLedgEntry.FindLast() then
            exit(CustLedgEntry."Entry No.");
        exit(0);
    end;

    /// <summary>
    /// What the payments posted since the watermark come to, and how many there were, so a run can
    /// tell its own postings from whatever the company already had.
    /// </summary>
    local procedure PostedPaymentTotal(CustomerNo: Code[20]; AfterEntryNo: Integer; var PaymentCount: Integer) Total: Decimal
    var
        CustLedgEntry: Record "Cust. Ledger Entry";
    begin
        CustLedgEntry.SetRange("Customer No.", CustomerNo);
        CustLedgEntry.SetRange("Document Type", CustLedgEntry."Document Type"::Payment);
        CustLedgEntry.SetFilter("Entry No.", '>%1', AfterEntryNo);
        if CustLedgEntry.FindSet() then
            repeat
                CustLedgEntry.CalcFields(Amount);
                Total += CustLedgEntry.Amount;
                PaymentCount += 1;
            until CustLedgEntry.Next() = 0;
    end;

    /// <summary>
    /// The leaves earlier splits left behind. A search returns everything Alvys still holds, so a
    /// part that was not touched by the latest split has to keep coming back with it.
    /// </summary>
    /// <summary>
    /// A deduction Id in the shape Alvys issues them: lower case, no braces. AL formats a GUID
    /// upper case and braced, which no Alvys Id ever looks like, and a fixture built that way hid a
    /// real bug -- the lookup that stops a part being logged twice upper-cases the Id it searches
    /// for, a record filter here is case-sensitive, and an already upper-case fixture Id matched
    /// where a real one could not.
    /// </summary>
    local procedure AlvysStyleId(): Text
    begin
        exit(LowerCase(DelChr(Format(CreateGuid()), '=', '{}')));
    end;

    /// <summary>
    /// How many deductions are logged under one Alvys Id. Always one: a part logged a second time
    /// is applied a second time, and the invoice is paid down twice for one settlement.
    /// </summary>
    local procedure DeductionRowCount(DeductionId: Text): Integer
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
    begin
        AlvysDeduction.SetFilter(Id, '@' + CopyStr(DeductionId, 1, MaxStrLen(AlvysDeduction.Id)));
        exit(AlvysDeduction.Count());
    end;

    /// <summary>
    /// Several open posted invoices, so a test can raise a deduction per invoice and check that a
    /// split on one is kept away from the others.
    /// </summary>
    local procedure OpenPostedInvoiceNos(Wanted: Integer) InvoiceNos: List of [Code[20]]
    var
        CustLedgEntry: Record "Cust. Ledger Entry";
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        CustLedgEntry.SetRange("Document Type", CustLedgEntry."Document Type"::Invoice);
        CustLedgEntry.SetRange(Open, true);
        if CustLedgEntry.FindSet() then
            repeat
                if SalesInvHeader.Get(CustLedgEntry."Document No.") then
                    if PaymentDimensionsWouldPost(SalesInvHeader) then
                        if not InvoiceNos.Contains(SalesInvHeader."No.") then begin
                            InvoiceNos.Add(SalesInvHeader."No.");
                            if InvoiceNos.Count() = Wanted then
                                exit;
                        end;
            until CustLedgEntry.Next() = 0;
        Assert.Fail(StrSubstNo('The company needs %1 open posted sales invoices whose dimensions satisfy both the customer and the settlement balancing account; %2 were found.', Wanted, InvoiceNos.Count()));
    end;

    local procedure AddOpenLeaves(var Items: JsonArray; GroupId: Text; var LeafIds: List of [Text]; ExceptLeafId: Text)
    var
        LeafId: Text;
    begin
        foreach LeafId in LeafIds do
            if LeafId <> ExceptLeafId then
                AddSearchItem(Items, LeafId, GroupId, -0.25, false);
    end;

    local procedure FindDeduction(DeductionId: Text; var AlvysDeduction: Record "BAASI Alvys Deduction")
    begin
        AlvysDeduction.Reset();
        AlvysDeduction.SetRange(Id, CopyStr(DeductionId, 1, MaxStrLen(AlvysDeduction.Id)));
        Assert.IsTrue(AlvysDeduction.FindFirst(), StrSubstNo('Deduction %1 should be logged.', DeductionId));
        AlvysDeduction.SetRange(Id);
    end;

    /// <summary>
    /// Creates a real deduction in Alvys against the posted invoice given and leaves it unpaid.
    /// </summary>
    local procedure UnpaidDeduction(PostedDocumentNo: Code[20]; var AlvysDeduction: Record "BAASI Alvys Deduction")
    var
        DeductionID: Text;
    begin
        DeductionID := AlvysSalesMgt.CreateDeductionForTruck(
            'TR2516627931370728085', '1', WorkDate(), -1.25, 'Test', 'BC test app - split settlement',
            Enum::"Sales Document Type"::Invoice, PostedDocumentNo, PostedDocumentNo, false);

        AlvysDeduction.SetRange(Id, CopyStr(DeductionID, 1, MaxStrLen(AlvysDeduction.Id)));
        Assert.IsTrue(AlvysDeduction.FindLast(), 'The created deduction should be logged in the Alvys Deduction table.');
        AlvysDeduction.SetRange(Id);
    end;

    /// <summary>
    /// An item in the shape deductions/search returns it. Alvys has no API to split or settle a
    /// deduction, so the parts of a split are simulated here.
    /// </summary>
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

    local procedure SplitPartCount(var SplitDeduction: Record "BAASI Alvys Deduction"): Integer
    var
        SplitPart: Record "BAASI Alvys Deduction";
    begin
        SplitPart.SetRange("Split From Entry No.", SplitDeduction."Entry No.");
        exit(SplitPart.Count());
    end;

    local procedure FindSplitPart(var SplitDeduction: Record "BAASI Alvys Deduction"; PartId: Text; var SplitPart: Record "BAASI Alvys Deduction")
    begin
        SplitPart.Reset();
        SplitPart.SetRange("Split From Entry No.", SplitDeduction."Entry No.");
        SplitPart.SetRange(Id, CopyStr(PartId, 1, MaxStrLen(SplitPart.Id)));
        Assert.IsTrue(SplitPart.FindFirst(), StrSubstNo('Part %1 should be logged against deduction %2.', PartId, SplitDeduction."Entry No."));
        SplitPart.SetRange(Id);
        SplitPart.SetRange("Split From Entry No.");
    end;

    local procedure SplitPartIsPaid(var SplitDeduction: Record "BAASI Alvys Deduction"; PartId: Text): Boolean
    var
        SplitPart: Record "BAASI Alvys Deduction";
    begin
        FindSplitPart(SplitDeduction, PartId, SplitPart);
        exit(SplitPart."Is Paid");
    end;

    local procedure LastPaymentAmount(InvoiceNo: Code[20]): Decimal
    var
        CustLedgEntry: Record "Cust. Ledger Entry";
    begin
        CustLedgEntry.SetRange("Customer No.", BillToCustomerNo(InvoiceNo));
        CustLedgEntry.SetRange("Document Type", CustLedgEntry."Document Type"::Payment);
        Assert.IsTrue(CustLedgEntry.FindLast(), 'Posting the settlement should create a customer payment entry.');
        CustLedgEntry.CalcFields(Amount);
        exit(CustLedgEntry.Amount);
    end;


    /// <summary>
    /// Creates a real deduction in Alvys against the posted invoice given, and marks the logged
    /// record settled. Alvys has no way to set IsPaid from the outside -- it is turned over by its
    /// own settlement processing -- so the deduction is real and the settlement is the one thing
    /// simulated.
    /// </summary>
    local procedure SettledDeduction(PostedDocumentNo: Code[20]; var AlvysDeduction: Record "BAASI Alvys Deduction")
    var
        DeductionID: Text;
    begin
        DeductionID := AlvysSalesMgt.CreateDeductionForTruck(
            'TR2516627931370728085', '1', WorkDate(), -1.25, 'Test', 'BC test app - settlement',
            Enum::"Sales Document Type"::Invoice, PostedDocumentNo, PostedDocumentNo, false);

        AlvysDeduction.SetRange(Id, CopyStr(DeductionID, 1, MaxStrLen(AlvysDeduction.Id)));
        Assert.IsTrue(AlvysDeduction.FindLast(), 'The created deduction should be logged in the Alvys Deduction table.');
        AlvysDeduction.SetRange(Id);
        AlvysDeduction."Is Paid" := true;
        AlvysDeduction.Modify(true);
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
    /// Posts the settlement batch when the setup has not already posted it, so the leg is covered
    /// whichever way auto-posting is configured. Codeunit.Run rolls its own work back on failure, so
    /// the line written above is committed first; test isolation still rolls the run back after.
    /// </summary>
    local procedure PostSettlementBatch()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        GenJnlLine: Record "Gen. Journal Line";
    begin
        AlvysSetup.Get();
        if AlvysSetup."Auto-Post Deductions" then
            exit;

        GenJnlLine.SetRange("Journal Template Name", AlvysSetup."Payment Journal Template");
        GenJnlLine.SetRange("Journal Batch Name", AlvysSetup."Payment Journal Batch");
        Assert.IsTrue(GenJnlLine.FindLast(), 'The settlement should have been written to the payment journal.');
        Commit();
        Assert.IsTrue(Codeunit.Run(Codeunit::"Gen. Jnl.-Post Batch", GenJnlLine), StrSubstNo('Posting the settlement batch should succeed: %1', GetLastErrorText()));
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
        Assert.Fail('The company needs a closed posted sales invoice for the closed invoice test.');
    end;

    /// <summary>
    /// An open posted sales invoice the settlement can actually be posted against: open, so there is
    /// a receivable to pay down, and carrying every dimension the balancing account insists on, so
    /// the payment side posts. The payment line takes its dimensions from the invoice, so an invoice
    /// that does not carry them cannot produce a postable line however the journal is configured.
    /// </summary>
    /// <summary>
    /// An open invoice whose own posting date is still inside the allowed posting range, for a test
    /// whose payment is posted on the invoice's date.
    /// </summary>
    local procedure OpenPostedInvoiceNoPostableOnItsOwnDate(): Code[20]
    var
        CustLedgEntry: Record "Cust. Ledger Entry";
        SalesInvHeader: Record "Sales Invoice Header";
        UserSetupMgt: Codeunit "User Setup Management";
    begin
        CustLedgEntry.SetRange("Document Type", CustLedgEntry."Document Type"::Invoice);
        CustLedgEntry.SetRange(Open, true);
        if CustLedgEntry.FindSet() then
            repeat
                if SalesInvHeader.Get(CustLedgEntry."Document No.") then
                    if UserSetupMgt.IsPostingDateValid(SalesInvHeader."Posting Date") then
                        if PaymentDimensionsWouldPost(SalesInvHeader) then
                            exit(SalesInvHeader."No.");
            until CustLedgEntry.Next() = 0;
        Assert.Fail('The company needs an open posted sales invoice dated inside the allowed posting range whose dimensions satisfy both the customer and the settlement balancing account.');
    end;

    local procedure OpenPostedInvoiceNo(): Code[20]
    var
        CustLedgEntry: Record "Cust. Ledger Entry";
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        CustLedgEntry.SetRange("Document Type", CustLedgEntry."Document Type"::Invoice);
        CustLedgEntry.SetRange(Open, true);
        if CustLedgEntry.FindSet() then
            repeat
                if SalesInvHeader.Get(CustLedgEntry."Document No.") then
                    if PaymentDimensionsWouldPost(SalesInvHeader) then
                        exit(SalesInvHeader."No.");
            until CustLedgEntry.Next() = 0;
        Assert.Fail('The company needs an open posted sales invoice whose dimensions satisfy both the customer and the settlement balancing account, for the settlement posting tests.');
    end;

    /// <summary>
    /// Whether a payment dimensioned from this invoice would clear posting. The check is the
    /// platform's own -- the one that raises the dimension error when the batch posts -- run against
    /// the two accounts the settlement line touches, so the invoice is chosen by what will actually
    /// post rather than by a guess at which dimension the company makes mandatory.
    /// </summary>
    local procedure PaymentDimensionsWouldPost(var SalesInvHeader: Record "Sales Invoice Header"): Boolean
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        DimMgt: Codeunit DimensionManagement;
        TableID: array[10] of Integer;
        AccountNo: array[10] of Code[20];
    begin
        AlvysSetup.Get();
        TableID[1] := Database::Customer;
        AccountNo[1] := SalesInvHeader."Bill-to Customer No.";
        TableID[2] := Database::"G/L Account";
        AccountNo[2] := AlvysSetup."Bal. Account No.";
        // The receivables account the customer side lands on is checked too. It is not named on the
        // line, so the platform check above never sees it, but posting still refuses a payment whose
        // dimensions it is not happy with.
        TableID[3] := Database::"G/L Account";
        AccountNo[3] := ReceivablesAccountNo(SalesInvHeader."Bill-to Customer No.");
        exit(DimMgt.CheckDimValuePosting(TableID, AccountNo, SalesInvHeader."Dimension Set ID"));
    end;

    local procedure ReceivablesAccountNo(CustomerNo: Code[20]): Code[20]
    var
        Customer: Record Customer;
        CustPostingGroup: Record "Customer Posting Group";
    begin
        if not Customer.Get(CustomerNo) then
            exit('');
        if not CustPostingGroup.Get(Customer."Customer Posting Group") then
            exit('');
        exit(CustPostingGroup."Receivables Account");
    end;

    local procedure InvoiceRemainingAmount(InvoiceNo: Code[20]): Decimal
    var
        CustLedgEntry: Record "Cust. Ledger Entry";
    begin
        CustLedgEntry.SetRange("Document Type", CustLedgEntry."Document Type"::Invoice);
        CustLedgEntry.SetRange("Document No.", InvoiceNo);
        Assert.IsTrue(CustLedgEntry.FindLast(), StrSubstNo('Invoice %1 should have a customer ledger entry.', InvoiceNo));
        CustLedgEntry.CalcFields("Remaining Amount");
        exit(CustLedgEntry."Remaining Amount");
    end;

    local procedure BillToCustomerNo(InvoiceNo: Code[20]): Code[20]
    var
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        SalesInvHeader.Get(InvoiceNo);
        exit(SalesInvHeader."Bill-to Customer No.");
    end;

    /// <summary>
    /// Deletes a deduction the run created, so test runs do not accumulate them in the Alvys tenant.
    /// A keep-data run skips the clean-up along with the rollback, so the deduction survives for
    /// inspection alongside the Business Central documents.
    /// </summary>
    // Try functions stand in for asserterror, which is a test-codeunit statement: they let the tests
    // check an error the same way in the production build, where these are ordinary codeunits.
    [TryFunction]
    local procedure TryGetTruckID(TruckNumber: Text)
    begin
        AlvysSalesMgt.GetTruckID(TruckNumber);
    end;

    [TryFunction]
    local procedure TryCreateDeductionForInvoice(var SalesHeader: Record "Sales Header"; var SalesInvHeader: Record "Sales Invoice Header"; Amount: Decimal; Description: Text)
    begin
        AlvysSalesMgt.CreateDeductionForTruck(SalesHeader, SalesInvHeader, WorkDate(), Amount, 'Test', Description, false);
    end;

    [TryFunction]
    local procedure TryCreateDeductionForTruck(TruckID: Text; TruckNumber: Text[50]; Amount: Decimal; Description: Text)
    begin
        AlvysSalesMgt.CreateDeductionForTruck(TruckID, TruckNumber, WorkDate(), Amount, 'Test', Description);
    end;

    [TryFunction]
    local procedure TryMapDocumentType(DocType: Enum "Sales Document Type")
    begin
        AlvysSalesMgt.MapDocumentType(DocType);
    end;

    [TryFunction]
    local procedure TryGetDeduction(DeductionID: Text)
    begin
        AlvysSalesMgt.GetDeduction(DeductionID);
    end;

    [TryFunction]
    local procedure TrySearchDeductions(StartDate: Date; EndDate: Date)
    begin
        AlvysSalesMgt.SearchDeductions(StartDate, EndDate, true, 0, 100);
    end;

    local procedure AssertMissingInvoiceError(PostedInvoiceNo: Code[20])
    begin
        Assert.ExpectedError(StrSubstNo('Posted sales invoice %1', PostedInvoiceNo));
        Assert.IsTrue(GetLastErrorText().Contains('no longer exists'), 'The error should say the invoice no longer exists.');
    end;

    local procedure CleanUpDeduction(DeductionID: Text)
    begin
        if TestMode.GetKeepData() then
            exit;
        if DeductionID = '' then
            exit;
        AlvysSalesMgt.DeleteDeduction(DeductionID);
    end;

    local procedure SearchReturnedDeduction(var ResponseObj: JsonObject; DeductionID: Text): Boolean
    var
        ItemObj: JsonObject;
        ItemsArray: JsonArray;
        JsonTkn: JsonToken;
    begin
        if not ResponseObj.Get('Items', JsonTkn) then
            exit(false);
        ItemsArray := JsonTkn.AsArray();
        foreach JsonTkn in ItemsArray do begin
            ItemObj := JsonTkn.AsObject();
            if UpperCase(JsonMgt.GetJsonValueAsText(ItemObj, 'Id')) = UpperCase(DeductionID) then
                exit(true);
        end;
        exit(false);
    end;

    local procedure AssertNoPaidDeductionsReturned(var ResponseObj: JsonObject)
    var
        ItemObj: JsonObject;
        ItemsArray: JsonArray;
        JsonTkn: JsonToken;
    begin
        if not ResponseObj.Get('Items', JsonTkn) then
            exit;
        ItemsArray := JsonTkn.AsArray();
        foreach JsonTkn in ItemsArray do begin
            ItemObj := JsonTkn.AsObject();
            Assert.IsFalse(JsonMgt.GetJsonValueAsBoolean(ItemObj, 'IsPaid'), 'A search that excludes paid deductions should not return one.');
        end;
    end;

    // /// <summary>
    // /// Settles a deduction the way the API page does when Alvys posts one, and hands back the entry
    // /// it created. The page's insert trigger is a single call to PrepareApplyDeductionEntry, so
    // /// going through the codeunit exercises the same matching, numbering and direction logic; the
    // /// OData plumbing around it cannot be reached from a test session.
    // ///
    // /// The remaining five parameters are the driver pay payload as described in the technical
    // /// scope. The field names are still Alvys' to confirm, so this is the shape the page has to
    // /// survive, not a contract.
    // /// </summary>
    // local procedure InsertInboundEntry(DeductionId: Text; var AlvysEntry: Record "BAASI Alvys Sales Entry")
    // begin
        // InsertInboundEntryWith(DeductionId, 'TR2516627931370728085', '1', -55.0, WorkDate(), AlvysEntry);
    // end;

    // /// <summary>
    // /// The same call with the payload fields the checks are about left open, for the tests that send
    // /// one of them blank. The description is not among them: it is optional either way.
    // /// </summary>
    // local procedure InsertInboundEntryWith(DeductionId: Text; TruckId: Text; TruckNumber: Text; Amount: Decimal; SettlementDate: Date; var AlvysEntry: Record "BAASI Alvys Sales Entry")
    // begin
        // InsertInboundEntryWith(DeductionId, TruckId, TruckNumber, Amount, SettlementDate, 'Settlement 12345', AlvysEntry);
    // end;

    // local procedure InsertInboundEntryWith(DeductionId: Text; TruckId: Text; TruckNumber: Text; Amount: Decimal; SettlementDate: Date; Description: Text; var AlvysEntry: Record "BAASI Alvys Sales Entry")
    // begin
        // AlvysEntry.Init();
        // AlvysSalesMgt.PrepareInboundSettlementEntry(AlvysEntry, DeductionId, TruckId, TruckNumber, Amount, SettlementDate, Description, 'POST', '');
        // AlvysEntry.Insert(true);
    // end;

    // /// <summary>
    // /// Logs a deduction against a posted sales invoice and hands back its Alvys Id, so the inbound
    // /// call has something to match on. Pass a blank document number for a deduction whose
    // /// originating document has not been posted yet. Nothing is sent to Alvys: these tests are
    // /// about how Business Central resolves an Id it has already recorded.
    // /// </summary>
    // local procedure LoggedDeductionId(PostedDocumentNo: Code[20]): Text
    // var
        // AlvysDeduction: Record "BAASI Alvys Deduction";
        // LastDeduction: Record "BAASI Alvys Deduction";
        // DeductionId: Text;
    // begin
        // DeductionId := DelChr(AlvysStyleId(), '=', '{}');
        // AlvysDeduction.Init();
        // if LastDeduction.FindLast() then
            // AlvysDeduction."Entry No." := LastDeduction."Entry No." + 1
        // else
            // AlvysDeduction."Entry No." := 1;
        // AlvysDeduction.Id := CopyStr(DeductionId, 1, MaxStrLen(AlvysDeduction.Id));
        // AlvysDeduction."Truck Id" := 'TR2516627931370728085';
        // AlvysDeduction."Truck Number" := '1';
        // AlvysDeduction.Amount := -55.0;
        // AlvysDeduction.Date := WorkDate();
        // AlvysDeduction."Document Type" := AlvysDeduction."Document Type"::"Sales Invoice";
        // AlvysDeduction."Posted Document No." := PostedDocumentNo;
        // AlvysDeduction.Insert(true);
        // exit(DeductionId);
    // end;

    // /// <summary>
    // /// A posted sales invoice in the company to hang a deduction off. Any one will do: these tests
    // /// check that the entry is pointed at the invoice the deduction names, not which invoice it is.
    // /// </summary>
    // local procedure PostedSalesInvoiceNo(): Code[20]
    // var
        // SalesInvHeader: Record "Sales Invoice Header";
    // begin
        // Assert.IsTrue(SalesInvHeader.FindLast(), 'The company needs at least one posted sales invoice for the inbound tests to match against.');
        // exit(SalesInvHeader."No.");
    // end;

    /// <summary>
    /// Checks that the environment carries the endpoint and credentials the integration needs, and
    /// clears any cached token so each test starts from a fresh authentication. The credentials are
    /// deliberately read from the setup record rather than written here, to keep the Alvys client
    /// secret out of source control.
    /// </summary>
    local procedure Initialize()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
    begin
        AlvysSetup.Get();
        AlvysSetup.TestField("Integration URL");
        AlvysSetup.TestField("Client ID");
        AlvysSetup.TestField("Client Secret");
        AlvysSalesMgt.GetTruckDimensionCode();
        AlvysSetup.SetAccessToken('');
        AlvysSetup."Access Token Expiry Date" := 0DT;
        AlvysSetup.Modify();

        Clear(AlvysSalesMgt);
    end;

    // /// <summary>
    // /// The journal a settled deduction is written to is company configuration, not something a test
    // /// may seed. Only the tests that expect a settlement to go through need it, so the requirement
    // /// is stated where it applies rather than in Initialize, which would fail the outbound tests for
    // /// a setting they never touch.
    // ///
    // /// These tests are about the matching: that a payload Alvys sent is resolved to the right posted
    // /// invoice and left with nothing to refuse it on. They deliberately do not post. Posting is a
    // /// question about a real document -- whether the invoice, its customer's receivable and the
    // /// balancing account agree on their dimensions -- and the deduction it needs has to have been
    // /// raised from that invoice, not stapled to whichever invoice happens to be last in the company.
    // /// Codeunit "BAASIT Fleetrock E2E Tests" owns that leg, on the invoice its own run posted.
    // ///
    // /// So auto-posting is required to be off rather than merely assumed to be: with it on, these
    // /// tests fail on a company setting rather than on anything they are testing.
    // /// </summary>
    // local procedure RequirePaymentJournalSetup()
    // var
        // AlvysSetup: Record "BAASI Alvys Sales Setup";
    // begin
        // AlvysSetup.Get();
        // AlvysSetup.TestField("Payment Journal Template");
        // AlvysSetup.TestField("Payment Journal Batch");
        // AlvysSetup.TestField("Bal. Account No.");
        // AlvysSetup.TestField("Auto-Post Deductions", false);
    // end;

    /// <summary>
    /// The same journal requirement without the auto-posting one. The settlement tests post the
    /// batch themselves when the setup has not already done it, so they hold either way round and
    /// have no reason to be skipped for the setting.
    /// </summary>
    local procedure RequireJournalSetup()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
    begin
        AlvysSetup.Get();
        AlvysSetup.TestField("Payment Journal Template");
        AlvysSetup.TestField("Payment Journal Batch");
        AlvysSetup.TestField("Bal. Account No.");
    end;

    /// <summary>
    /// Builds a dimension set holding the tractor code dimension set up for the integration, so a
    /// document can be pointed at a truck without a posted document existing. The dimension value is
    /// created if the company does not already have one; test isolation rolls it back afterwards.
    /// </summary>
    local procedure TractorCodeDimensionSetID(TractorCode: Code[20]): Integer
    begin
        exit(AddTractorCode(0, TractorCode));
    end;

    local procedure AddTractorCode(DimSetID: Integer; TractorCode: Code[20]): Integer
    var
        DimValue: Record "Dimension Value";
        TempDimSetEntry: Record "Dimension Set Entry" temporary;
        DimMgt: Codeunit DimensionManagement;
        TruckDimensionCode: Code[20];
    begin
        TruckDimensionCode := AlvysSalesMgt.GetTruckDimensionCode();
        if not DimValue.Get(TruckDimensionCode, TractorCode) then begin
            DimValue.Init();
            DimValue.Validate("Dimension Code", TruckDimensionCode);
            DimValue.Validate(Code, TractorCode);
            DimValue.Insert(true);
        end;

        DimMgt.GetDimensionSet(TempDimSetEntry, DimSetID);
        if TempDimSetEntry.Get(DimSetID, DimValue."Dimension Code") then
            TempDimSetEntry.Delete();
        TempDimSetEntry.Init();
        TempDimSetEntry."Dimension Set ID" := DimSetID;
        TempDimSetEntry."Dimension Code" := DimValue."Dimension Code";
        TempDimSetEntry."Dimension Value Code" := DimValue.Code;
        TempDimSetEntry."Dimension Value ID" := DimValue."Dimension Value ID";
        TempDimSetEntry.Insert();
        exit(DimMgt.GetDimensionSetID(TempDimSetEntry));
    end;

    /// <summary>
    /// A sales invoice entered by hand for the Fleetrock test customer, on the given truck. A
    /// non-blank RepairOrderNo makes it look as if the Fleetrock import had created it.
    /// </summary>
    local procedure CreateTruckInvoice(TractorCode: Code[20]; RepairOrderNo: Code[20]): Code[20]
    var
        Customer: Record Customer;
        FleetrockSetup: Record "FRI Fleetrock Setup";
        ImportedInvHeader: Record "Sales Invoice Header";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        DimMgt: Codeunit DimensionManagement;
        EntityCode: Code[20];
    begin
        Customer.SetRange("FRI Fleetrock Source No.", 'Double Diamond - Test');
        Assert.IsTrue(Customer.FindFirst(), 'A customer mapped to the Fleetrock test customer account should exist.');
        FleetrockSetup.Get();
        FleetrockSetup.TestField("Labor G/L Account No.");
        FleetrockSetup.TestField("Labor Tax Group Code");
        // MEM refuses lines without an entity; use the one the Fleetrock import puts on its invoices.
        ImportedInvHeader.SetFilter("FRI Fleetrock Repair Order No.", '<>%1', '');
        ImportedInvHeader.SetFilter("Shortcut Dimension 1 Code", '<>%1', '');
        Assert.IsTrue(ImportedInvHeader.FindLast(), 'A posted invoice imported from Fleetrock should exist to take the entity from.');
        EntityCode := ImportedInvHeader."Shortcut Dimension 1 Code";

        SalesHeader.Init();
        SalesHeader."Document Type" := SalesHeader."Document Type"::Invoice;
        SalesHeader.Insert(true);
        SalesHeader.Validate("Sell-to Customer No.", Customer."No.");
        SalesHeader.Validate("Shortcut Dimension 1 Code", EntityCode);
        // Not validated: validating the location rebuilds the dimensions and would drop the truck.
        // Another app in the sandbox refuses to post without one.
        SalesHeader."Location Code" := 'TEST';
        SalesHeader."FRI Fleetrock Repair Order No." := RepairOrderNo;
        SalesHeader."Dimension Set ID" := AddTractorCode(SalesHeader."Dimension Set ID", TractorCode);
        DimMgt.UpdateGlobalDimFromDimSetID(SalesHeader."Dimension Set ID", SalesHeader."Shortcut Dimension 1 Code", SalesHeader."Shortcut Dimension 2 Code");
        SalesHeader.Modify(true);

        SalesLine.Init();
        SalesLine."Document Type" := SalesHeader."Document Type";
        SalesLine."Document No." := SalesHeader."No.";
        SalesLine."Line No." := 10000;
        SalesLine.Validate(Type, SalesLine.Type::"G/L Account");
        SalesLine.Validate("No.", FleetrockSetup."Labor G/L Account No.");
        SalesLine.Validate(Quantity, 1);
        SalesLine.Validate("Unit Price", 1.25);
        SalesLine.Validate("Tax Group Code", FleetrockSetup."Labor Tax Group Code");
        SalesLine.Validate("Shortcut Dimension 1 Code", EntityCode);
        SalesLine."Location Code" := 'TEST';
        SalesLine."Dimension Set ID" := AddTractorCode(SalesLine."Dimension Set ID", TractorCode);
        DimMgt.UpdateGlobalDimFromDimSetID(SalesLine."Dimension Set ID", SalesLine."Shortcut Dimension 1 Code", SalesLine."Shortcut Dimension 2 Code");
        SalesLine.Insert(true);
        exit(SalesHeader."No.");
    end;

    local procedure PostInvoice(InvoiceNo: Code[20]; var SalesInvHeader: Record "Sales Invoice Header")
    var
        SalesHeader: Record "Sales Header";
    begin
        SalesHeader.Get(SalesHeader."Document Type"::Invoice, InvoiceNo);
        // Codeunit.Run with a return value cannot start inside a write transaction.
        Commit();
        Assert.IsTrue(Codeunit.Run(Codeunit::"Sales-Post", SalesHeader), StrSubstNo('Posting invoice %1 should succeed: %2', InvoiceNo, GetLastErrorText()));
        SalesInvHeader.SetRange("Pre-Assigned No.", InvoiceNo);
        Assert.IsTrue(SalesInvHeader.FindFirst(), StrSubstNo('Invoice %1 should have been posted.', InvoiceNo));
    end;

    var
        Assert: Codeunit "BAASIT Assert";
        AlvysSalesMgt: Codeunit "BAASI Alvys Sales Mgt.";
        AlvysSettlementPoll: Codeunit "BAASI Alvys Settlement Poll";
        JsonMgt: Codeunit "BAAPI Json Mgt.";
        TestMode: Codeunit "BAASIT Test Mode";
        PostedDocumentNoMissingTxt: Label 'must have a Posted Document No. specified before it can be applied.', Locked = true;
        OwnerOperatorTok: Label 'DRTEST0000000000000001', Locked = true;
        SandboxOwnerOperatorTok: Label 'DR2516397705002552078', Locked = true;
        SentDescriptionTok: Label 'BC Invoice TEST BAASIT-INV-1 FR Repair Order 9990001 ', Locked = true;
        EditedDescriptionTok: Label 'FR Repair Order 9990001 ', Locked = true;
        EditedAgainDescriptionTok: Label 'FR - Repair Order 9990001 ', Locked = true;
        LoggedInvoiceNoTok: Label 'BAASIT-INV-1', Locked = true;
}
