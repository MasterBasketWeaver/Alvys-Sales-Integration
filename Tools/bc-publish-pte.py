#!/usr/bin/env python3
"""Compile an AL project and install it as a per-tenant extension (PTE).

Usage: bc-publish-pte.py <project-path>
       bc-publish-pte.py --app <file.app> [--keep-dir <project>/output]
       Add --force-sync to allow destructive schema changes (removed fields), which drops their data.
       Add --define SYMBOLS (comma-separated) to compile with those preprocessor symbols defined.

In Production the Alvys job queue entries in Texas Transportation Group are set On Hold
(bc-job-queue.py hold) before the upload and back to Ready once the deployment has completed. If
the deployment fails they stay On Hold, so the old version doesn't run half-upgraded jobs; resume
them with `BC_ENV=Production bc-job-queue.py resume` once the app is installed.

--app uploads an already-built .app as it is, without compiling. BC refuses a different file under an
app id + version it has received before, so re-installing a version elsewhere (another environment)
has to use the exact file that was uploaded the first time. Every uploaded build is kept read-only
in the project's output/ (see bc_keep_build.py); a compile whose result differs from a kept build of
the same version stops before uploading.

The dev endpoint (bc-publish.sh) cannot replace a PTE, so this goes through the automation API's
extensionUpload instead and waits for the deployment to finish. A PTE upload is refused unless its
version is higher than the one installed. A dev-published copy of the same app has to be
uninstalled and unpublished first, and this does that rather than failing on it.

The deployment status gives no error text when it fails; read it from page 2508 (Extension
Deployment Status) -> the row -> Summary "View Details".
"""
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import zipfile

import requests

from bc_auth import get_access_token
from bc_keep_build import keep_build
from project_paths import TOOLS

TENANT = "0b8281e8-7af6-4870-bd74-03d5eed3e4a0"
ENV = os.environ.get("BC_ENV", "MCSandbox_Dec_21_2026")
COMPANY = os.environ.get("BC_COMPANY", "Alvy's Test")
ROOT = f"https://api.businesscentral.dynamics.com/v2.0/{TENANT}/{ENV}"
ALC = "/home/bryan/.vscode/extensions/ms-dynamics-smb.al-17.0.2273547/bin/linux/alc"


held_job_queues = False


def die(msg, resp=None):
    print(f"ERROR: {msg}")
    if resp is not None:
        print(f"  HTTP {resp.status_code}: {resp.text[:1500]}")
    if held_job_queues:
        print("The Texas Transportation Group Alvys job queue entries are still On Hold. Once the app is "
              f"installed, run: BC_ENV={ENV} {os.path.join(TOOLS, 'bc-job-queue.py')} resume")
    sys.exit(1)


def job_queues(action):
    r = subprocess.run([sys.executable, "-u", os.path.join(TOOLS, "bc-job-queue.py"), action], env={**os.environ, "BC_ENV": ENV})
    return r.returncode == 0


def manifest_of_app(path):
    # A .app is a 40-byte header followed by a zip whose NavxManifest.xml names the app.
    with open(path, "rb") as f:
        data = f.read()
    xml = zipfile.ZipFile(io.BytesIO(data[40:])).read("NavxManifest.xml").decode("utf-8-sig")
    app = re.search(r"<App\s[^>]*>", xml).group(0)
    attr = lambda name: re.search(rf'\b{name}="([^"]*)"', app).group(1)
    return {"id": attr("Id"), "name": attr("Name"), "publisher": attr("Publisher"), "version": attr("Version")}


force_sync = "--force-sync" in sys.argv
if force_sync:
    sys.argv.remove("--force-sync")
defines = ""
if "--define" in sys.argv:
    i = sys.argv.index("--define")
    defines = sys.argv[i + 1]
    del sys.argv[i:i + 2]
keep_dir = None
if "--keep-dir" in sys.argv:
    i = sys.argv.index("--keep-dir")
    keep_dir = sys.argv[i + 1]
    del sys.argv[i:i + 2]

if len(sys.argv) > 2 and sys.argv[1] == "--app":
    app_file = os.path.abspath(sys.argv[2])
    manifest = manifest_of_app(app_file)
    print(f"[1/4] Using {os.path.basename(app_file)} as built (no compile)")
else:
    project = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "App")
    manifest = json.load(open(os.path.join(project, "app.json")))
    name = f"{manifest['publisher']}_{manifest['name']}_{manifest['version']}.app"
    # A build with defines (the PRODUCTION test build) has the same name and version as the plain one.
    keep_dir = keep_dir or os.path.join(project, "output", *([defines.replace(",", "_").lower()] if defines else []))
    if os.path.isfile(os.path.join(keep_dir, name)):
        app_file = os.path.join(keep_dir, name)
        print(f"[1/4] Using the kept build of {manifest['version']} (no compile); raise the version to upload new code")
    else:
        app_file = os.path.join(tempfile.mkdtemp(), name)
        print(f"[1/4] Compiling {manifest['name']} {manifest['version']}{f' with {defines}' if defines else ''}...")
        subprocess.run([ALC, f"/project:{project}", f"/packagecachepath:{os.path.join(project, '.alpackages')}", f"/out:{app_file}"]
                       + ([f"/define:{defines}"] if defines else []), check=False)
        if not os.path.isfile(app_file):
            die("compilation failed; no .app produced")
app_file = keep_build(app_file, keep_dir)
version = tuple(int(p) for p in manifest["version"].split("."))
print(f"  {manifest['name']} {manifest['version']} -> {ENV} / {COMPANY}")

H = {"Authorization": f"Bearer {get_access_token(interactive=False)}"}
J = {**H, "Content-Type": "application/json"}

r = requests.get(f"{ROOT}/api/v2.0/companies?$filter=name eq '{COMPANY.replace(chr(39), chr(39) * 2)}'", headers=H, timeout=120)
if r.status_code != 200 or not r.json().get("value"):
    die(f"company '{COMPANY}' not found", r)
AUT = f"{ROOT}/api/microsoft/automation/v2.0/companies({r.json()['value'][0]['id']})"


def published():
    r = requests.get(f"{AUT}/extensions", headers=H, timeout=120)
    if r.status_code != 200:
        die("extension list", r)
    return [e for e in r.json()["value"] if e["id"] == manifest["id"]]


def wait_until(check, what, timeout_s=600):
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        if check():
            return
        time.sleep(10)
    die(f"timed out waiting for {what}")


print("[2/4] Checking what is installed...")
for ext in published():
    installed = (ext["versionMajor"], ext["versionMinor"], ext["versionBuild"], ext["versionRevision"])
    kind = ext["publishedAs"].strip()
    print(f"  {kind} {'.'.join(map(str, installed))}{' (installed)' if ext['isInstalled'] else ''}")
    if kind == "Dev":
        pkg = ext["packageId"]
        if ext["isInstalled"]:
            r = requests.post(f"{AUT}/extensions({pkg})/Microsoft.NAV.uninstall", headers=J, timeout=300)
            if r.status_code not in (200, 204):
                die("uninstalling the dev copy", r)
            wait_until(lambda: not any(e["packageId"] == pkg and e["isInstalled"] for e in published()), "the dev copy to uninstall")
        r = requests.post(f"{AUT}/extensions({pkg})/Microsoft.NAV.unpublish", headers=J, timeout=300)
        if r.status_code not in (200, 204):
            die("unpublishing the dev copy", r)
        wait_until(lambda: not any(e["packageId"] == pkg for e in published()), "the dev copy to unpublish")
        print("  dev copy uninstalled and unpublished")
    elif ext["isInstalled"] and installed >= version:
        die(f"{kind} {'.'.join(map(str, installed))} is installed; a PTE upload needs a higher version than that")

if ENV.lower() == "production":
    print("  Holding the Texas Transportation Group Alvys job queue entries...")
    held_job_queues = True
    if not job_queues("hold"):
        die("could not set the job queue entries On Hold; nothing was uploaded")

print("[3/4] Uploading...")
upload_settings = {"schedule": "Current version", "schemaSyncMode": "Force Sync" if force_sync else "Add"}
# An upload BC refuses leaves its record behind, the API cannot delete it, and its key is always 0,
# so creating another fails until the leftover is reused.
r = requests.get(f"{AUT}/extensionUpload", headers=H, timeout=120)
leftover = r.json().get("value", []) if r.status_code == 200 else []
if leftover:
    upload_id = leftover[0]["systemId"]
    r = requests.patch(f"{AUT}/extensionUpload({upload_id})", headers={**J, "If-Match": "*"}, json=upload_settings, timeout=120)
    if r.status_code not in (200, 204):
        die("reusing the leftover upload", r)
else:
    r = requests.post(f"{AUT}/extensionUpload", headers=J, json=upload_settings, timeout=120)
    if r.status_code not in (200, 201):
        die("creating the upload", r)
    upload_id = r.json()["systemId"]
with open(app_file, "rb") as f:
    r = requests.patch(f"{AUT}/extensionUpload({upload_id})/extensionContent",
                       headers={**H, "Content-Type": "application/octet-stream", "If-Match": "*"}, data=f.read(), timeout=600)
if r.status_code not in (200, 204):
    die("sending the .app", r)
r = requests.post(f"{AUT}/extensionUpload({upload_id})/Microsoft.NAV.upload", headers=J, timeout=600)
if r.status_code not in (200, 204):
    die("starting the deployment", r)

print("[4/4] Waiting for the deployment...")
wanted = ".".join(map(str, version))
deadline = time.time() + 1200
while time.time() < deadline:
    time.sleep(15)
    r = requests.get(f"{AUT}/extensionDeploymentStatus", headers=H, timeout=120)
    rows = [d for d in r.json().get("value", []) if d.get("name") == manifest["name"] and d.get("appVersion") == wanted]
    if rows:
        status = rows[0]["status"]
        print(f"  {status}")
        if status == "Completed":
            break
        if status == "Failed":
            die("deployment failed; see page 2508 -> the row -> Summary 'View Details' for why")
else:
    die("timed out waiting for the deployment")

if held_job_queues:
    print("  Setting the Texas Transportation Group Alvys job queue entries back to Ready...")
    if not job_queues("resume"):
        die("the app is installed, but the job queue entries could not all be set back to Ready")
    held_job_queues = False

for ext in published():
    if ext["isInstalled"]:
        print(f"Installed: {ext['publishedAs'].strip()} {ext['versionMajor']}.{ext['versionMinor']}.{ext['versionBuild']}.{ext['versionRevision']}")
