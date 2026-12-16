codeunit 89987 "BAASIT Fail Deduction Modify"
{
    // Bound by a test to make every change to an Alvys deduction fail, so the test can show that a
    // posting goes through when the payment reversal bookkeeping cannot be done.
    EventSubscriberInstance = Manual;

    [EventSubscriber(ObjectType::Table, Database::"BAASI Alvys Deduction", OnBeforeModifyEvent, '', false, false)]
    local procedure AlvysDeductionOnBeforeModify(var Rec: Record "BAASI Alvys Deduction")
    begin
        if Rec.IsTemporary() then
            exit;
        Error(DeductionModifyRefusedErr);
    end;

    var
        DeductionModifyRefusedErr: Label 'Changes to Alvys deductions are refused for this test.', Locked = true;
}
