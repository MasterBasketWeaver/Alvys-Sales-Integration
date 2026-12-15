page 80849 "BAASI Alvys Sales Entry API"
{
    // Read-only, so scripts can read the log without a page web service:
    //
    //   GET .../api/bryana/alvys/v1.0/companies({companyId})/alvysSalesEntries?$filter=...

    PageType = API;
    APIPublisher = 'bryana';
    APIGroup = 'alvys';
    APIVersion = 'v1.0';
    EntityName = 'alvysSalesEntry';
    EntitySetName = 'alvysSalesEntries';
    EntityCaption = 'Alvys Sales Entry';
    EntitySetCaption = 'Alvys Sales Entries';
    Caption = 'Alvys Sales Entries API';
    SourceTable = "BAASI Alvys Sales Entry";
    ODataKeyFields = SystemId;
    DataAccessIntent = ReadOnly;
    Editable = false;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;
    DelayedInsert = true;
    Extensible = false;

    layout
    {
        area(Content)
        {
            repeater(Entries)
            {
                field(systemId; Rec.SystemId) { }
                field(entryNo; Rec."Entry No.") { }
                field(systemCreatedAt; Rec.SystemCreatedAt) { }
                field(systemModifiedAt; Rec.SystemModifiedAt) { }
                field(createdBy; Rec."Created By") { }
                field(direction; Rec.Direction) { }
                field(deductionId; Rec."Deduction Id") { }
                field(documentType; Rec."Document Type") { }
                field(documentNo; Rec."Document No.") { }
                field(method; Rec.Method) { }
                field(url; Rec.URL) { }
                field(requestBody; RequestBody) { }
                field(response; Rec.Response) { }
                field(errorMessage; Rec."Error Message") { }
                field(errorStack; ErrorStack) { }
                field(failureKey; Rec."Failure Key") { }
                field(failureCount; Rec."Failure Count") { }
                field(lastFailedAt; Rec."Last Failed At") { }
                field(resolvedAt; Rec."Resolved At") { }
            }
        }
    }

    trigger OnAfterGetRecord()
    begin
        RequestBody := Rec.GetRequestBody();
        ErrorStack := Rec.GetErrorStack();
    end;

    var
        RequestBody: Text;
        ErrorStack: Text;
}
