table 80800 "BAASI Alvys Sales Setup"
{
    Caption = 'Alvys Sales Setup';
    DataClassification = CustomerContent;
    DrillDownPageId = "BAASI Alvys Sales Setup";
    LookupPageId = "BAASI Alvys Sales Setup";

    fields
    {
        field(1; "Primary Key"; Code[1])
        {
            DataClassification = CustomerContent;
            Editable = false;
        }
        field(2; "Integration URL"; Text[1024])
        {
            DataClassification = CustomerContent;
            Tooltip = 'The URL for the Alvys Integration API.';
        }
        field(3; "Client ID"; Text[100])
        {
            DataClassification = CustomerContent;
            Tooltip = 'The Client ID used to authenticate with the Alvys API.';
        }
        field(4; "Client Secret"; Text[250])
        {
            DataClassification = CustomerContent;
            Tooltip = 'The Client Secret used to authenticate with the Alvys API.';
        }
        field(5; "Access Token"; Blob)
        {
            DataClassification = CustomerContent;
        }
        field(6; "Access Token Expiry Date"; DateTime)
        {
            DataClassification = CustomerContent;
            Editable = false;
            Tooltip = 'The date and time that the stored access token expires.';
        }
        // field(8; "Entity Code Dimension"; Code[20])
        // {
        //     DataClassification = CustomerContent;
        //     TableRelation = Dimension.Code;
        //     Tooltip = 'The dimension whose value is used as the entity code when calling the Alvys API.';
        // }
        field(9; "Driver Code Dimension"; Code[20])
        {
            DataClassification = CustomerContent;
            TableRelation = Dimension.Code;
            Tooltip = 'The dimension that Alvys drivers are imported into, one dimension value per driver, coded by the driver''s name.';

            trigger OnValidate()
            var
                FleetrockSetup: Record "FRI Fleetrock Setup";
            begin
                if FleetrockSetup.Get() then
                    CheckDimensionsDiffer(Rec."Driver Code Dimension", FleetrockSetup."Truck Dimension Code");
            end;
        }
        field(10; "Enabled"; Boolean)
        {
            DataClassification = CustomerContent;
            Tooltip = 'Specifies if the integration is enabled or not.';
        }
        field(11; "Bal. Account No."; Code[20])
        {
            DataClassification = CustomerContent;
            TableRelation = "G/L Account"."No." where(Blocked = const(false), "Direct Posting" = const(true));
            Tooltip = 'The G/L account the payment side of a settled deduction is posted to.';
        }
        field(12; "Payment Journal Template"; Code[10])
        {
            DataClassification = CustomerContent;
            TableRelation = "Gen. Journal Template".Name;
            Tooltip = 'The journal template a settled deduction is imported to.';

            trigger OnValidate()
            begin
                // The batch is only meaningful under the template it belongs to, so a template
                // change leaves the batch to be picked again rather than pointing at nothing.
                if Rec."Payment Journal Template" <> xRec."Payment Journal Template" then
                    Rec."Payment Journal Batch" := '';
            end;
        }
        field(13; "Payment Journal Batch"; Code[10])
        {
            DataClassification = CustomerContent;
            TableRelation = "Gen. Journal Batch".Name where("Journal Template Name" = field("Payment Journal Template"));
            Tooltip = 'The journal batch a settled deduction is imported to.';
        }
        field(14; "Auto-Post Deductions"; Boolean)
        {
            DataClassification = CustomerContent;
            Tooltip = 'Specifies whether the payment journal batch is posted as soon as a settled deduction imported into it.';
        }
        field(15; "Deduction Cutoff Date"; Date)
        {
            Caption = 'Ignore Deductions Before';
            DataClassification = CustomerContent;
            Tooltip = 'Specifies a date before which deductions are left out of the settlement poll: Alvys is not searched for them, and they are not refreshed, linked to statements or applied, nor do they keep an inactive truck''s dimension value from being blocked. Deductions with no date are not affected. Leave it blank to include every deduction.';
        }
    }
    keys
    {
        key(PK; "Primary Key")
        {
            Clustered = true;
        }
    }

    trigger OnInsert()
    begin
        if Rec."Deduction Cutoff Date" = 0D then
            Rec."Deduction Cutoff Date" := InitialDeductionCutoffDate();
    end;

    /// <summary>
    /// The cutoff a setup starts with, chosen by the user: without one, a deduction that never
    /// settles in Alvys holds the start of every deduction search back for good.
    /// </summary>
    procedure InitialDeductionCutoffDate(): Date
    begin
        exit(20261001D);
    end;

    /// <summary>
    /// Gives the setup the initial cutoff when it has none. Returns whether it was set.
    /// </summary>
    internal procedure SetInitialDeductionCutoffDate(): Boolean
    begin
        if not Rec.Get() then
            exit(false);
        if Rec."Deduction Cutoff Date" <> 0D then
            exit(false);
        Rec."Deduction Cutoff Date" := InitialDeductionCutoffDate();
        Rec.Modify();
        exit(true);
    end;

    /// <summary>
    /// A driver imported into the truck dimension would be sent to Alvys as a truck number.
    /// </summary>
    procedure CheckDimensionsDiffer(DriverDimensionCode: Code[20]; TruckDimensionCode: Code[20])
    var
        FleetrockSetup: Record "FRI Fleetrock Setup";
    begin
        if (DriverDimensionCode <> '') and (DriverDimensionCode = TruckDimensionCode) then
            Error(SameDimensionErr, Rec.FieldCaption("Driver Code Dimension"), FleetrockSetup.FieldCaption("Truck Dimension Code"), FleetrockSetup.TableCaption());
    end;

    procedure SetAccessToken(NewAccessToken: Text)
    var
        OutStrm: OutStream;
    begin
        Clear(Rec."Access Token");
        if NewAccessToken = '' then
            exit;
        Rec."Access Token".CreateOutStream(OutStrm, TextEncoding::UTF8);
        OutStrm.WriteText(NewAccessToken);
    end;

    procedure GetAccessToken(): Text
    var
        InStrm: InStream;
        s: Text;
    begin
        Rec.CalcFields("Access Token");
        if not Rec."Access Token".HasValue() then
            exit('');
        Rec."Access Token".CreateInStream(InStrm, TextEncoding::UTF8);
        InStrm.ReadText(s);
        exit(s);
    end;

    procedure HasAccessToken(): Boolean
    begin
        Rec.CalcFields("Access Token");
        exit(Rec."Access Token".HasValue());
    end;

    var
        SameDimensionErr: Label '%1 and %2 in %3 cannot be the same dimension.', Comment = '%1 = Driver Code Dimension caption, %2 = Truck Dimension Code caption, %3 = Fleetrock Setup caption';
}
