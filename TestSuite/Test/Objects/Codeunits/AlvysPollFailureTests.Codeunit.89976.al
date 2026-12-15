codeunit 89976 "BAASIT Alvys Poll Fail Tests"
{
    // [FEATURE] [Alvys Sales Integration] [Settlement Poll] [Driver/Truck Import]
    //
    // A failed Alvys call must not put the recurring job queue entries in Error, and is logged once
    // for as long as it keeps failing. Alvys is made to fail for real: a cached access token it does
    // not accept gets a 401 from every endpoint, and a client secret it does not accept fails the
    // token request. Both are put back straight after the run, before anything can stop the test,
    // as the no-rollback runner would otherwise leave them in the setup. The tests that need a call
    // to work use the setup's own credentials.
    //
    // Not part of the PRODUCTION suite (see "BAASIT Test Run Mgt.".SuiteCodeunits): they run the
    // poll and the import as the job queue does, over the company's own deductions.

#if not PRODUCTION
    Subtype = Test;
    TestPermissions = Disabled;
#endif

#if not PRODUCTION
    [Test]
#endif
    procedure FailedCallIsLoggedOnceWhileItKeepsFailing()
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        FailedCallKey: Text[250];
    begin
        // [SCENARIO] Repeated failures of one call make one entry, whatever its address, query
        // string or error text: an Alvys 500 carries a new trace id every time.
        Initialize();
        FailedCallKey := AlvysSalesMgt.FailureKey('POST', ExampleEndpointTok);

        // [WHEN] The same call fails twice, with different addresses, query strings and error texts
        AlvysSalesMgt.LogFailedCall('POST', ExampleEndpointTok + '?page=0', ExampleURLTok + ExampleEndpointTok + '?page=0', '', '', StrSubstNo(TraceErrorTok, 1));
        AlvysSalesMgt.LogFailedCall('POST', ExampleEndpointTok + '?page=1', ExampleOtherURLTok + ExampleEndpointTok + '?page=1', '', '', StrSubstNo(TraceErrorTok, 2));

        // [THEN] One entry counts both, still open, with the first error
        OwnEntries(AlvysEntry);
        AlvysEntry.SetRange("Failure Key", FailedCallKey);
        Assert.AreEqual(1, AlvysEntry.Count(), 'Repeated failures of one call should make one entry.');
        AlvysEntry.FindFirst();
        Assert.AreEqual(2, AlvysEntry."Failure Count", 'The repeat should be counted on the entry.');
        Assert.AreNotEqual(0DT, AlvysEntry."Last Failed At", 'The entry should say when the call last failed.');
        Assert.AreEqual(0DT, AlvysEntry."Resolved At", 'A call still failing should leave its entry open.');
        Assert.AreEqual(StrSubstNo(TraceErrorTok, 1), AlvysEntry."Error Message", 'The entry should keep the error that started the run of failures.');
        Assert.IsTrue(AlvysEntry.Direction = AlvysEntry.Direction::Outbound, 'A failed call should be logged as outbound.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure FailureAfterTheCallWorkedAgainIsANewEntry()
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        // [SCENARIO] Fail, fail, succeed, fail: two entries, the first one closed by the success.
        Initialize();

        // [WHEN] The call fails twice, works, and fails again
        AlvysSalesMgt.LogFailedCall('POST', ExampleEndpointTok, ExampleURLTok + ExampleEndpointTok, '', '', StrSubstNo(TraceErrorTok, 1));
        AlvysSalesMgt.LogFailedCall('POST', ExampleEndpointTok, ExampleURLTok + ExampleEndpointTok, '', '', StrSubstNo(TraceErrorTok, 2));
        AlvysSalesMgt.MarkCallWorked('POST', ExampleEndpointTok);
        AlvysSalesMgt.LogFailedCall('POST', ExampleEndpointTok, ExampleURLTok + ExampleEndpointTok, '', '', StrSubstNo(TraceErrorTok, 3));

        // [THEN] The first entry counts two failures and is resolved; the second is open with one
        OwnEntries(AlvysEntry);
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('POST', ExampleEndpointTok));
        Assert.AreEqual(2, AlvysEntry.Count(), 'A failure after the call worked again should make a new entry.');
        AlvysEntry.FindFirst();
        Assert.AreEqual(2, AlvysEntry."Failure Count", 'The first entry should count the two failures before the call worked.');
        Assert.AreNotEqual(0DT, AlvysEntry."Resolved At", 'The call working again should resolve the first entry.');
        AlvysEntry.FindLast();
        Assert.AreEqual(1, AlvysEntry."Failure Count", 'The new entry should count one failure.');
        Assert.AreEqual(0DT, AlvysEntry."Resolved At", 'The new entry should be open.');
        Assert.AreEqual(StrSubstNo(TraceErrorTok, 3), AlvysEntry."Error Message", 'The new entry should carry its own error.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure CallWorkingResolvesOnlyItsOwnFailures()
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        // [SCENARIO] A call is told apart by method and endpoint: one working says nothing about
        // another that is failing.
        Initialize();

        // [GIVEN] The same endpoint failing for two methods, and another endpoint failing, all
        // under one Integration URL
        AlvysSalesMgt.LogFailedCall('POST', ExampleEndpointTok, ExampleURLTok + ExampleEndpointTok, '', '', StrSubstNo(TraceErrorTok, 1));
        AlvysSalesMgt.LogFailedCall('GET', ExampleEndpointTok, ExampleURLTok + ExampleEndpointTok, '', '', StrSubstNo(TraceErrorTok, 2));
        AlvysSalesMgt.LogFailedCall('POST', ExampleOtherEndpointTok, ExampleURLTok + ExampleOtherEndpointTok, '', '', StrSubstNo(TraceErrorTok, 3));

        // [THEN] Each call has its own entry
        OwnEntries(AlvysEntry);
        AlvysEntry.SetFilter("Failure Key", '%1|%2|%3', AlvysSalesMgt.FailureKey('POST', ExampleEndpointTok), AlvysSalesMgt.FailureKey('GET', ExampleEndpointTok), AlvysSalesMgt.FailureKey('POST', ExampleOtherEndpointTok));
        Assert.AreEqual(3, AlvysEntry.Count(), 'Each method and endpoint should have its own entry.');

        // [WHEN] The POST to the first endpoint works
        AlvysSalesMgt.MarkCallWorked('POST', ExampleEndpointTok);

        // [THEN] Only its entry is resolved
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('POST', ExampleEndpointTok));
        AlvysEntry.FindFirst();
        Assert.AreNotEqual(0DT, AlvysEntry."Resolved At", 'The call that worked should have its entry resolved.');
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('GET', ExampleEndpointTok));
        AlvysEntry.FindFirst();
        Assert.AreEqual(0DT, AlvysEntry."Resolved At", 'A GET to the same endpoint is another call and should stay open.');
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('POST', ExampleOtherEndpointTok));
        AlvysEntry.FindFirst();
        Assert.AreEqual(0DT, AlvysEntry."Resolved At", 'Another endpoint should stay open.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure FailureUnderAWrongURLIsResolvedOnceTheCallWorks()
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        // [SCENARIO] A wrong Integration URL makes the deduction search fail. Once the setup is put
        // right the search works, at another address, and that closes the entry.
        Initialize();

        // [GIVEN] The deduction search failed at a wrong address, and the statement search too
        AlvysSalesMgt.LogFailedCall('POST', DeductionSearchPathTok, IntegrationURL() + BrokenPathTok + DeductionSearchPathTok, '', '', StrSubstNo(TraceErrorTok, 1));
        AlvysSalesMgt.LogFailedCall('POST', StatementSearchPathTok, IntegrationURL() + BrokenPathTok + StatementSearchPathTok, '', '', StrSubstNo(TraceErrorTok, 2));

        // [WHEN] The poll's deduction search works at the setup's address
        AlvysSalesMgt.DeductionSearchWorked();

        // [THEN] The deduction search's entry is resolved; the statement search is another endpoint
        // and stays open
        OwnEntries(AlvysEntry);
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('POST', DeductionSearchPathTok));
        Assert.AreEqual(1, AlvysEntry.Count(), 'The failed deduction search should be logged once.');
        AlvysEntry.FindFirst();
        Assert.AreNotEqual(0DT, AlvysEntry."Resolved At", 'The search working at the fixed address should resolve the entry logged at the wrong one.');
        Assert.IsTrue(AlvysEntry.URL.Contains(BrokenPathTok), StrSubstNo('The entry should still show the address that failed: %1', AlvysEntry.URL));
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('POST', StatementSearchPathTok));
        AlvysEntry.FindFirst();
        Assert.AreEqual(0DT, AlvysEntry."Resolved At", 'Another endpoint should stay open.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure URLKeyedFailuresAreRekeyedByEndpoint()
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        TrucksEntryNo, TokenEntryNo, OtherEntryNo : Integer;
    begin
        // [SCENARIO] 27.0.1.6 keyed a failed call by its full URL. The upgrade rewrites those keys
        // to the endpoint, so an entry logged at a wrong Integration URL is resolved by the next
        // call that works; a key naming no endpoint the app logs is left alone.
        Initialize();

        // [GIVEN] Open entries keyed the 27.0.1.6 way: trucks at a wrong address, the token
        // request, and an address the app never calls
        TrucksEntryNo := URLKeyedEntry('GET ' + LowerCase(IntegrationURL() + BrokenPathTok + TrucksPathTok));
        TokenEntryNo := URLKeyedEntry('POST ' + LowerCase(AlvysSalesMgt.TokenURL()));
        OtherEntryNo := URLKeyedEntry('POST ' + LowerCase(ExampleURLTok + ExampleEndpointTok));

        // [WHEN] The keys are rewritten as on upgrade, and the trucks call works
        AlvysSalesMgt.RewriteURLFailureKeys();
        AlvysSalesMgt.MarkCallWorked('GET', TrucksPathTok);

        // [THEN] The trucks and token entries carry endpoint keys, and the trucks entry is resolved
        AlvysEntry.Get(TrucksEntryNo);
        Assert.AreEqual(AlvysSalesMgt.FailureKey('GET', TrucksPathTok), AlvysEntry."Failure Key", 'The trucks entry should be keyed by its endpoint.');
        Assert.AreNotEqual(0DT, AlvysEntry."Resolved At", 'The trucks call working should resolve the entry logged at the wrong address.');
        AlvysEntry.Get(TokenEntryNo);
        Assert.AreEqual(AlvysSalesMgt.FailureKey('POST', AlvysSalesMgt.TokenEndpoint()), AlvysEntry."Failure Key", 'The token entry should be keyed by the token endpoint.');
        Assert.AreEqual(0DT, AlvysEntry."Resolved At", 'The token entry should stay open.');
        AlvysEntry.Get(OtherEntryNo);
        Assert.AreEqual('POST ' + LowerCase(ExampleURLTok + ExampleEndpointTok), AlvysEntry."Failure Key", 'A key naming no endpoint the app logs should be left as it was.');

        // Not resolved by any real call, so closed here to keep it out of the company's open list
        AlvysEntry."Resolved At" := CurrentDateTime();
        AlvysEntry.Modify();
        AlvysSalesMgt.MarkCallWorked('POST', AlvysSalesMgt.TokenEndpoint());
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure PollFailureAtAWrongURLIsResolvedOnceTheURLIsFixed()
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        TriggerDeduction: Record "BAASI Alvys Deduction";
        GoodURL: Text[1024];
        Succeeded: Boolean;
    begin
        // [SCENARIO] The setup's Integration URL is wrong, so the poll's deduction search fails and
        // is logged. Once the URL is put right, the next poll's search works and closes the entry.
        // Needs the setup's own credentials to work.
        Initialize();
        UnpaidDeduction(TriggerDeduction);

        // [WHEN] The poll runs as the job queue runs it with a wrong Integration URL
        GoodURL := CopyStr(IntegrationURL(), 1, MaxStrLen(GoodURL));
        SetIntegrationURL(CopyStr(GoodURL + BrokenPathTok, 1, MaxStrLen(GoodURL)));
        Commit();
        ClearLastError();
        Succeeded := Codeunit.Run(Codeunit::"BAASI Alvys Settlement Poll");
        SetIntegrationURL(GoodURL);
        Commit();

        // [THEN] It ended normally with the search logged, open
        Assert.IsTrue(Succeeded, StrSubstNo('A scheduled poll should end normally when Alvys fails: %1', GetLastErrorText()));
        OwnEntries(AlvysEntry);
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('POST', DeductionSearchPathTok));
        Assert.AreEqual(1, AlvysEntry.Count(), StrSubstNo('The search at the wrong address should be logged once; check the setup''s Alvys credentials: %1', TokenFailureText()));
        AlvysEntry.FindFirst();
        Assert.AreEqual(0DT, AlvysEntry."Resolved At", 'The entry should be open while the URL is wrong.');

        // [WHEN] The poll runs again with the URL put right
        Assert.IsTrue(Codeunit.Run(Codeunit::"BAASI Alvys Settlement Poll"), GetLastErrorText());

        // [THEN] The same entry is resolved and no new one was opened
        AlvysEntry.FindFirst();
        Assert.AreNotEqual(0DT, AlvysEntry."Resolved At", StrSubstNo('The search working at the fixed URL should resolve the entry; check the setup''s Alvys credentials: %1', TokenFailureText()));
        Assert.AreEqual(1, AlvysEntry.Count(), 'The search that worked should not log another entry.');

        DeleteDeduction(TriggerDeduction);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ScheduledPollEndsNormallyWhenAlvysFails()
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        TriggerDeduction: Record "BAASI Alvys Deduction";
        Succeeded: Boolean;
    begin
        // [SCENARIO] The job queue runs the poll and Alvys refuses the deduction search. The run
        // ends without an error, so the recurring entry stays Ready, and the failure is logged once
        // however many runs it fails.
        Initialize();
        UnpaidDeduction(TriggerDeduction);

        // [WHEN] The poll runs twice as the job queue runs it, with a token Alvys refuses
        Succeeded := RunWithRefusedToken(Codeunit::"BAASI Alvys Settlement Poll");
        Assert.IsTrue(Succeeded, StrSubstNo('A scheduled poll should end normally when Alvys fails: %1', GetLastErrorText()));
        Succeeded := RunWithRefusedToken(Codeunit::"BAASI Alvys Settlement Poll");
        Assert.IsTrue(Succeeded, StrSubstNo('The next scheduled poll should end normally as well: %1', GetLastErrorText()));

        // [THEN] One open entry for the deduction search counts both runs
        OwnEntries(AlvysEntry);
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('POST', DeductionSearchPathTok));
        AlvysEntry.SetRange("Resolved At", 0DT);
        Assert.AreEqual(1, AlvysEntry.Count(), 'The failing deduction search should be logged once.');
        AlvysEntry.FindFirst();
        Assert.AreEqual(2, AlvysEntry."Failure Count", 'Both failed runs should be counted on the entry.');

        DeleteDeduction(TriggerDeduction);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ManualPollShowsTheAlvysError()
    var
        TriggerDeduction: Record "BAASI Alvys Deduction";
        Polled: Boolean;
    begin
        // [SCENARIO] Someone pressing Poll Settled Deductions on the setup page is shown the error.
        Initialize();
        UnpaidDeduction(TriggerDeduction);

        // [WHEN] The poll is run by hand with a token Alvys refuses
        SetRefusedToken();
        Polled := TryPollSettledDeductions();
        ClearToken();

        // [THEN] It raises
        Assert.IsFalse(Polled, 'A poll run by hand should raise the Alvys error.');
        Assert.AreNotEqual('', GetLastErrorText(), 'The error should say what Alvys returned.');

        DeleteDeduction(TriggerDeduction);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure TokenFailureIsLoggedAndTheScheduledRunEndsNormally()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        TriggerDeduction: Record "BAASI Alvys Deduction";
        ClientSecret: Text[250];
        Succeeded: Boolean;
    begin
        // [SCENARIO] Alvys refuses the token request. The scheduled run logs that, once, under the
        // token request rather than under every call that needed the token, and ends normally.
        Initialize();
        UnpaidDeduction(TriggerDeduction);

        // [WHEN] The poll runs as the job queue runs it with a client secret Alvys refuses
        AlvysSetup.Get();
        ClientSecret := AlvysSetup."Client Secret";
        AlvysSetup."Client Secret" := RefusedSecretTok;
        AlvysSetup.Modify();
        Commit();
        Succeeded := Codeunit.Run(Codeunit::"BAASI Alvys Settlement Poll");
        AlvysSetup.Get();
        AlvysSetup."Client Secret" := ClientSecret;
        AlvysSetup.Modify();
        Commit();

        // [THEN] The run ended normally and the token request is logged once, open
        Assert.IsTrue(Succeeded, StrSubstNo('A scheduled poll should end normally when the token request fails: %1', GetLastErrorText()));
        OwnEntries(AlvysEntry);
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('POST', AlvysSalesMgt.TokenEndpoint()));
        AlvysEntry.SetRange("Resolved At", 0DT);
        Assert.AreEqual(1, AlvysEntry.Count(), 'The failed token request should be logged once.');
        AlvysEntry.FindFirst();
        Assert.AreEqual('', AlvysEntry.GetRequestBody(), 'The token request body carries the client secret and must not be logged.');
        // [THEN] The search that could not be sent is not logged as well
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('POST', DeductionSearchPathTok));
        AlvysEntry.SetRange("Resolved At");
        Assert.IsTrue(AlvysEntry.IsEmpty(), 'A search never sent for want of a token should not be logged.');

        DeleteDeduction(TriggerDeduction);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure PollFailFailSucceedFailMakesTwoEntries()
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        TriggerDeduction: Record "BAASI Alvys Deduction";
    begin
        // [SCENARIO] The deduction search fails on two runs, works on the next and fails again: two
        // entries, the first resolved. Needs the setup's own credentials to work for the third run.
        Initialize();
        UnpaidDeduction(TriggerDeduction);

        // [WHEN] Two runs with a refused token, one with the setup's credentials, one refused again
        Assert.IsTrue(RunWithRefusedToken(Codeunit::"BAASI Alvys Settlement Poll"), GetLastErrorText());
        Assert.IsTrue(RunWithRefusedToken(Codeunit::"BAASI Alvys Settlement Poll"), GetLastErrorText());
        Commit();
        Assert.IsTrue(Codeunit.Run(Codeunit::"BAASI Alvys Settlement Poll"), GetLastErrorText());
        Assert.IsTrue(RunWithRefusedToken(Codeunit::"BAASI Alvys Settlement Poll"), GetLastErrorText());

        // [THEN] The first entry counts two failures and was resolved by the run that worked
        OwnEntries(AlvysEntry);
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('POST', DeductionSearchPathTok));
        Assert.AreEqual(2, AlvysEntry.Count(), 'A failure after a run that worked should make a second entry.');
        AlvysEntry.FindFirst();
        Assert.AreEqual(2, AlvysEntry."Failure Count", 'The first entry should count the two failed runs.');
        Assert.AreNotEqual(0DT, AlvysEntry."Resolved At", StrSubstNo('The run that worked should resolve the first entry; check the setup''s Alvys credentials: %1', TokenFailureText()));
        AlvysEntry.FindLast();
        Assert.AreEqual(1, AlvysEntry."Failure Count", 'The second entry should count one failure.');
        Assert.AreEqual(0DT, AlvysEntry."Resolved At", 'The second entry should be open.');

        DeleteDeduction(TriggerDeduction);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ClosedInvoiceDeductionCountsAsSettled()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        GenJnlLine: Record "Gen. Journal Line";
        InvoiceNo: Code[20];
        Notice: Text;
    begin
        // [SCENARIO] A settled deduction whose invoice was already paid by hand has nothing to be
        // applied to. It counts as settled, is logged once, and nothing is written to the journal.
        Initialize();
        InvoiceNo := ClosedPostedInvoiceNo();

        // [GIVEN] A settled deduction on a closed posted invoice
        LoggedDeduction(InvoiceNo, true, 0, AlvysDeduction);

        // [WHEN] The poll applies it, and is handed it again
        Notice := AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);
        AlvysSettlementPoll.ApplySettledDeduction(AlvysDeduction);

        // [THEN] It is marked settled with nothing left to apply
        AlvysDeduction.Get(AlvysDeduction."Entry No.");
        Assert.IsTrue(AlvysDeduction."Invoice Already Closed", 'The deduction should say its invoice was already closed.');
        Assert.IsTrue(AlvysDeduction."Settlement Applied", 'The deduction should leave the poll''s work.');
        Assert.AreEqual(0, AlvysDeduction."Remaining Amount", 'Nothing should be left to apply.');
        Assert.IsTrue(Notice.Contains(InvoiceNo), StrSubstNo('The notice should name the invoice: %1', Notice));
        // [THEN] One entry says so, and no journal line is written
        AlvysEntry.SetRange("Deduction Id", AlvysDeduction.Id);
        Assert.AreEqual(1, AlvysEntry.Count(), 'The closed invoice should be logged once.');
        AlvysEntry.FindFirst();
        Assert.IsTrue(AlvysEntry."Error Message".Contains(InvoiceNo), StrSubstNo('The entry should name the invoice: %1', AlvysEntry."Error Message"));
        Assert.IsTrue(AlvysEntry."Document Type" = AlvysEntry."Document Type"::"Posted Sales Invoice", 'The entry should point at the posted invoice.');
        GenJnlLine.SetRange("BAASI Alvys Deduction Id", AlvysDeduction.Id);
        Assert.IsTrue(GenJnlLine.IsEmpty(), 'Nothing should be written to the payment journal for a closed invoice.');

        DeleteDeduction(AlvysDeduction);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure UnlinkedDeductionWaitsWhileItsStatementsCannotBeSearched()
    var
        Unlinked, Linked, OnClosedInvoice : Record "BAASI Alvys Deduction";
        TriggerDeduction: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        // [SCENARIO] Without its statement a settlement posts on the work date, which is right only
        // once a search of the owner operator's statements has found none. While Alvys fails, a
        // deduction not linked to a statement is held back; one already linked, and one on an invoice
        // already closed, need nothing from Alvys and are dealt with.
        Initialize();
        UnpaidDeduction(TriggerDeduction);

        // [GIVEN] Settled deductions: one not linked to a statement, one linked, both on an invoice
        // that does not exist so applying either is logged; and one on a closed invoice
        LoggedDeduction(MissingInvoiceNoTok, true, 0, Unlinked);
        LoggedDeduction(MissingInvoiceNoTok, true, LinkedStatementNo(), Linked);
        LoggedDeduction(ClosedPostedInvoiceNo(), true, 0, OnClosedInvoice);

        // [WHEN] The poll runs as the job queue runs it while Alvys refuses every call
        Assert.IsTrue(RunWithRefusedToken(Codeunit::"BAASI Alvys Settlement Poll"), StrSubstNo('A scheduled poll should end normally when Alvys fails: %1', GetLastErrorText()));

        // [THEN] The unlinked one was not attempted and waits
        AlvysEntry.SetRange("Deduction Id", Unlinked.Id);
        Assert.IsTrue(AlvysEntry.IsEmpty(), 'A deduction whose statements could not be searched should not be applied.');
        Unlinked.Get(Unlinked."Entry No.");
        Assert.IsFalse(Unlinked."Settlement Applied", 'The held deduction should stay for a later run.');
        // [THEN] The linked one was attempted, and the one on the closed invoice counts as settled
        AlvysEntry.SetRange("Deduction Id", Linked.Id);
        Assert.IsFalse(AlvysEntry.IsEmpty(), 'A deduction linked to its statement should be applied without Alvys.');
        OnClosedInvoice.Get(OnClosedInvoice."Entry No.");
        Assert.IsTrue(OnClosedInvoice."Invoice Already Closed", 'A deduction on a closed invoice should be settled without Alvys.');

        DeleteDeduction(Unlinked);
        DeleteDeduction(Linked);
        DeleteDeduction(OnClosedInvoice);
        DeleteDeduction(TriggerDeduction);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure UnlinkedDeductionIsAppliedOnceItsStatementsWereSearched()
    var
        Unlinked: Record "BAASI Alvys Deduction";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        // [SCENARIO] A run that searches the owner operator's statements and finds none lists the
        // deduction applies it, on the work date. Needs the setup's own credentials to work.
        Initialize();

        // [GIVEN] A settled deduction no statement lists, on an invoice that does not exist so the
        // attempt is logged
        LoggedDeduction(MissingInvoiceNoTok, true, 0, Unlinked);
        Unlinked."Owner Operator Id" := SandboxOwnerOperatorTok;
        Unlinked.Modify();

        // [WHEN] The poll runs as the job queue runs it
        Commit();
        Assert.IsTrue(Codeunit.Run(Codeunit::"BAASI Alvys Settlement Poll"), GetLastErrorText());

        // [THEN] It was attempted
        AlvysEntry.SetRange("Deduction Id", Unlinked.Id);
        Assert.IsFalse(AlvysEntry.IsEmpty(), StrSubstNo('A deduction whose statements were searched should be applied; check the setup''s Alvys credentials: %1', TokenFailureText()));

        DeleteDeduction(Unlinked);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ScheduledImportEndsNormallyWhenAlvysFails()
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        // [SCENARIO] The truck and driver import is a recurring job queue entry too: a failed Alvys
        // call is logged once and the run ends normally.
        Initialize();
        RequireTruckDimension();

        // [WHEN] The import runs twice as the job queue runs it, with a token Alvys refuses
        Assert.IsTrue(RunWithRefusedToken(Codeunit::"BAASI Alvys Driver/Truck Imp."), StrSubstNo('A scheduled import should end normally when Alvys fails: %1', GetLastErrorText()));
        Assert.IsTrue(RunWithRefusedToken(Codeunit::"BAASI Alvys Driver/Truck Imp."), StrSubstNo('The next scheduled import should end normally as well: %1', GetLastErrorText()));

        // [THEN] One open entry for the trucks call counts both runs
        OwnEntries(AlvysEntry);
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('GET', TrucksPathTok));
        AlvysEntry.SetRange("Resolved At", 0DT);
        Assert.AreEqual(1, AlvysEntry.Count(), 'The failing trucks call should be logged once.');
        AlvysEntry.FindFirst();
        Assert.AreEqual(2, AlvysEntry."Failure Count", 'Both failed runs should be counted on the entry.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ManualImportShowsTheAlvysError()
    var
        Imported: Boolean;
    begin
        // [SCENARIO] Someone pressing Import Trucks and Drivers on the setup page is shown the error.
        Initialize();
        RequireTruckDimension();

        // [WHEN] The import is run by hand with a token Alvys refuses
        SetRefusedToken();
        Imported := TryImportTrucksAndDrivers();
        ClearToken();

        // [THEN] It raises
        Assert.IsFalse(Imported, 'An import run by hand should raise the Alvys error.');
        Assert.AreNotEqual('', GetLastErrorText(), 'The error should say what Alvys returned.');
    end;

    /// <summary>
    /// Runs the codeunit the way the job queue does, with a cached token Alvys refuses, and puts the
    /// token back before returning, so nothing can leave the refused one in the setup.
    /// </summary>
    local procedure RunWithRefusedToken(CodeunitId: Integer) Succeeded: Boolean
    begin
        SetRefusedToken();
        Commit();
        ClearLastError();
        Succeeded := Codeunit.Run(CodeunitId);
        ClearToken();
        Commit();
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
    /// The latest open token failure, for a test that needed the setup's credentials to work and
    /// failed: the usual cause is a key Alvys no longer accepts.
    /// </summary>
    local procedure TokenFailureText(): Text
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        AlvysEntry.SetRange("Failure Key", AlvysSalesMgt.FailureKey('POST', AlvysSalesMgt.TokenEndpoint()));
        AlvysEntry.SetRange("Resolved At", 0DT);
        if AlvysEntry.FindLast() then
            exit(AlvysEntry."Error Message");
        exit('');
    end;

    /// <summary>
    /// An unpaid deduction with a date, so the poll has something to search Alvys for whatever
    /// deductions the company holds.
    /// </summary>
    local procedure UnpaidDeduction(var AlvysDeduction: Record "BAASI Alvys Deduction")
    begin
        LoggedDeduction(MissingInvoiceNoTok, false, 0, AlvysDeduction);
    end;

    /// <summary>
    /// A deduction logged against a posted invoice number without raising it in Alvys.
    /// </summary>
    local procedure LoggedDeduction(PostedDocumentNo: Code[20]; IsPaid: Boolean; StatementNo: Integer; var AlvysDeduction: Record "BAASI Alvys Deduction")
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
        AlvysDeduction.Date := WorkDate();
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

    /// <summary>
    /// Removed again even though test isolation would roll it back: the no-rollback runner keeps
    /// it, and an unpaid deduction left behind would hold the poll's search window open for good.
    /// </summary>
    local procedure DeleteDeduction(var AlvysDeduction: Record "BAASI Alvys Deduction")
    begin
        if AlvysDeduction.Get(AlvysDeduction."Entry No.") then
            AlvysDeduction.Delete();
        Commit();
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

    local procedure SetIntegrationURL(URL: Text[1024])
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
    begin
        AlvysSetup.Get();
        AlvysSetup."Integration URL" := URL;
        AlvysSetup.Modify();
    end;

    /// <summary>
    /// An open failure entry keyed the 27.0.1.6 way, by method and full URL.
    /// </summary>
    local procedure URLKeyedEntry(URLFailureKey: Text): Integer
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
        EntryNo: Integer;
    begin
        if AlvysEntry.FindLast() then
            EntryNo := AlvysEntry."Entry No.";
        AlvysEntry.Init();
        AlvysEntry."Entry No." := EntryNo + 1;
        AlvysEntry.Direction := AlvysEntry.Direction::Outbound;
        AlvysEntry.URL := CopyStr(URLFailureKey.Substring(URLFailureKey.IndexOf(' ') + 1), 1, MaxStrLen(AlvysEntry.URL));
        AlvysEntry."Error Message" := StrSubstNo(TraceErrorTok, EntryNo + 1);
        AlvysEntry."Failure Key" := CopyStr(URLFailureKey, 1, MaxStrLen(AlvysEntry."Failure Key"));
        AlvysEntry."Failure Count" := 1;
        AlvysEntry."Last Failed At" := CurrentDateTime();
        AlvysEntry.Insert();
        exit(AlvysEntry."Entry No.");
    end;

    local procedure IntegrationURL(): Text
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
    begin
        AlvysSetup.Get();
        exit(AlvysSetup."Integration URL");
    end;

    local procedure RequireTruckDimension()
    var
        FleetrockSetup: Record "FRI Fleetrock Setup";
    begin
        FleetrockSetup.Get();
        FleetrockSetup.TestField("Truck Dimension Code");
    end;

    [TryFunction]
    local procedure TryPollSettledDeductions()
    var
        AlvysSettlementPoll2: Codeunit "BAASI Alvys Settlement Poll";
    begin
        AlvysSettlementPoll2.PollSettledDeductions();
    end;

    [TryFunction]
    local procedure TryImportTrucksAndDrivers()
    var
        AlvysDriverTruckImport: Codeunit "BAASI Alvys Driver/Truck Imp.";
    begin
        AlvysDriverTruckImport.ImportTrucksAndDrivers();
    end;

    /// <summary>
    /// Checks the setup the tests read, and clears the cached token so each test starts from the
    /// setup's own credentials. The credentials are read, never written, to keep them out of source.
    /// </summary>
    local procedure Initialize()
    var
        AlvysSetup: Record "BAASI Alvys Sales Setup";
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        AlvysSetup.Get();
        AlvysSetup.TestField("Integration URL");
        AlvysSetup.TestField("Client ID");
        AlvysSetup.TestField("Client Secret");
        ClearToken();
        Clear(AlvysSalesMgt);
        Clear(AlvysSettlementPoll);
        ResolveOpenFailures();
        if AlvysEntry.FindLast() then
            TestStartEntryNo := AlvysEntry."Entry No."
        else
            TestStartEntryNo := 0;
    end;

    /// <summary>
    /// A failure is counted on an open entry for the same call, and test isolation keeps one test's
    /// entries for the next test in the codeunit, so every call the tests make fail starts closed.
    /// Under the no-rollback runner this closes the company's real open entries for those calls
    /// too; the next real failure opens a new one.
    /// </summary>
    local procedure ResolveOpenFailures()
    begin
        AlvysSalesMgt.MarkCallWorked('POST', DeductionSearchPathTok);
        AlvysSalesMgt.MarkCallWorked('POST', StatementSearchPathTok);
        AlvysSalesMgt.MarkCallWorked('GET', TrucksPathTok);
        AlvysSalesMgt.MarkCallWorked('GET', DriversPathTok);
        AlvysSalesMgt.MarkCallWorked('POST', AlvysSalesMgt.TokenEndpoint());
        AlvysSalesMgt.MarkCallWorked('POST', ExampleEndpointTok);
        AlvysSalesMgt.MarkCallWorked('GET', ExampleEndpointTok);
        AlvysSalesMgt.MarkCallWorked('POST', ExampleOtherEndpointTok);
    end;

    local procedure OwnEntries(var AlvysEntry: Record "BAASI Alvys Sales Entry")
    begin
        AlvysEntry.SetFilter("Entry No.", '>%1', TestStartEntryNo);
    end;

    local procedure LinkedStatementNo(): Integer
    begin
        exit(990020);
    end;

    var
        Assert: Codeunit "BAASIT Assert";
        AlvysSalesMgt: Codeunit "BAASI Alvys Sales Mgt.";
        AlvysSettlementPoll: Codeunit "BAASI Alvys Settlement Poll";
        TestStartEntryNo: Integer;
        ExampleURLTok: Label 'https://alvys.example.com/api/p/v1.0/', Locked = true;
        ExampleOtherURLTok: Label 'https://alvys.example.com/api/p/v1.0-mistyped/', Locked = true;
        // Endpoints the app never calls, so these tests' entries never share a key with real ones.
        ExampleEndpointTok: Label 'baasit-example/search', Locked = true;
        ExampleOtherEndpointTok: Label 'baasit-example/other', Locked = true;
        BrokenPathTok: Label 'baasit-broken/', Locked = true;
        TraceErrorTok: Label '{"status":500,"trace_id":"trace-%1"}', Locked = true;
        DeductionSearchPathTok: Label 'deductions/search', Locked = true;
        TrucksPathTok: Label 'trucks', Locked = true;
        DriversPathTok: Label 'drivers', Locked = true;
        StatementSearchPathTok: Label 'driver-settlement-statements/search', Locked = true;
        RefusedTokenTok: Label 'refused-by-alvys', Locked = true;
        RefusedSecretTok: Label 'refused-by-alvys', Locked = true;
        MissingInvoiceNoTok: Label 'BAASIT-NOSUCHINV', Locked = true;
        DescriptionTok: Label 'BC test app - poll failure %1', Locked = true;
        TruckNumberTok: Label 'BAASIT-TRUCK', Locked = true;
        OwnerOperatorTok: Label 'DRTEST0000000000000001', Locked = true;
        SandboxOwnerOperatorTok: Label 'DR2516397705002552078', Locked = true;
}
