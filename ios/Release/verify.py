"""Check the signed Deep.app in an unpacked App Store Connect export on macOS."""
import argparse
import datetime
from pathlib import Path
import plistlib
import subprocess
import sys


def require(condition, message):
    if not condition:
        raise ValueError(message)


def validate(info, signed, profile, privacy, bundle, team, group, monitor_access, now):
    require(not bundle.lower().startswith("com.example."), "Replace the example bundle identifier")
    require(not group.lower().startswith("group.com.example."), "Replace the example App Group")
    require(info["CFBundleIdentifier"] == bundle, "Unexpected bundle identifier")
    require(info["CFBundleSupportedPlatforms"] == ["iPhoneOS"], "Expected a device build")
    require(info["DeepAppGroup"] == group, "Incorrect App Group in Info.plist")
    require(privacy["NSPrivacyTracking"] is False and not privacy["NSPrivacyCollectedDataTypes"],
            "Check privacy declarations against the on-device policy")
    require(profile["ExpirationDate"] > now, "Provisioning profile expired")
    require(team in profile["TeamIdentifier"], "Unexpected provisioning team")
    require("ProvisionedDevices" not in profile and not profile.get("ProvisionsAllDevices"),
            "Expected App Store distribution provisioning")
    app_id = signed["application-identifier"]
    require(any(app_id == prefix + "." + bundle for prefix in profile["ApplicationIdentifierPrefix"]),
            "Incorrect signed application identifier")
    for source in (signed, profile["Entitlements"]):
        require(source["application-identifier"] == app_id, "Profile and app identifiers differ")
        require(source["com.apple.developer.team-identifier"] == team, "Unexpected team entitlement")
        require(not source.get("get-task-allow"), "Debugging is enabled")
        require(group in source["com.apple.security.application-groups"], "Missing shared App Group")
        if monitor_access:
            require(source.get("com.apple.developer.family-controls") is True, "Missing Family Controls")


def run(*command):
    return subprocess.run(command, stdout=subprocess.PIPE, check=True).stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--team", required=True)
    parser.add_argument("--bundle", required=True)
    parser.add_argument("--group", required=True)
    args = parser.parse_args()
    app = args.app.resolve()
    now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
    versions = set()
    for product, suffix in [(app, ""), (app / "PlugIns/DeepFocusMonitor.appex", ".FocusMonitor"),
                            (app / "PlugIns/DeepLockScreen.appex", ".LockScreen")]:
        print(f"Checking {product.name}", flush=True)
        info = plistlib.loads((product / "Info.plist").read_bytes())
        privacy = plistlib.loads((product / "PrivacyInfo.xcprivacy").read_bytes())
        run("/usr/bin/codesign", "--verify", "--strict", str(product))
        signed = plistlib.loads(run("/usr/bin/codesign", "-d", "--entitlements", "-", str(product)))
        profile = plistlib.loads(run("/usr/bin/security", "cms", "-D", "-i", str(product / "embedded.mobileprovision")))
        validate(info, signed, profile, privacy, args.bundle + suffix, args.team, args.group,
                 suffix != ".LockScreen", now)
        versions.add((info["CFBundleShortVersionString"], info["CFBundleVersion"]))
    require(len(versions) == 1, "App and extension versions differ")
    print("Signature, identifier, entitlement and privacy checks passed.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, plistlib.InvalidFileException, subprocess.CalledProcessError) as error:
        sys.exit(f"Release check failed — {error}")
