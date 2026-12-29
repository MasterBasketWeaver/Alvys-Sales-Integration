# Tools/

Build, publish and BC-session tooling for the Alvys AL projects.

**Any new build/publish/automation script goes in this folder, not beside the AL projects.**

## Scripts

| Script | Purpose |
| --- | --- |
| `bc-publish.sh [project-path]` | Compile with `alc` and publish to the sandbox dev endpoint. Defaults to the App project. |
| `bc-publish-pte.py <project-path> [--force-sync] [--define SYMBOLS]` | Compile with `alc` (with `--define`, those preprocessor symbols), or reuse the kept build of that version in `<project>/output/` (`output/<symbols>/` with `--define`), and install as a per-tenant extension through the automation API's `extensionUpload`, uninstalling and unpublishing a dev copy of the same app first. Needs a version never uploaded before: BC refuses an app id + version it has already received, even after it was unpublished. Every uploaded build is kept there read-only; `--app <file> [--keep-dir DIR]` uploads a given build. In `Production` it sets the Alvys job queue entries in Texas Transportation Group On Hold before the upload and back to Ready once the install has succeeded; after a failed install they stay On Hold (resume with `bc-job-queue.py`). |
| `bc-job-queue.py show\|hold\|resume [--company NAME]` | Shows, holds or resumes the Alvys job queue entries (codeunits 80800..80849) in one company of `BC_ENV`, by default Texas Transportation Group, through page 672 in the web client (BC has no API for job queue entries). `hold` records the Ready entries it holds in `held-job-queues.json` in the project root, and `resume` sets only those back to Ready. |
| `bc-publish-tests-production.py [--force-sync]` | Build the test app with the `PRODUCTION` preprocessor symbol and install it as a PTE in `BC_ENV` (default `Production`). Regenerates codeunit "BAASIT Test Dispatch" from the `[Test]` procedures first; see *Testing in production* below. Remove it from Production again once the run is done. |
| `bc-token-race-test.py [--sessions N] [--rounds N]` | Refreshes the Alvys access token from several BC sessions at once through the test app's setup API page (89960) and reports any that fail. A save over a setup row another session had changed gave "Sorry, we just updated this page" and stopped the settlement poll's job queue entry in Production (2026-10-22). An AL test can't catch this: BC doesn't raise the conflict inside one transaction. |
| `bc-entries.py <entitySet> [--filter F] [--orderby O] [--top N] [--select a,b] [--json]` | Reads `alvysSalesEntries`, `alvysDeductions` or `fleetrockEntries` through the apps' read-only API pages (GET only, follows `@odata.nextLink`) in `BC_ENV` / `BC_COMPANY`, both required. Prints a table, or the full rows with `--json`. See *Reading the entry tables* below. |
| `bc-symbols.py [project-path]` | Download `.app` symbols into the project's `.alpackages`. Defaults to the App project. |
| `bc_auth.py` | OAuth device-code flow with a persistent token cache. `get_access_token()` is imported by the two scripts above. |
| `project_paths.py` | Resolves `TOOLS`, `REPO` and `PROJECT_ROOT`. Use it for anything kept out of git. |
| `alvys-e2e.py [manual\|jobqueue\|both\|resume\|reset] [--auto-post off\|on\|both]` | Drives the chained Fleetrock -> BC -> Alvys -> poll test, settling the deduction in the Alvys UI between phases. With no arguments it runs two chains: Manual poll with Fleetrock auto-post off, and Job Queue poll with it on. |
| `alvys-e2e-statements.py [7777\|TEST420]` | Statement-date chain: three repair orders on the truck, paid in the Alvys UI whole, split once and split twice over three pay periods, then checks each part's payment date in BC and the invoice/Fleetrock paid dates. Uses up three pay periods on the truck per run. |
| `alvys.py [--env test\|prod] [--ro] envs\|whoami\|get\|call\|ui` | Alvys from the command line against either organization: `whoami` shows the key's org and scopes, `get <path>` and `call <METHOD> <path> [json\|@file]` hit the public API, `ui [path]` opens app.alvys.com in that environment's profile and prints the page (screenshot in `tmp/`). In prod, writes need `--allow-prod-write`. |
| `alvys_env.py` | The Alvys environments: `test` (org TTG - Test, tt777) and `prod` (org Texas Transportation Group, ta597), each with its own keys and browser profile. `ALVYS_ENV` picks one (default `test`) and every Alvys tool follows it; the e2e scripts refuse `prod`, and API writes to `prod` need `ALVYS_ALLOW_PROD_WRITE=1`. |
| `alvys_api.py` | Alvys public API client (token, deduction reads, `wait_until_paid`) for the `ALVYS_ENV` organization; a token for any other org is refused. |
| `alvys_ui.py` | Playwright helpers for the Alvys web UI: `settle_truck_deductions` settles a truck's whole Open tab, `settle_rows` only the rows named, and `split_deduction` splits a row in two. An expired session signs itself back in from `cred` (`alvys-web-user`, `alvys-web-password`) and picks the `ALVYS_ENV` organization at Auth0's organization picker, since the login belongs to both. |
| `alvys-login.py [code]` | Signs the `ALVYS_ENV` profile (`.alvysprofile`, or `.alvysprofile-prod` for prod) in with an authenticator code, ticking "Remember this device for 30 days". Only needed when that 30 days lapses and Alvys asks for a code again, and not at all once the authenticator's setup key is stored as the `alvys-web-totp-secret` entry (then `alvys_ui` generates the code). app.alvys.com blocks headless Chromium (Cloudflare), so run the Alvys UI tools headed under `xvfb-run -a`. |
| `bc_session.py` | Shared Playwright helpers for the BC web client; re-authenticates automatically when the saved session expires. |
| `bc_browser.py`, `bc_click.py`, `bc_probe.py`, `bc_action_msg.py`, `bc_action_details.py`, `bc_err_probe.py`, `bc_err_copy.py` | Ad-hoc helpers for driving and inspecting BC pages while debugging. |
| `.upload_server.py` | Small HTTP upload server, writing into the project root. |

## Paths

Scripts live in the repo, but the things they read that must **not** be version controlled —
the `.bcprofile`, `.alvysprofile` and `.alvysprofile-prod` browser profiles and any
screenshots they write — live in the project root *above* the
repository. Import `PROJECT_ROOT` from `project_paths.py` for those rather than deriving a
path from `__file__`; `REPO` in the same module is where the AL projects are. The MSAL token
cache is the Tanager tooling's, `~/work/clients/tanager/bc_token_cache.bin` (`BC_TOKEN_CACHE`
overrides it).

BC, Alvys and Fleetrock passwords and API keys are in `cred` (`~/.local/bin/cred`), read through
`bc_session.cred_get`: `alvys-web-user` / `alvys-web-password` for app.alvys.com,
`alvys-api-rw-client-id` / `-secret` (read-write) and `alvys-api-ro-*` (read-only) for the test
Alvys org's API, `alvys-prod-argo-client-id` / `-secret` (the "Argo Analytics AI" key) for the
production org's, `tanager-bc-user` / `tanager-bc-password` (bcadmin@dd-transport.com, shared with
the Tanager tooling in `~/work/clients/tanager`) for the BC web sign-in, and
`fleetrock-test-customer-*` / `fleetrock-test-vendor-*` (`-user`, `-password`, `-api-key`) for
test.fleetrock.com. `fleetrock-customer-*`, `fleetrock-vendor-*` and `fleetrock-admin-*` are the
www.fleetrock.com accounts.

## Reading the entry tables

Alvys Sales Integration 27.0.1.6 and Fleetrock Integration 27.0.1.9 ship read-only API pages for their
entry tables, so scripts read them directly instead of through a temporary page web service (page 810):

| Entity set | Page | Table | URL under `https://api.businesscentral.dynamics.com/v2.0/{tenant}/{env}/` |
| --- | --- | --- | --- |
| `alvysSalesEntries` | 80849 "BAASI Alvys Sales Entry API" | "BAASI Alvys Sales Entry" | `api/bryana/alvys/v1.0/companies({companyId})/alvysSalesEntries` |
| `alvysDeductions` | 80848 "BAASI Alvys Deduction API" | "BAASI Alvys Deduction" | `api/bryana/alvys/v1.0/companies({companyId})/alvysDeductions` |
| `fleetrockEntries` | 80049 "FRI Import/Export Entry API" | "FRI Import/Export Entry" | `api/bryana/fleetrock/v1.0/companies({companyId})/fleetrockEntries` |

Each page carries the fields its list page shows (camelCase, e.g. `entryNo`, `errorMessage`,
`settlementPosted`) plus `systemId` (the key), `systemCreatedAt` and `systemModifiedAt`; the Alvys
Sales Entry blobs come as text in `requestBody` and `errorStack`. Filter and sort on the server:

    BC_ENV=MCSandbox_Dec_21_2026 BC_COMPANY="Alvy's Test" Tools/bc-entries.py alvysSalesEntries \
        --filter "errorMessage ne ''" --orderby "entryNo desc" --top 20 --select entryNo,systemCreatedAt,errorMessage

An environment only has these pages once those app versions are installed there. Until they are
released to Production, reading these tables in Production still needs a temporary page web service
(page 810, `ZZClaude_<Name>`, deleted again afterwards; see `~/work/CLAUDE.md`).

## Testing

The test scripts (`bc-run-tests.py`, `alvys-e2e.py`, `alvys-e2e-statements.py`) run in the company
**Alvy's Test**; set `BC_COMPANY` to run them elsewhere (e.g. `Texas Transportation Group`), as
`BC_ENV` does for the environment.

Publish the test app, then run `bc-run-tests.py`. It posts to the test-run API page (89952),
which runs the suite synchronously, and prints the summary plus per-method detail read back from
the test-result API page (89953). `--keep-data` runs without rollback, leaving the documents in
BC and the repair order and deduction in Fleetrock and Alvys for inspection.

**Always run the suite through this script, not the web client.** Page 89951 "Alvys Test Results"
and its **Run Tests** action still exist for interactive use, but driving it with Playwright is
slow, needs a rendered session, and reports results only as a screenshot. Likewise, don't
reintroduce the old Playwright drivers for the AL Test Tool (page 130401).

Nothing external seeds, adjusts or inspects the data before or after a run.

To read or edit the Alvys Sales Setup from a script, use the test app's setup API page (89960):
`GET`/`PATCH .../api/bryana/alvys/v1.0/companies({companyId})/alvysSalesSetups({id})`, and `POST
...alvysSalesSetups({id})/Microsoft.NAV.refreshAccessToken` for the card's Refresh Access Token.
`clientSecret` is write-only (always reads back blank; `clientSecretSet` says whether one is stored).

## Testing in production

Business Central runs `Subtype = Test` and `TestRunner` codeunits only in sandboxes; in a production
environment the run fails with *Test Automation is not enabled on this system*, and Microsoft's test
framework (Library Assert and the rest) is not meant to be installed there. The test app therefore has
one source and two builds, chosen with the `PRODUCTION` preprocessor symbol (`alc /define:PRODUCTION`,
which `bc-publish-tests-production.py` passes):

- The test codeunits wrap `Subtype = Test`, `TestPermissions` and each `[Test]` attribute in
  `#if not PRODUCTION`, so in production they are ordinary codeunits with the same test bodies.
- Assertions go through codeunit "BAASIT Assert" in both builds, and expected errors are checked with
  `[TryFunction]` wrappers rather than `asserterror`, so neither build depends on the test framework.
- The three test runners exist only in the sandbox build. In production, `TestRunMgt` runs the same
  codeunit lists through "BAASIT Production Test Runner", which runs each method in its own
  `Codeunit.Run` and logs it to the same result table, so `bc-run-tests.py` works unchanged
  (`BC_ENV=Production`).
- A passing method is rolled back by ending in an error, which is finer than the sandbox's
  per-codeunit isolation, but anything a test commits stays in the company. `--keep-data` skips the
  rollback as it does in the sandbox.

Don't leave the test app in Production: once the run is done, uninstall and unpublish it (automation
API `extensions({packageId})/Microsoft.NAV.uninstall`, then `Microsoft.NAV.unpublish`).

Add a test as usual, with the `#if not PRODUCTION` / `[Test]` / `#endif` lines around its attribute;
the dispatch codeunit is regenerated on the next production publish. Give each production upload its
own version: BC refuses a different file under an app id + version it has already received.

