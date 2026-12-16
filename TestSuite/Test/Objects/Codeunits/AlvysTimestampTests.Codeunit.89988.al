codeunit 89988 "BAASIT Alvys Timestamp Tests"
{
    // [FEATURE] [Alvys Sales Integration] [Deductions]
    //
    // Alvys sends timestamps in UTC with an explicit offset and up to seven fractional digits. "Alvys Created At"
    // was stored 8 hours late because the offset was dropped and the text read as Pacific time.

#if not PRODUCTION
    Subtype = Test;
    TestPermissions = Disabled;
#endif

#if not PRODUCTION
    [Test]
#endif
    procedure UtcOffsetWithSevenFractionDigitsIsReadAsUtc()
    begin
        Assert.AreEqual(Utc(2026, 12, 15, 16, 18, 53, 230), Parsed('2026-12-15T16:18:53.2300283+00:00'),
            'A +00:00 timestamp with seven fractional digits should be read as that UTC time.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure ZuluAndOtherOffsetsAreHonoured()
    begin
        Assert.AreEqual(Utc(2026, 12, 7, 16, 18, 14, 0), Parsed('2026-12-07T16:18:14Z'),
            'A Z timestamp should be read as UTC.');
        Assert.AreEqual(Utc(2026, 12, 7, 22, 18, 14, 0), Parsed('2026-12-07T16:18:14-06:00'),
            'A -06:00 timestamp should be read six hours later in UTC.');
        Assert.AreEqual(Utc(2026, 12, 7, 16, 18, 14, 120), Parsed('2026-12-07T16:18:14.12+00:00'),
            'A short fraction should be kept as is.');
    end;

#if not PRODUCTION
    [Test]
#endif
    procedure MissingOrBlankTimestampGivesNoDateTime()
    var
        JsonObj: JsonObject;
    begin
        Assert.AreEqual(0DT, AlvysSalesMgt.AlvysDateTime(JsonObj, 'CreatedAt'), 'A missing timestamp should give 0DT.');
        Assert.AreEqual(0DT, Parsed(''), 'A blank timestamp should give 0DT.');
    end;

    local procedure Parsed(Timestamp: Text): DateTime
    var
        JsonObj: JsonObject;
    begin
        JsonObj.Add('CreatedAt', Timestamp);
        exit(AlvysSalesMgt.AlvysDateTime(JsonObj, 'CreatedAt'));
    end;

    local procedure Utc(Year: Integer; Month: Integer; Day: Integer; Hour: Integer; Minute: Integer; Second: Integer; Millisecond: Integer): DateTime
    var
        Result: DateTime;
    begin
        Evaluate(Result, StrSubstNo('%1-%2-%3T%4:%5:%6.%7Z', Year, Pad(Month, 2), Pad(Day, 2), Pad(Hour, 2), Pad(Minute, 2),
            Pad(Second, 2), Pad(Millisecond, 3)), 9);
        exit(Result);
    end;

    local procedure Pad(Value: Integer; Width: Integer): Text
    begin
        exit(PadStr('', Width - StrLen(Format(Value)), '0') + Format(Value));
    end;

    var
        Assert: Codeunit "BAASIT Assert";
        AlvysSalesMgt: Codeunit "BAASI Alvys Sales Mgt.";
}
