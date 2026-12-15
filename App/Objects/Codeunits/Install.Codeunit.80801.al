codeunit 80801 "BAASI Install"
{
    Subtype = Install;

    trigger OnInstallAppPerCompany()
    begin
        RunInstallCode();
        SetInitialDeductionCutoff();
    end;

    procedure RunInstallCode()
    begin
        // DeleteSuccessfulSearchEntries();
        InitDeductionPaymentAmounts();
    end;

    /// <summary>
    /// Gives an existing setup the initial "Ignore Deductions Before" date, once per company: a
    /// cutoff cleared on purpose afterwards stays cleared through later upgrades and reinstalls.
    /// A setup created later gets it when it is inserted.
    /// </summary>
    procedure SetInitialDeductionCutoff()
    var
        AlvysSalesSetup: Record "BAASI Alvys Sales Setup";
        UpgradeTag: Codeunit "Upgrade Tag";
    begin
        if UpgradeTag.HasUpgradeTag(DeductionCutoffTag()) then
            exit;
        AlvysSalesSetup.SetInitialDeductionCutoffDate();
        UpgradeTag.SetUpgradeTag(DeductionCutoffTag());
    end;

    local procedure DeductionCutoffTag(): Code[250]
    begin
        exit('BAASI-DEDUCTION-CUTOFF-20261215');
    end;

    /// <summary>
    /// A company created after this version gets the cutoff from its setup's insert, so the tag
    /// is set for it up front.
    /// </summary>
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Upgrade Tag", 'OnGetPerCompanyUpgradeTags', '', false, false)]
    local procedure RegisterPerCompanyTags(var PerCompanyUpgradeTags: List of [Code[250]])
    begin
        PerCompanyUpgradeTags.Add(DeductionCutoffTag());
    end;

    /// <summary>
    /// Deductions logged before the Remaining Amount was kept. Every deduction now starts with its
    /// Remaining Amount equal to its Amount and reaches zero only by being applied, so one left at
    /// zero and not applied predates the field. Safe to run on every upgrade.
    /// </summary>
    local procedure InitDeductionPaymentAmounts()
    var
        AlvysDeduction: Record "BAASI Alvys Deduction";
    begin
        AlvysDeduction.SetFilter(Amount, '<>%1', 0);
        AlvysDeduction.SetRange("Remaining Amount", 0);
        AlvysDeduction.SetRange("Settlement Applied", false);
        if AlvysDeduction.FindSet(true) then
            repeat
                AlvysDeduction."Remaining Amount" := AlvysDeduction.Amount;
                AlvysDeduction.Modify();
            until AlvysDeduction.Next() = 0;
    end;

    /// <summary>
    /// The settlement poll used to log every deductions/search call. It now logs only the ones that
    /// fail, so the successful entries it left behind are cleared.
    /// </summary>
    local procedure DeleteSuccessfulSearchEntries()
    var
        AlvysEntry: Record "BAASI Alvys Sales Entry";
    begin
        AlvysEntry.SetRange(Direction, AlvysEntry.Direction::Outbound);
        AlvysEntry.SetRange(URL, SearchURLTok);
        AlvysEntry.SetRange("Error Message", '');
        if AlvysEntry.IsEmpty() then
            exit;
        if not AlvysEntry.Truncate() then
            AlvysEntry.DeleteAll();
    end;

    var
        SearchURLTok: Label 'https://integrations.alvys.com/api/p/v1.0/deductions/search', Locked = true;
}
