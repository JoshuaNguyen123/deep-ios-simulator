#!/usr/bin/env python3
"""Write the SideStore source for one Deep Personal release.

SideStore (and AltStore) read an app source: a JSON file naming each app, where
to download it and what it may access. Adding the newest release's
sidestore-source.json to SideStore lets it install Deep Personal on the iPhone,
refresh its seven-day signature there, and offer each new build as an update.

Everything about the app comes from the built .ipa itself, so the source can't
drift from what it describes: SideStore refuses an install whose declared
permissions differ from the app's.
"""
import argparse
import datetime
import json
import os
import plistlib
import re
import sys
import zipfile


def app_info(ipa):
    with zipfile.ZipFile(ipa) as archive:
        names = [n for n in archive.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n)]
        if len(names) != 1:
            raise SystemExit(f"Expected one app Info.plist in {ipa}, found {names}")
        app = names[0].rsplit("/", 1)[0]
        extensions = {n.split("/")[3] for n in archive.namelist() if re.match(re.escape(app) + "/PlugIns/.", n)}
        if extensions != {"DeepLockScreen.appex"}:
            raise SystemExit(f"Expected only the DeepLockScreen extension, found {sorted(extensions)}")
        return plistlib.loads(archive.read(names[0]))


def source(ipa, repo, tag, date, notes):
    info = app_info(ipa)
    base = f"https://github.com/{repo}/releases/download/{tag}/"
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    size = os.path.getsize(ipa)
    download = base + "Deep-Personal.ipa"
    icon = base + "icon.png"
    description = (
        "A calm focus timer and journal: plan the day, focus on one task at a time, "
        "and see your rhythm grow. Your session shows on the Lock Screen. This personal "
        "build omits Screen Time blocking and Home Screen widgets."
    )
    # The unsigned app and its extension carry no entitlements; SideStore adds only the
    # signing ones every app has. Privacy lists each UsageDescription key.
    permissions = {
        "entitlements": [],
        "privacy": {k: v for k, v in sorted(info.items()) if k.endswith("UsageDescription")},
    }
    owner = repo.split("/")[0]
    return {
        "name": "Deep Personal",
        "identifier": "dev.deepfocus.personal.source",
        "subtitle": "Deep for your own iPhone",
        "description": description,
        "iconURL": icon,
        "website": f"https://github.com/{repo}",
        "apps": [{
            "name": "Deep Personal",
            "bundleIdentifier": info["CFBundleIdentifier"],
            "developerName": owner,
            "subtitle": "Focus timer and journal",
            "localizedDescription": description,
            "iconURL": icon,
            "category": "utilities",
            "versions": [{
                "version": version,
                "buildVersion": build,
                "date": date,
                "localizedDescription": notes,
                "downloadURL": download,
                "size": size,
                "minOSVersion": info.get("MinimumOSVersion", "17.0"),
            }],
            # Older SideStore releases read the app-level fields instead.
            "version": version,
            "versionDate": date,
            "versionDescription": notes,
            "downloadURL": download,
            "size": size,
            "appPermissions": permissions,
        }],
        "news": [],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("ipa")
    parser.add_argument("--repo", required=True, help="owner/name on GitHub")
    parser.add_argument("--tag", required=True, help="the release tag, personal-<build>")
    parser.add_argument("--date", default=datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))
    parser.add_argument("--notes", default="")
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    if not re.fullmatch(r"personal-[0-9]+", args.tag):
        raise SystemExit(f"Unexpected tag {args.tag!r}")
    result = source(args.ipa, args.repo, args.tag, args.date, args.notes)
    build = result["apps"][0]["versions"][0]["buildVersion"]
    if args.tag != f"personal-{build}":
        raise SystemExit(f"Tag {args.tag} doesn't match build {build}")
    with open(args.output, "w", encoding="utf-8") as out:
        json.dump(result, out, indent=2, ensure_ascii=False)
        out.write("\n")
    json.dump(result["apps"][0]["versions"][0], sys.stdout, indent=2)
    print()


if __name__ == "__main__":
    main()
