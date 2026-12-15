codeunit 80802 "BAASI Upgrade"
{
    Subtype = Upgrade;

    trigger OnUpgradePerCompany()
    var
        Install: Codeunit "BAASI Install";
    begin
        Install.RunInstallCode();
        RewriteURLFailureKeys();
        Install.SetInitialDeductionCutoff();
    end;

    local procedure RewriteURLFailureKeys()
    var
        AlvysSalesMgt: Codeunit "BAASI Alvys Sales Mgt.";
        UpgradeTag: Codeunit "Upgrade Tag";
    begin
        if UpgradeTag.HasUpgradeTag(EndpointFailureKeysTag()) then
            exit;
        AlvysSalesMgt.RewriteURLFailureKeys();
        UpgradeTag.SetUpgradeTag(EndpointFailureKeysTag());
    end;

    local procedure EndpointFailureKeysTag(): Code[250]
    begin
        exit('BAASI-ENDPOINT-FAILURE-KEYS-20261215');
    end;

    /// <summary>
    /// Companies created after this version hold no URL-keyed failure entries, so the tag is set
    /// for them up front.
    /// </summary>
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Upgrade Tag", 'OnGetPerCompanyUpgradeTags', '', false, false)]
    local procedure RegisterPerCompanyTags(var PerCompanyUpgradeTags: List of [Code[250]])
    begin
        PerCompanyUpgradeTags.Add(EndpointFailureKeysTag());
    end;
}
