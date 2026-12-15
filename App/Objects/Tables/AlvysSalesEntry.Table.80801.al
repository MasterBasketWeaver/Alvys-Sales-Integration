table 80801 "BAASI Alvys Sales Entry"
{
    Caption = 'Alvys Sales Entry';
    DataClassification = CustomerContent;
    DrillDownPageId = "BAASI Alvys Sales Entries";
    LookupPageId = "BAASI Alvys Sales Entries";

    fields
    {
        field(1; "Entry No."; Integer)
        {
            Editable = false;
        }
        field(3; "Document Type"; Enum "BAASI Alvys Entry Doc. Type")
        {
            Editable = false;
        }
        field(4; "Document No."; Code[20])
        {
            Editable = false;
        }
        field(5; URL; Text[1024])
        {
            Editable = false;
        }
        field(6; Method; Text[20])
        {
            Editable = false;
        }
        field(7; "Request Body"; Blob)
        {
        }
        field(8; Response; Text[2048])
        {
            Editable = false;
        }
        field(9; "Error Message"; Text[512])
        {
            Editable = false;
        }
        field(10; "Error Stack"; Blob) { }
        field(11; "Created By"; Code[50])
        {
            Editable = false;
            FieldClass = FlowField;
            CalcFormula = Lookup(User."User Name" where("User Security ID" = field(SystemCreatedBy)));
        }
        field(12; Direction; Enum "BAASI Alvys Entry Direction")
        {
            Editable = false;
            Tooltip = 'Whether the entry logs a request Business Central sent to Alvys, or one Alvys sent to Business Central.';
        }
        field(13; "Deduction Id"; Text[50])
        {
            Editable = false;
            Tooltip = 'The Alvys deduction a settlement entry was logged for.';
        }
        // What a repeated failure is recognised by: the error text cannot be, as an Alvys 500 carries
        // a new trace id every time.
        field(14; "Failure Key"; Text[250])
        {
            Editable = false;
            Tooltip = 'The Alvys call that failed, as its method and address without the query string. Further failures of the same call are counted on this entry until the call works again.';
        }
        field(15; "Failure Count"; Integer)
        {
            Editable = false;
            BlankZero = true;
            Tooltip = 'How many times the call or settlement has failed in a row since this entry was logged. Repeats are counted here rather than logged as new entries.';
        }
        field(16; "Last Failed At"; DateTime)
        {
            Editable = false;
            Tooltip = 'The date and time of the latest failure counted on this entry.';
        }
        field(17; "Resolved At"; DateTime)
        {
            Editable = false;
            Tooltip = 'The date and time the failed call first worked again. Blank while it is still failing. A failure after this starts a new entry.';
        }
    }

    keys
    {
        key(PK; "Entry No.")
        {
            Clustered = true;
        }
        key(K1; Direction) { }
        key(K2; "Deduction Id") { }
        key(K3; "Failure Key", "Resolved At") { }
    }


    procedure SetRequestBody(RequestBody: Text)
    var
        OutStrm: OutStream;
    begin
        Clear(Rec."Request Body");
        if RequestBody = '' then
            exit;
        Rec."Request Body".CreateOutStream(OutStrm, TextEncoding::UTF8);
        OutStrm.WriteText(RequestBody);
    end;

    procedure GetRequestBody(): Text
    var
        InStrm: InStream;
        s: Text;
    begin
        Rec.CalcFields("Request Body");
        if not Rec."Request Body".HasValue() then
            exit('');
        Rec."Request Body".CreateInStream(InStrm, TextEncoding::UTF8);
        InStrm.ReadText(s);
        exit(s);
    end;

    procedure SetErrorStack(ErrorStack: Text)
    var
        OutStrm: OutStream;
    begin
        Clear(Rec."Error Stack");
        if ErrorStack = '' then
            exit;
        Rec."Error Stack".CreateOutStream(OutStrm, TextEncoding::UTF8);
        OutStrm.WriteText(ErrorStack);
    end;

    procedure GetErrorStack(): Text
    var
        InStrm: InStream;
        s: Text;
    begin
        Rec.CalcFields("Error Stack");
        if not Rec."Error Stack".HasValue() then
            exit('');
        Rec."Error Stack".CreateInStream(InStrm, TextEncoding::UTF8);
        InStrm.ReadText(s);
        exit(s);
    end;


    procedure DisplayErrorMessage()
    var
        Lines: List of [Text];
        Line, ErrorStackText : Text;
        ErrorStack: TextBuilder;
    begin
        ErrorStackText := Rec.GetErrorStack();
        if ErrorStackText <> '' then begin
            ErrorStack.AppendLine(Rec."Error Message");
            ErrorStack.AppendLine('');
            ErrorStack.AppendLine('Error Stack:');
            if ErrorStackText.Contains('\') then begin
                Lines := ErrorStackText.Split('\');
                foreach Line in Lines do
                    if Line <> '' then
                        ErrorStack.AppendLine(Line);
            end else
                ErrorStack.AppendLine(ErrorStackText);
            Message(ErrorStack.ToText());
        end else
            Message(Rec."Error Message");
    end;
}
