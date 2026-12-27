#!/usr/bin/env python3
"""Create the Xcode project for Deep Personal, or for TestFlight and the App Store.

The normal project, sources, and entitlements stay intact. Regenerating replaces
only the generated files. Keep local signing settings in your own copy.

Both variants have Deep and its DeepLockScreen extension.

By default the project is for a free Apple Account, so neither target has any
entitlement. The Live Activity, the Start Focus widget and the Control Center
button need none. The timer and pickup widgets do: they read a snapshot from an
App Group, so they are left out along with Screen Time (DEEP_PERSONAL and
DEEP_NO_SCREEN_TIME).

With --store every widget ships. Only Screen Time is left out, because Apple
has to approve Family Controls before an app may be distributed with it
(DEEP_STORE and DEEP_NO_SCREEN_TIME).
"""
import argparse
import json
from pathlib import Path
import plistlib
import subprocess
from xml.etree import ElementTree as ET

parser = argparse.ArgumentParser(description="Prepare DeepPersonal.xcodeproj")
parser.add_argument("--store", action="store_true", help="prepare the TestFlight and App Store variant")
store = parser.parse_args().store

ios = Path(__file__).resolve().parents[1]
full = ios / "Deep.xcodeproj"
out = ios / "DeepPersonal.xcodeproj"
project = json.loads(subprocess.check_output([
    "plutil", "-convert", "json", "-o", "-", str(full / "project.pbxproj")
]))
objects = project["objects"]
root = objects[project["rootObject"]]
app_id, = [k for k in root["targets"] if objects[k]["name"] == "Deep"]
app = objects[app_id]
widget_id, = [k for k in root["targets"] if objects[k]["name"] == "DeepLockScreen"]
targets = [app_id, widget_id]
root["targets"] = targets
attributes = root["attributes"]["TargetAttributes"]
root["attributes"]["TargetAttributes"] = {k: attributes[k] for k in targets if k in attributes}
app["dependencies"] = [k for k in app["dependencies"] if objects[k]["target"] in targets]
built = [objects[k]["productReference"] for k in targets]
omitted = {"AppBlocking.swift", "FocusShieldStore.swift"}
for phase in (objects[k] for k in app["buildPhases"]):
    if phase["isa"] == "PBXSourcesBuildPhase":
        phase["files"] = [k for k in phase["files"] if objects[objects[k]["fileRef"]]["path"] not in omitted]
    elif phase["isa"] == "PBXCopyFilesBuildPhase":
        phase["files"] = [k for k in phase["files"] if objects[k]["fileRef"] in built]

groups = {"Core", "Deep", "Shared", "Config", "LockScreen"}
configuration = {"App-Info.plist", "LockScreen-Info.plist"} | ({"PickupWidget.entitlements"} if store else set())
personal_info = {"App-Info.plist": "Personal-Info.plist", "LockScreen-Info.plist": "Personal-LockScreen-Info.plist"}
main = objects[root["mainGroup"]]
products = root["productRefGroup"]
main["children"] = [k for k in main["children"] if k == products or objects[k].get("path") in groups]
objects[products]["children"] = built
for key in main["children"]:
    group = objects[key]
    if key == products:
        continue
    if group["path"] == "Config":
        group["children"] = [k for k in group["children"] if objects[k]["path"] in configuration]
        if not store:
            for info_ref in group["children"]:
                objects[info_ref]["path"] = personal_info[objects[info_ref]["path"]]
    else:
        group["children"] = [k for k in group["children"] if objects[k]["path"] not in omitted]

def settings(owner):
    for key in objects[owner["buildConfigurationList"]]["buildConfigurations"]:
        yield objects[key]["buildSettings"]

for config in settings(root):
    config["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] += " DEEP_NO_SCREEN_TIME " + ("DEEP_STORE" if store else "DEEP_PERSONAL")
    if store:
        config["DEEP_BUNDLE_IDENTIFIER"] = "dev.deepfocus.app"
    else:
        config.pop("DEEP_APP_GROUP")
        config["DEEP_BUNDLE_IDENTIFIER"] = "dev.deepfocus.personal.t$(DEVELOPMENT_TEAM)"
for target in targets:
    for config in settings(objects[target]):
        if store:
            # The App Group shares the widget's snapshot. It needs no approval.
            config["CODE_SIGN_ENTITLEMENTS"] = "Config/PickupWidget.entitlements"
        else:
            config.pop("CODE_SIGN_ENTITLEMENTS")
            config["INFOPLIST_FILE"] = "Config/" + personal_info[Path(config["INFOPLIST_FILE"]).name]

# Only emit reachable objects. Neither project may refer to Screen Time or tests,
# and the personal one has no capabilities at all.
kept = {}
def visit(value):
    if isinstance(value, dict):
        for item in value.values():
            visit(item)
    elif isinstance(value, list):
        for item in value:
            visit(item)
    elif isinstance(value, str) and value in objects and value not in kept:
        kept[value] = objects[value]
        visit(kept[value])
visit(project["rootObject"])
project["objects"] = kept
contents = plistlib.dumps(project)
unwanted = [b"DeepFocusMonitor", b"FocusShield.entitlements", b".xctest", b"AppBlocking.swift"]
if not store:
    unwanted += [b".entitlements", b"DEEP_APP_GROUP"]
for forbidden in unwanted:
    if forbidden in contents:
        raise ValueError("Unexpected target dependency " + repr(forbidden))
if not store:
    info = plistlib.loads((ios / "Config/App-Info.plist").read_bytes())
    del info["DeepAppGroup"]
    info["CFBundleDisplayName"] = "Deep Personal"
    (ios / "Config/Personal-Info.plist").write_bytes(plistlib.dumps(info))
    info = plistlib.loads((ios / "Config/LockScreen-Info.plist").read_bytes())
    del info["DeepAppGroup"]
    (ios / "Config/Personal-LockScreen-Info.plist").write_bytes(plistlib.dumps(info))
scheme = ET.parse(full / "xcshareddata/xcschemes/Deep.xcscheme")
scheme.getroot().find("TestAction/Testables").clear()
for reference in scheme.iter("BuildableReference"):
    if reference.get("BlueprintIdentifier") != app_id:
        raise ValueError("Unexpected buildable in the scheme")
    reference.set("ReferencedContainer", "container:DeepPersonal.xcodeproj")
schemes = out / "xcshareddata/xcschemes"
schemes.mkdir(exist_ok=True, parents=True)
scheme.write(schemes / "Deep.xcscheme", encoding="utf-8", xml_declaration=True)
(out / "project.pbxproj").write_bytes(contents)
print("Prepared", out, "for TestFlight and the App Store" if store else "for a Personal Team")
