#!/usr/bin/env python3
"""Read the entry tables through the apps' read-only API pages.

Usage: bc-entries.py <entitySet> [--filter "<OData filter>"] [--orderby "<field> [desc]"]
                     [--top N] [--select a,b] [--json] [--width N]

Entity sets (api/bryana/<group>/v1.0):
  alvysSalesEntries   page 80849, table "BAASI Alvys Sales Entry"  (Alvys Sales Integration)
  alvysDeductions     page 80848, table "BAASI Alvys Deduction"    (Alvys Sales Integration)
  fleetrockEntries    page 80049, table "FRI Import/Export Entry"  (Fleetrock Integration)
Any other set under api/bryana needs --group.

BC_ENV and BC_COMPANY are required (no default, so Production is never read by accident).
Read-only: only GET requests. Prints a table cut to --width characters per cell, or with
--json the full rows as a JSON array. The row count goes to stderr.

Examples:
  BC_ENV=MCSandbox_Dec_21_2026 BC_COMPANY="Alvy's Test" Tools/bc-entries.py alvysSalesEntries \\
      --filter "errorMessage ne ''" --orderby "entryNo desc" --top 20 --select entryNo,systemCreatedAt,errorMessage
  ... Tools/bc-entries.py alvysDeductions --filter "settlementPosted eq false and isPaid eq true" --json
"""
import argparse
import json
import os
import sys
import urllib.parse

import requests
from bc_auth import TENANT_ID, get_access_token

API_HOST = "https://api.businesscentral.dynamics.com/v2.0"
API_PUBLISHER = "bryana"
API_VERSION = "v1.0"
ENTITY_GROUPS = {
    "alvysSalesEntries": "alvys",
    "alvysDeductions": "alvys",
    "fleetrockEntries": "fleetrock",
}
PAGE_SIZE = 5000
REQUEST_TIMEOUT_S = 300
DEFAULT_CELL_WIDTH = 60


def required_env(name):
    value = os.environ.get(name, "")
    if not value:
        sys.exit(f"ERROR: environment variable {name} is not set.")
    return value


def fail(resp, what):
    hint = ""
    if resp.status_code == 404:
        hint = (" A page published moments ago can 404 for about 30-45 s; otherwise check that the"
                " app version with this page is installed in the environment.")
    sys.exit(f"ERROR: {what} failed (HTTP {resp.status_code}).{hint}\n{resp.text[:2000]}")


def company_id(session, env, company):
    url = f"{API_HOST}/{TENANT_ID}/{env}/api/v2.0/companies"
    params = {"$filter": "name eq '{}'".format(company.replace("'", "''"))}
    r = session.get(url, params=params, timeout=REQUEST_TIMEOUT_S)
    if r.status_code != 200:
        fail(r, "company lookup")
    rows = r.json().get("value", [])
    if not rows:
        sys.exit(f"ERROR: company '{company}' not found in {env}.")
    return rows[0]["id"]


def read_rows(session, url, params, top):
    rows = []
    query = "?" + urllib.parse.urlencode(params, quote_via=urllib.parse.quote) if params else ""
    next_url = url + query
    while next_url:
        r = session.get(next_url, timeout=REQUEST_TIMEOUT_S)
        if r.status_code != 200:
            fail(r, "read")
        body = r.json()
        rows.extend(body.get("value", []))
        if top is not None and len(rows) >= top:
            return rows[:top]
        next_url = body.get("@odata.nextLink")
    return rows


def cell(value, width):
    text = "" if value is None else str(value)
    text = text.replace("\r", " ").replace("\n", " ").replace("\t", " ")
    return text if len(text) <= width else text[:width - 3] + "..."


def print_table(rows, columns, width):
    if not rows:
        return
    columns = columns or [c for c in rows[0] if not c.startswith("@odata")]
    print("\t".join(columns))
    for row in rows:
        print("\t".join(cell(row.get(c), width) for c in columns))


def main():
    parser = argparse.ArgumentParser(description="Read the Alvys/Fleetrock entry API pages.")
    parser.add_argument("entity_set")
    parser.add_argument("--filter", help="OData $filter, e.g. \"entryNo gt 100\"")
    parser.add_argument("--orderby", help="OData $orderby, e.g. \"entryNo desc\"")
    parser.add_argument("--top", type=int, help="stop after N rows")
    parser.add_argument("--select", help="comma-separated field names")
    parser.add_argument("--group", help="API group for an entity set not in the built-in list")
    parser.add_argument("--json", action="store_true", help="print the rows as a JSON array")
    parser.add_argument("--width", type=int, default=DEFAULT_CELL_WIDTH, help="table cell width")
    args = parser.parse_args()

    group = args.group or ENTITY_GROUPS.get(args.entity_set)
    if not group:
        sys.exit(f"ERROR: unknown entity set '{args.entity_set}' (known: {', '.join(ENTITY_GROUPS)});"
                 " pass --group for another one.")
    env = required_env("BC_ENV")
    company = required_env("BC_COMPANY")

    session = requests.Session()
    # Python requests on this machine fails to decode large brotli BC responses.
    session.headers.update({
        "Authorization": f"Bearer {get_access_token(interactive=False)}",
        "Accept": "application/json",
        "Accept-Encoding": "gzip",
        "Prefer": f"odata.maxpagesize={PAGE_SIZE}",
    })

    url = (f"{API_HOST}/{TENANT_ID}/{env}/api/{API_PUBLISHER}/{group}/{API_VERSION}"
           f"/companies({company_id(session, env, company)})/{args.entity_set}")
    params = {}
    if args.filter:
        params["$filter"] = args.filter
    if args.orderby:
        params["$orderby"] = args.orderby
    if args.select:
        params["$select"] = args.select
    if args.top is not None:
        params["$top"] = str(args.top)

    rows = read_rows(session, url, params, args.top)
    if args.json:
        print(json.dumps(rows, indent=1, default=str))
    else:
        columns = [c.strip() for c in args.select.split(",")] if args.select else None
        print_table(rows, columns, args.width)
    print(f"{len(rows)} row(s) from {args.entity_set} in {env} / {company}", file=sys.stderr)


if __name__ == "__main__":
    main()
