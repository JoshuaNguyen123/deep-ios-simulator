#!/usr/bin/env python3
"""Create a single-app Xcode project that can be signed with a Personal Team.

The normal project, sources, and entitlements stay intact. Regenerating replaces
only the three generated files. Keep local signing settings in your own copy.

With --store, the same single app is prepared for TestFlight and the App Store:
named Deep, and built with DEEP_STORE, which leaves out what only a sideloaded
copy needs (checking GitHub for builds, the SideStore source link).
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
root["targets"] = [app_id]
root["attributes"]["TargetAttributes"] = {app_id: root["attributes"]["TargetAttributes"][app_id]}
app["dependencies"] = []
app["buildPhases"] = [k for k in app["buildPhases"] if objects[k]["isa"] != "PBXCopyFilesBuildPhase"]
omitted = {"AppBlocking.swift", "FocusShieldStore.swift", "FocusActivity.swift"}
for phase in (objects[k] for k in app["buildPhases"]):
    if phase["isa"] == "PBXSourcesBuildPhase":
        phase["files"] = [k for k in phase["files"] if objects[objects[k]["fileRef"]]["path"] not in omitted]

main = objects[root["mainGroup"]]
products = root["productRefGroup"]
main["children"] = [k for k in main["children"] if k == products or objects[k].get("path") in {"Core", "Deep", "Config"}]
objects[products]["children"] = [app["productReference"]]
for key in main["children"]:
    group = objects[key]
    if group.get("path") == "Config":
        info_ref, = [k for k in group["children"] if objects[k]["path"] == "App-Info.plist"]
        objects[info_ref]["path"] = "Personal-Info.plist"
        group["children"] = [info_ref]
    else:
        group["children"] = [k for k in group["children"] if objects[k]["path"] not in omitted]

def settings(owner):
    for key in objects[owner["buildConfigurationList"]]["buildConfigurations"]:
        yield objects[key]["buildSettings"]

for config in settings(root):
    config.pop("DEEP_APP_GROUP")
    config.pop("DEEP_BUNDLE_IDENTIFIER")
    config["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] += " DEEP_PERSONAL" + (" DEEP_STORE" if store else "")
for config in settings(app):
    config.pop("CODE_SIGN_ENTITLEMENTS")
    config["INFOPLIST_FILE"] = "Config/Personal-Info.plist"
    config["PRODUCT_BUNDLE_IDENTIFIER"] = "dev.deepfocus.personal.t$(DEVELOPMENT_TEAM)"

# Only emit reachable objects. In particular there are no extension products,
# capability declarations, test targets, or embed phases in the personal project.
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
for forbidden in (b".appex", b".entitlements", b"DEEP_APP_GROUP", b".xctest", b"AppBlocking.swift"):
    if forbidden in contents:
        raise ValueError("Unexpected personal target dependency " + repr(forbidden))
info = plistlib.loads((ios / "Config/App-Info.plist").read_bytes())
del info["DeepAppGroup"], info["NSSupportsLiveActivities"]
info["CFBundleDisplayName"] = "Deep" if store else "Deep Personal"
(ios / "Config/Personal-Info.plist").write_bytes(plistlib.dumps(info))
scheme = ET.parse(full / "xcshareddata/xcschemes/Deep.xcscheme")
scheme.getroot().find("TestAction/Testables").clear()
for reference in scheme.iter("BuildableReference"):
    if reference.get("BlueprintIdentifier") != app_id:
        raise ValueError("Unexpected buildable in the personal scheme")
    reference.set("ReferencedContainer", "container:DeepPersonal.xcodeproj")
schemes = out / "xcshareddata/xcschemes"
schemes.mkdir(exist_ok=True, parents=True)
scheme.write(schemes / "Deep.xcscheme", encoding="utf-8", xml_declaration=True)
(out / "project.pbxproj").write_bytes(contents)
print("Prepared", out, "for TestFlight and the App Store" if store else "for a Personal Team")
