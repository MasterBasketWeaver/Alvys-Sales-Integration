page 80848 "BAASI Alvys Deduction API"
{
    // Read-only, so scripts can read the deductions without a page web service:
    //
    //   GET .../api/bryana/alvys/v1.0/companies({companyId})/alvysDeductions?$filter=...

    PageType = API;
    APIPublisher = 'bryana';
    APIGroup = 'alvys';
    APIVersion = 'v1.0';
    EntityName = 'alvysDeduction';
    EntitySetName = 'alvysDeductions';
    EntityCaption = 'Alvys Deduction';
    EntitySetCaption = 'Alvys Deductions';
    Caption = 'Alvys Deductions API';
    SourceTable = "BAASI Alvys Deduction";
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
            repeater(Deductions)
            {
                field(systemId; Rec.SystemId) { }
                field(entryNo; Rec."Entry No.") { }
                field(systemCreatedAt; Rec.SystemCreatedAt) { }
                field(systemModifiedAt; Rec.SystemModifiedAt) { }
                field(createdBy; Rec."Created By") { }
                field(alvysCreatedAt; Rec."Alvys Created At") { }
                field(alvysCreatedBy; Rec."Alvys Created By") { }
                field(id; Rec.Id) { }
                field(groupId; Rec."Group Id") { }
                field(type; Rec.Type) { }
                field(description; Rec.Description) { }
                field(alvysDescription; Rec."Alvys Description") { }
                field(category; Rec.Category) { }
                field(amount; Rec.Amount) { }
                field(remainingAmount; Rec."Remaining Amount") { }
                field(splitInAlvys; Rec."Split in Alvys") { }
                field(splitFromEntryNo; Rec."Split From Entry No.") { }
                field(currencyId; Rec."Currency Id") { }
                field(truckId; Rec."Truck Id") { }
                field(truckNumber; Rec."Truck Number") { }
                field(driverId; Rec."Driver Id") { }
                field(ownerOperatorId; Rec."Owner Operator Id") { }
                field(date; Rec.Date) { }
                field(isPaid; Rec."Is Paid") { }
                field(statementNo; Rec."Statement No.") { }
                field(statementDate; Rec."Statement Date") { }
                field(settlementApplied; Rec."Settlement Applied") { }
                field(settlementAppliedAt; Rec."Settlement Applied At") { }
                field(invoiceAlreadyClosed; Rec."Invoice Already Closed") { }
                field(settlementPosted; Rec."Settlement Posted") { }
                field(postedDateTime; Rec."Posted DateTime") { }
                field(paymentReversed; Rec."Payment Reversed") { }
                field(paymentReversedAt; Rec."Payment Reversed At") { }
                field(documentType; Rec."Document Type") { }
                field(documentNo; Rec."Document No.") { }
                field(postedDocumentNo; Rec."Posted Document No.") { }
            }
        }
    }
}
