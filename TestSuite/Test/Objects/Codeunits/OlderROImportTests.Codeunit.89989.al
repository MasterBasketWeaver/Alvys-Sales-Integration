codeunit 89989 "BAASIT Older RO Import Tests"
{
    // [FEATURE] [Fleetrock Integration] [Older Repair Orders]
    //
    // The nightly job that catches up on repair orders the regular import missed. Like the regular
    // import it may only take invoiced repair orders: one still being worked on becomes a sales
    // invoice that can be posted before its last parts are added.

#if not PRODUCTION
    Subtype = Test;
    TestPermissions = Disabled;
#endif

#if not PRODUCTION
    [Test]
#endif
    procedure OlderImportSkipsInProgressRepairOrder()
    var
        ROId: Text;
    begin
        // [SCENARIO] A repair order started within the last 48 hours and still in progress is not imported.
        Initialize();
        ROId := CreateRecentRepairOrder();
        ROHelper.UpdateRepairOrder(ROId, 'date_invoice_paid', 'delete');
        ROHelper.UpdateRepairOrder(ROId, 'date_invoiced', 'delete');
        ROHelper.UpdateRepairOrder(ROId, 'date_finished', 'delete');
        AssertStatus(ROId, 'In Progress');

        RunOlderImport();

        AssertNotImported(ROId);
        ROHelper.DeleteRepairOrder(ROId);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure OlderImportSkipsFinishedRepairOrder()
    var
        ROId: Text;
    begin
        // [SCENARIO] A repair order that is finished but not invoiced yet is not imported.
        Initialize();
        ROId := CreateRecentRepairOrder();
        ROHelper.UpdateRepairOrder(ROId, 'date_invoice_paid', 'delete');
        ROHelper.UpdateRepairOrder(ROId, 'date_invoiced', 'delete');
        AssertStatus(ROId, 'Finished');

        RunOlderImport();

        AssertNotImported(ROId);
        ROHelper.DeleteRepairOrder(ROId);
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure OlderImportTakesInvoicedRepairOrder()
    var
        SalesHeader: Record "Sales Header";
        ROObj: JsonObject;
        ROId: Text;
    begin
        // [SCENARIO] An invoiced repair order the regular import missed is still imported, in full.
        Initialize();
        ROId := CreateRecentRepairOrder();
        ROHelper.SetRepairOrderToInvoiced(ROId);
        ROHelper.WaitForInvoicedDate(ROId);

        RunOlderImport();

        SalesHeader.SetRange("FRI Fleetrock Repair Order No.", ROId);
        Assert.IsTrue(SalesHeader.FindFirst(), StrSubstNo('Invoiced repair order %1 should be imported.%2', ROId, ROHelper.GetStagingError(ROId)));
        SalesHeader.CalcFields("Amount Including VAT");
        ROObj := ROHelper.GetRepairOrder(ROId);
        Assert.AreEqual(JsonMgt.GetJsonValueAsDecimal(ROObj, 'grand_total'), SalesHeader."Amount Including VAT", 'The sales invoice should carry the whole repair order.');
        ROHelper.DeleteRepairOrder(ROId);
    end;

    local procedure CreateRecentRepairOrder() ROId: Text
    begin
        ROId := ROHelper.CreateRepairOrder(ROHelper.GetUnitVin(UnitNumberTok));
        ROHelper.WaitForRepairOrderDetail(ROId, 1, 1);
        // Yesterday, so the start is inside the 48 hours the in-progress import looks back.
        ROHelper.UpdateRepairOrder(ROId, 'date_started', ROHelper.FormatFleetrockDate(CalcDate('<-1D>', Today())));
    end;

    local procedure RunOlderImport()
    var
        JobQueueEntry: Record "Job Queue Entry";
        GetOlderRepairOrders: Codeunit "FRI Get Older Repair Orders";
        WasAutoPost: Boolean;
    begin
        // The import takes every repair order in its window, so none of them may be posted by it.
        WasAutoPost := FleetrockSetup."Auto-post Repair Orders";
        SetAutoPost(false);
        JobQueueEntry.Init();
        GetOlderRepairOrders.Run(JobQueueEntry);
        SetAutoPost(WasAutoPost);
    end;

    local procedure SetAutoPost(AutoPost: Boolean)
    begin
        FleetrockSetup.Get();
        FleetrockSetup."Auto-post Repair Orders" := AutoPost;
        FleetrockSetup.Modify();
    end;

    local procedure AssertStatus(ROId: Text; Status: Text)
    var
        ROObj: JsonObject;
    begin
        ROObj := ROHelper.GetRepairOrder(ROId);
        Assert.AreEqual(Status, JsonMgt.GetJsonValueAsText(ROObj, 'status'), StrSubstNo('Repair order %1 should have this status in Fleetrock before the import.', ROId));
    end;

    local procedure AssertNotImported(ROId: Text)
    var
        SalesHeader: Record "Sales Header";
        RepairHeader: Record "FRI Repair Header";
    begin
        SalesHeader.SetRange("FRI Fleetrock Repair Order No.", ROId);
        Assert.IsTrue(SalesHeader.IsEmpty(), StrSubstNo('Repair order %1 is not invoiced, so it should not become a sales invoice.', ROId));
        RepairHeader.SetRange(id, ROId);
        Assert.IsTrue(RepairHeader.IsEmpty(), StrSubstNo('Repair order %1 is not invoiced, so it should not be staged.', ROId));
    end;

    local procedure Initialize()
    begin
        FleetrockSetup.Get();
        FleetrockSetup.TestField("Integration URL");
        FleetrockSetup.TestField(Username);
        FleetrockSetup.TestField("API Key");
        FleetrockSetup.TestField("Vendor Username");
        FleetrockSetup.TestField("Check Repair Order DateFormula");
    end;

    var
        FleetrockSetup: Record "FRI Fleetrock Setup";
        Assert: Codeunit "BAASIT Assert";
        JsonMgt: Codeunit "FRI Json Mgt.";
        ROHelper: Codeunit "BAASIT Fleetrock RO Helper";
        UnitNumberTok: Label 'TEST420', Locked = true;
}
