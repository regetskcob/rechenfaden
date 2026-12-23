#!/usr/bin/env python3
"""Writes the ExportOptions.plist that signs an App Store archive by hand.

For a Mac without an Apple account in Xcode: automatic signing needs one (or an
API key that may sign in the cloud), manual signing only what is on this Mac.
Called by wb_export_manual (common.sh); standard library plus `security`.

    apple_export.py --archive <x.xcarchive> --out <ExportOptions.plist>

Looks for an "Apple Distribution" certificate of the archive's team in the
keychain and, for the app and everything embedded in it that needs one, an App
Store provisioning profile that contains this certificate. Prints the platform
the way altool names it (ios, macos, appletvos, visionos). When something is
missing it says what and exits with 1; it never contacts Apple, so nothing is
created or revoked in the account.
"""

import argparse
import datetime
import hashlib
import os
import plistlib
import re
import subprocess
import sys

PROFILE_DIRS = [
    "~/Library/Developer/Xcode/UserData/Provisioning Profiles",
    "~/Library/MobileDevice/Provisioning Profiles",
]
# CFBundleSupportedPlatforms of the app: name for altool, names in a profile's "Platform".
PLATFORMS = {
    "iPhoneOS": ("ios", {"iOS"}),
    "MacOSX": ("macos", {"OSX"}),
    "AppleTVOS": ("appletvos", {"tvOS", "AppleTVOS"}),
    "XROS": ("visionos", {"xrOS", "visionOS"}),
}


def fail(message):
    print(message, file=sys.stderr)
    sys.exit(1)


def security(*args):
    return subprocess.run(["security", *args], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout


def bundle_info(path):
    for name in ("Contents/Info.plist", "Info.plist"):
        file = os.path.join(path, name)
        if os.path.isfile(file):
            with open(file, "rb") as f:
                return plistlib.load(f)
    return {}


def bundles_to_sign(app, mac):
    """Bundle ids of the app and of the apps and extensions embedded in it."""
    ids = [bundle_info(app).get("CFBundleIdentifier", "")]
    for folder, dirs, _ in os.walk(app):
        # Frameworks are signed without a profile.
        dirs[:] = sorted(d for d in dirs if d != "Frameworks")
        for d in dirs:
            path = os.path.join(folder, d)
            if not d.endswith((".app", ".appex", ".systemextension")):
                continue
            # On the Mac only embedded code with restricted entitlements has a profile.
            if mac and not os.path.isfile(os.path.join(path, "Contents/embedded.provisionprofile")):
                continue
            ids.append(bundle_info(path).get("CFBundleIdentifier", ""))
    return list(dict.fromkeys(i for i in ids if i))


def certificates(team):
    """SHA-1 of the valid Apple Distribution certificates of the team, with private key."""
    out = security("find-identity", "-v", "-p", "codesigning").decode("utf-8", "replace")
    found = re.findall(r'\b([0-9A-F]{40}) "Apple Distribution: .*\((\w+)\)"', out)
    return list(dict.fromkeys(sha for sha, t in found if t == team))


def profiles():
    result = []
    for folder in map(os.path.expanduser, PROFILE_DIRS):
        for name in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
            if not name.endswith((".mobileprovision", ".provisionprofile")):
                continue
            try:
                result.append(plistlib.loads(security("cms", "-D", "-i", os.path.join(folder, name))))
            except Exception:  # an unreadable file is no candidate
                continue
    return result


def covers(profile, bundle):
    """2 for exactly this bundle id, 1 for a wildcard that includes it, else 0."""
    rights = profile.get("Entitlements", {})
    app_id = rights.get("application-identifier") or rights.get("com.apple.application-identifier") or ""
    pattern = app_id.partition(".")[2]
    if pattern == bundle:
        return 2
    return 1 if pattern.endswith("*") and bundle.startswith(pattern[:-1]) else 0


def is_app_store(profile):
    return (
        "ProvisionedDevices" not in profile
        and not profile.get("ProvisionsAllDevices")
        and not profile.get("Entitlements", {}).get("get-task-allow")
    )


def has_certificate(profile, sha):
    return any(hashlib.sha1(c).hexdigest().upper() == sha for c in profile.get("DeveloperCertificates", []))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--archive", required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args()

    with open(os.path.join(args.archive, "Info.plist"), "rb") as f:
        properties = plistlib.load(f).get("ApplicationProperties", {})
    team, path = properties.get("Team"), properties.get("ApplicationPath")
    if not team or not path:
        fail(f"no team or app in {args.archive}/Info.plist – archive with signing")
    app = os.path.join(args.archive, "Products", path)
    supported = bundle_info(app).get("CFBundleSupportedPlatforms", [])
    platform = next((PLATFORMS[p] for p in supported if p in PLATFORMS), None)
    if platform is None:
        fail(f"unknown platform of {app}: {supported}")
    altool_type, profile_platforms = platform

    certs = certificates(team)
    if not certs:
        fail(
            f'no valid certificate "Apple Distribution" of team {team} with its private key in the keychain – '
            "import it (.p12) from the Mac that has it, or create one at developer.apple.com → Certificates"
        )

    now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
    candidates = [
        p
        for p in profiles()
        if team in p.get("TeamIdentifier", []) and is_app_store(p) and profile_platforms & set(p.get("Platform", []))
    ]
    bundles = bundles_to_sign(app, altool_type == "macos")
    best = None
    for sha in certs:
        chosen, missing = {}, []
        for bundle in bundles:
            usable = [
                p for p in candidates if covers(p, bundle) and p["ExpirationDate"] > now and has_certificate(p, sha)
            ]
            if usable:
                chosen[bundle] = max(usable, key=lambda p: (covers(p, bundle), p["ExpirationDate"]))
            else:
                missing.append(bundle)
        if best is None or len(missing) < len(best[2]):
            best = (sha, chosen, missing)
    sha, chosen, missing = best

    if missing:
        lines = [f"no App Store provisioning profile on this Mac for the certificate Apple Distribution ({team}, SHA-1 {sha}):"]
        for bundle in missing:
            reasons = [
                f'"{p.get("Name")}" ' + ("has expired" if p["ExpirationDate"] <= now else "belongs to another certificate")
                for p in candidates
                if covers(p, bundle)
            ]
            lines.append(f"  {bundle}: {'; '.join(reasons) or 'none installed'}")
        lines.append(
            f"Create it at developer.apple.com → Profiles (App Store Connect, {altool_type}, this certificate), download it to "
            f"{PROFILE_DIRS[0]} and run this again – or sign in to Xcode (Settings → Accounts). "
            "werkbank creates nothing in the Apple account."
        )
        fail("\n".join(lines))

    options = {
        "method": "app-store-connect",
        "destination": "export",
        "teamID": team,
        "signingStyle": "manual",
        "signingCertificate": sha,
        "provisioningProfiles": {bundle: p["UUID"] for bundle, p in chosen.items()},
        "uploadSymbols": True,
        "manageAppVersionAndBuildNumber": False,
    }
    if altool_type == "macos":
        options["installerSigningCertificate"] = "Mac Installer Distribution"
    with open(args.out, "wb") as f:
        plistlib.dump(options, f)
    for bundle, p in chosen.items():
        print(f'{bundle}: profile "{p.get("Name")}"', file=sys.stderr)
    print(altool_type)


if __name__ == "__main__":
    main()
