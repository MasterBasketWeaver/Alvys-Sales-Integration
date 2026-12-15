permissionset 89950 "BAASIT Test Perms."
{
    Caption = 'Alvys Sales Integration Test Permissions';
    Assignable = true;
    Permissions = tabledata "BAASIT Test Result" = RIMD,
        tabledata "BAASIT Test Run" = RIMD,
        tabledata "BAASIT Held Job Queue Entry" = RIMD,
        tabledata "BAASIT E2E Run" = RIMD,
        tabledata "BAASIT E2E Stmt Case" = RIMD,
        tabledata "BAASIT E2E Stmt Leaf" = RIMD,
        tabledata "BAASI Alvys Sales Entry" = RD,
        tabledata "BAASI Alvys Deduction" = RID,
        tabledata "Sales Invoice Header" = R,
        table "BAASIT Test Result" = X,
        table "BAASIT Test Run" = X,
        table "BAASIT Held Job Queue Entry" = X,
        table "BAASIT E2E Run" = X,
        table "BAASIT E2E Stmt Case" = X,
        table "BAASIT E2E Stmt Leaf" = X,
        page "BAASIT Alvys Test Results" = X,
        page "BAASIT Alvys Test Run API" = X,
        page "BAASIT Alvys Test Result API" = X,
        // page "BAASIT Alvys Entry Cleanup API" = X,
        // page "BAASIT Alvys Ded. Seed API" = X,
        codeunit "BAASIT Alvys Sales Tests" = X,
        codeunit "BAASIT Fleetrock E2E Tests" = X,
        codeunit "BAASIT Fleetrock TZ Tests" = X,
        codeunit "BAASIT Fleetrock Paid Sync" = X,
        codeunit "BAASIT Alvys Dim Import Tests" = X,
        codeunit "BAASIT Fleetrock Match Tests" = X,
        codeunit "BAASIT Alvys Poll Fail Tests" = X,
        codeunit "BAASIT Settlement Doc No Tests" = X,
        codeunit "BAASIT Alvys Cutoff Tests" = X,
        codeunit "BAASIT Fail Settl Batch Commit" = X,
        codeunit "BAASIT RO Post Location" = X,
#if PRODUCTION
        codeunit "BAASIT Production Test Runner" = X,
        codeunit "BAASIT Test Dispatch" = X,
#else
        codeunit "BAASIT Alvys Test Runner" = X,
        codeunit "BAASIT Test Runner No Rollback" = X,
#endif
        codeunit "BAASIT Assert" = X,
        codeunit "BAASIT Test Mode" = X,
        codeunit "BAASIT Test Run Mgt." = X,
        codeunit "BAASIT Job Queue Hold" = X,
        codeunit "BAASIT Post Batch Diag" = X,
        codeunit "BAASIT Post Batch Diag Run" = X;
}
