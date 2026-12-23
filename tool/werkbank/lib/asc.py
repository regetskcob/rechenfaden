#!/usr/bin/env python3
"""Brings App Store Connect in line with store/ios/ of the repository.

Standard library plus the openssl command line (for the ES256 signature of
the API token), so no fastlane, Ruby or Apple client library is needed.
Called by `werkbank asc`.

    asc.py --bundle <id> --store store/ios --langs "de-DE en-US"
           [--build <number>] [--group <name>]... [--wait <minutes>] [--dry-run]

What it reads (every file optional; a missing one leaves that field alone):

  metadata/<lang>/name.txt, subtitle.txt, privacy_url.txt          app info
  metadata/<lang>/description.txt, keywords.txt, promotional_text.txt,
                  support_url.txt, marketing_url.txt                the version being prepared
  metadata/review_information/first_name.txt, last_name.txt,
                  email_address.txt, phone_number.txt, notes.txt    contact for both reviews
  testflight/description_<lang>.txt                                 TestFlight: beta app description
  testflight/feedback_email.txt                                     TestFlight: feedback address
  testflight/whats_new_<lang>.txt                                   TestFlight: "What to test"
                                                                    (whats_new_<build>_<lang>.txt goes first)

With --build, that build gets its "What to test" on every platform it was uploaded
for (iOS, macOS, tvOS, visionOS), and with --group each is added to that TestFlight
group (repeatable). A missing group is created as internal. For an external group
the build is also submitted to Apple's beta review, once per build. --wait waits
up to that many minutes until Apple has processed the build. Version texts are
written only when App Store Connect has a version in preparation.

--pull goes the other way: it files the texts and screenshots of the version in
preparation under store/, only where there is no file yet, and names texts that
differ. Contact data for the review is never fetched.
"""

import argparse
import base64
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.appstoreconnect.apple.com/v1"
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "WAITING_FOR_REVIEW"}

# Fields per file name, by resource.
APP_INFO = {"name": "name", "subtitle": "subtitle", "privacy_url": "privacyPolicyUrl"}
VERSION = {
    "description": "description",
    "keywords": "keywords",
    "promotional_text": "promotionalText",
    "support_url": "supportUrl",
    "marketing_url": "marketingUrl",
}
REVIEW = {
    "first_name": "contactFirstName",
    "last_name": "contactLastName",
    "email_address": "contactEmail",
    "phone_number": "contactPhone",
    "notes": "notes",
}
# Plattformen, auf denen ein Build gleicher Nummer liegen kann, und ihr Name in der Ausgabe.
PLATFORMS = ["IOS", "MAC_OS", "TV_OS", "VISION_OS"]
PLATFORM_NAMES = {"IOS": "iOS", "MAC_OS": "macOS", "TV_OS": "tvOS", "VISION_OS": "visionOS"}

LIMITS = {"name": 30, "subtitle": 30, "keywords": 100, "promotionalText": 170, "description": 4000, "whatsNew": 4000}


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der):
    """openssl writes an ECDSA signature as DER; a JWT wants r and s, 32 bytes each."""
    def integer(at):
        assert der[at] == 0x02
        length = der[at + 1]
        value = der[at + 2:at + 2 + length]
        return value.lstrip(b"\0").rjust(32, b"\0"), at + 2 + length
    at = 2 if der[1] < 0x80 else 3
    r, at = integer(at)
    s, _ = integer(at)
    return r + s


def token(key_id, issuer, key_path):
    now = int(time.time())
    header = b64(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    claims = b64(json.dumps({"iss": issuer, "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1"}).encode())
    signing = f"{header}.{claims}".encode()
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key_path], input=signing,
                         capture_output=True, check=True).stdout
    return f"{header}.{claims}.{b64(der_to_raw(der))}"


class Asc:
    def __init__(self, jwt, dry_run):
        self.jwt = jwt
        self.dry_run = dry_run

    def call(self, method, path, body=None, query=None):
        url = path if path.startswith("http") else API + path
        if query:
            url += "?" + urllib.parse.urlencode(query)
        if self.dry_run and method != "GET":
            print(f"  would {method} {path}")
            return {"data": {"id": "dry-run", "attributes": {}}}
        data = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(url, data=data, method=method, headers={
            "Authorization": f"Bearer {self.jwt}", "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                text = response.read()
        except urllib.error.HTTPError as e:
            detail = e.read().decode(errors="replace")
            try:
                errors = json.loads(detail)["errors"]
                detail = "; ".join(f"{x.get('title')}: {x.get('detail')}" for x in errors)
            except (ValueError, KeyError):
                pass
            raise SystemExit(f"error: {method} {path}: HTTP {e.code} – {detail}")
        return json.loads(text) if text else {}

    def get(self, path, **query):
        return self.call("GET", path, query=query or None)["data"]


def read(folder, name):
    path = os.path.join(folder, name)
    if not os.path.isfile(path):
        return None
    with open(path, encoding="utf-8") as f:
        text = f.read().strip()
    if "ENTWURF" in text:
        raise SystemExit(f"error: {path} is still a draft (ENTWURF)")
    return text


def fields(folder, mapping):
    out = {}
    for name, attribute in mapping.items():
        value = read(folder, f"{name}.txt")
        if value is None:
            continue
        limit = LIMITS.get(attribute)
        if limit and len(value) > limit:
            raise SystemExit(f"error: {folder}/{name}.txt has {len(value)} characters, App Store Connect takes {limit}")
        out[attribute] = value
    return out


def sync_localized(asc, kind, parent_type, parent_id, relationship, existing, lang, values, label):
    """Creates or updates the localization of [lang]; prints what changed."""
    if not values:
        return
    current = next((x for x in existing if x["attributes"]["locale"] == lang), None)
    if current is None:
        asc.call("POST", f"/{kind}", {"data": {
            "type": kind, "attributes": {"locale": lang, **values},
            "relationships": {relationship: {"data": {"type": parent_type, "id": parent_id}}}}})
        print(f"  {label} {lang}: created ({', '.join(values)})")
        return
    changed = {k: v for k, v in values.items() if current["attributes"].get(k) != v}
    if not changed:
        print(f"  {label} {lang}: unchanged")
        return
    asc.call("PATCH", f"/{kind}/{current['id']}", {"data": {"type": kind, "id": current["id"], "attributes": changed}})
    print(f"  {label} {lang}: {', '.join(changed)}")


# Screenshot folders and file prefixes (STANDARD.md, store/), by display type.
SHOTS = {
    "APP_IPHONE_67": ("ios", "iphone69"), "APP_IPHONE_61": ("ios", "iphone63"),
    "APP_IPAD_PRO_3GEN_129": ("ios", "ipad13"), "APP_DESKTOP": ("macos", "mac"),
    "APP_APPLE_TV": ("tvos", "tv"), "APP_WATCH_ULTRA": ("watchos", "watch"),
}
PLATFORM_FOLDERS = {"IOS": "ios", "MAC_OS": "macos", "TV_OS": "tvos", "VISION_OS": "visionos"}


def shot_name(prefix, number, original):
    """iphone69_01_start.png from whatever the uploaded file was called."""
    stem = os.path.splitext(os.path.basename(original))[0].lower()
    stem = re.sub(r"^(iphone|ipad|mac|tv|watch)\d*[-_]+", "", stem)
    stem = re.sub(r"^\d+[-_]+", "", stem)
    stem = re.sub(r"[^a-z0-9]+", "_", stem).strip("_") or "bild"
    return f"{prefix}_{number:02d}_{stem}.png"


def pull(asc, app, root):
    """Files the store entry under [root]; existing files stay as they are."""
    def put(path, text):
        if not text:
            return
        full = os.path.join(root, path)
        if os.path.isfile(full):
            with open(full, encoding="utf-8") as f:
                if f.read().strip() != text.strip():
                    print(f"  differs: {path}")
            return
        if not asc.dry_run:
            os.makedirs(os.path.dirname(full), exist_ok=True)
            with open(full, "w", encoding="utf-8") as f:
                f.write(text.strip() + "\n")
        print(f"  new: {path}")

    infos = asc.get(f"/apps/{app['id']}/appInfos")
    info = next((i for i in infos if i["attributes"].get("appStoreState") in EDITABLE), infos[0])
    for loc in asc.get(f"/appInfos/{info['id']}/appInfoLocalizations"):
        for name, attribute in APP_INFO.items():
            put(f"ios/metadata/{loc['attributes']['locale']}/{name}.txt", loc["attributes"].get(attribute))
    for loc in asc.get(f"/apps/{app['id']}/betaAppLocalizations"):
        put(f"ios/testflight/description_{loc['attributes']['locale']}.txt", loc["attributes"].get("description"))

    versions = [v for v in asc.get(f"/apps/{app['id']}/appStoreVersions") if v["attributes"]["appStoreState"] in EDITABLE]
    versions.sort(key=lambda v: v["attributes"]["platform"] != "IOS")  # iOS first: the others only add what differs
    first = {}
    for version in versions:
        folder = PLATFORM_FOLDERS[version["attributes"]["platform"]]
        for loc in asc.get(f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations"):
            lang = loc["attributes"]["locale"]
            for name, attribute in VERSION.items():
                text = loc["attributes"].get(attribute)
                if first.setdefault((lang, name), text) == text:
                    put(f"ios/metadata/{lang}/{name}.txt", text)
                else:
                    put(f"{folder}/metadata/{lang}/{name}.txt", text)
            for group in asc.get(f"/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets"):
                kind = group["attributes"]["screenshotDisplayType"]
                target, prefix = SHOTS.get(kind, (folder, kind.lower()))
                out = os.path.join(root, target, "screenshots", lang)
                have = [f for f in os.listdir(out) if f.startswith(prefix)] if os.path.isdir(out) else []
                shots = asc.get(f"/appScreenshotSets/{group['id']}/appScreenshots")
                if have:
                    if len(have) != len(shots):
                        print(f"  differs: {target}/screenshots/{lang}/{prefix}_*: {len(have)} files, {len(shots)} in App Store Connect")
                    continue
                for number, shot in enumerate(shots, 1):
                    image = shot["attributes"].get("imageAsset")
                    if not image:
                        print(f"  not processed yet: {shot['attributes'].get('fileName')}")
                        continue
                    name = shot_name(prefix, number, shot["attributes"].get("fileName") or "")
                    print(f"  new: {target}/screenshots/{lang}/{name}")
                    if asc.dry_run:
                        continue
                    url = image["templateUrl"]
                    for key, value in (("{w}", image["width"]), ("{h}", image["height"]), ("{c}", "bb"), ("{f}", "png")):
                        url = url.replace(key, str(value))
                    with urllib.request.urlopen(url, timeout=60) as response:
                        data = response.read()
                    os.makedirs(out, exist_ok=True)
                    with open(os.path.join(out, name), "wb") as f:
                        f.write(data)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--bundle", required=True)
    p.add_argument("--store", required=True)
    p.add_argument("--langs", default="de-DE en-US")
    p.add_argument("--build")
    p.add_argument("--group", action="append", default=[])
    p.add_argument("--wait", type=float, default=0, help="minutes to wait until the build is processed")
    p.add_argument("--dry-run", action="store_true")
    p.add_argument("--pull", action="store_true", help="file the store entry under store/ instead")
    a = p.parse_args()

    key_id, issuer = os.environ.get("ASC_KEY_ID"), os.environ.get("ASC_ISSUER_ID")
    key = os.environ.get("ASC_KEY_PATH") or os.path.expanduser(f"~/.appstoreconnect/private_keys/AuthKey_{key_id}.p8")
    if not key_id or not issuer or not os.path.isfile(key):
        raise SystemExit("error: ASC_KEY_ID, ASC_ISSUER_ID and the key file are needed (STANDARD.md, Schlüssel)")
    asc = Asc(token(key_id, issuer, key), a.dry_run)
    langs = a.langs.split()
    meta = os.path.join(a.store, "metadata")
    tf = os.path.join(a.store, "testflight")

    apps = asc.get("/apps", **{"filter[bundleId]": a.bundle})
    if not apps:
        raise SystemExit(f"error: no app with bundle id {a.bundle} in App Store Connect – create it there first")
    app = apps[0]
    print(f"{app['attributes']['name']} ({a.bundle})")
    if a.pull:
        pull(asc, app, os.path.dirname(a.store.rstrip("/")))
        return

    # App info: the one that can still be edited.
    infos = asc.get(f"/apps/{app['id']}/appInfos")
    info = next((i for i in infos if i["attributes"].get("appStoreState") in EDITABLE | {"PREPARE_FOR_SUBMISSION"}), infos[0])
    existing = asc.get(f"/appInfos/{info['id']}/appInfoLocalizations")
    for lang in langs:
        sync_localized(asc, "appInfoLocalizations", "appInfos", info["id"], "appInfo", existing, lang,
                       fields(os.path.join(meta, lang), APP_INFO), "app info")

    # Version texts: only while a version is being prepared.
    versions = asc.get(f"/apps/{app['id']}/appStoreVersions", **{"filter[platform]": "IOS"})
    version = next((v for v in versions if v["attributes"]["appStoreState"] in EDITABLE), None)
    if version is None:
        print("  version texts: no version in preparation in App Store Connect, left alone")
    else:
        existing = asc.get(f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations")
        for lang in langs:
            sync_localized(asc, "appStoreVersionLocalizations", "appStoreVersions", version["id"], "appStoreVersion",
                           existing, lang, fields(os.path.join(meta, lang), VERSION),
                           f"version {version['attributes']['versionString']}")

    # Review contact, for TestFlight's beta review (and the store review once there is a version).
    review = fields(os.path.join(meta, "review_information"), REVIEW)
    if review:
        detail = asc.call("GET", f"/apps/{app['id']}/betaAppReviewDetail")["data"]
        changed = {k: v for k, v in review.items() if detail["attributes"].get(k) != v}
        if changed:
            asc.call("PATCH", f"/betaAppReviewDetails/{detail['id']}",
                     {"data": {"type": "betaAppReviewDetails", "id": detail["id"], "attributes": changed}})
        print(f"  beta review contact: {', '.join(changed) or 'unchanged'}")

    # TestFlight: description and feedback address per language.
    existing = asc.get(f"/apps/{app['id']}/betaAppLocalizations")
    feedback = read(tf, "feedback_email.txt")
    for lang in langs:
        values = {}
        description = read(tf, f"description_{lang}.txt")
        if description is not None:
            values["description"] = description
        if feedback is not None:
            values["feedbackEmail"] = feedback
        sync_localized(asc, "betaAppLocalizations", "apps", app["id"], "app", existing, lang, values, "TestFlight")

    if not a.build:
        return
    # Ein Build gleicher Nummer je Plattform (iOS, Mac, Apple TV, Vision): jeder bekommt den Text und die Gruppe.
    # Die Abfrage läuft je Plattform, weil App Store Connect ohne Plattform-Filter nicht immer alle liefert.
    def find_builds():
        found = []
        for platform in PLATFORMS:
            for b in asc.get("/builds", **{
                    "filter[app]": app["id"], "filter[version]": a.build,
                    "filter[preReleaseVersion.platform]": platform, "limit": "1"}):
                found.append({**b, "_platform": platform})
        return found

    # Nach dem Upload braucht Apple einige Minuten: erst dann gibt es den Build, und erst gültige Builds
    # lassen sich Gruppen zuweisen.
    deadline = time.time() + a.wait * 60
    while True:
        builds = find_builds()
        pending = [b for b in builds if b["attributes"].get("processingState") == "PROCESSING"]
        if builds and not pending:
            break
        if time.time() >= deadline:
            if not builds:
                raise SystemExit(f"error: build {a.build} is not in App Store Connect (yet) – upload it, or wait until Apple has processed it")
            if a.group:
                raise SystemExit(f"error: build {a.build} is still processing – try again with --wait")
            break
        print(f"  build {a.build}: {'processing' if builds else 'not there yet'}, waiting …", flush=True)
        time.sleep(30)
    bad = [b for b in builds if b["attributes"].get("processingState") not in ("VALID", "PROCESSING")]
    if bad:
        raise SystemExit(f"error: build {a.build} is {bad[0]['attributes'].get('processingState')} in App Store Connect")
    texts = {}
    for lang in langs:
        # Counted build numbers: the file carries none (STANDARD.md, Version).
        text = read(tf, f"whats_new_{a.build}_{lang}.txt") or read(tf, f"whats_new_{lang}.txt")
        if text is not None and len(text) > LIMITS["whatsNew"]:
            raise SystemExit(f"error: the TestFlight text ({lang}) has {len(text)} characters, TestFlight takes 4000")
        texts[lang] = text
    groups = []
    if a.group:
        existing_groups = asc.get(f"/apps/{app['id']}/betaGroups")
        for name in a.group:
            group = next((g for g in existing_groups if g["attributes"]["name"] == name), None)
            if group is None:
                group = asc.call("POST", "/betaGroups", {"data": {
                    "type": "betaGroups", "attributes": {"name": name, "isInternalGroup": True},
                    "relationships": {"app": {"data": {"type": "apps", "id": app["id"]}}}}})["data"]
                print(f"  group {name}: created (internal)")
            groups.append(group)
    for build in builds:
        platform = PLATFORM_NAMES.get(build["_platform"], build["_platform"])
        label = f"build {a.build} {platform}"
        existing = asc.get(f"/builds/{build['id']}/betaBuildLocalizations")
        for lang in langs:
            text = texts[lang]
            sync_localized(asc, "betaBuildLocalizations", "builds", build["id"], "build", existing, lang,
                           {"whatsNew": text} if text else {}, label)
        external = False
        for group in groups:
            name = group["attributes"]["name"]
            if group["attributes"].get("isInternalGroup") is False:
                external = True
            if group["attributes"].get("hasAccessToAllBuilds"):
                print(f"  group {name}: gets every build already")
            else:
                # Vom Build aus zuweisen: Der Weg über die Gruppe (/betaGroups/…/relationships/builds)
                # antwortet bei externen Gruppen mit 404, obwohl der Build gültig ist (Bahnbaron, 17.12.2026).
                asc.call("POST", f"/builds/{build['id']}/relationships/betaGroups",
                         {"data": [{"type": "betaGroups", "id": group["id"]}]})
                print(f"  group {name}: {label} added")
        if external:
            submit_beta_review(asc, build, label)


def submit_beta_review(asc, build, label):
    """Externe Tester sehen einen Build erst nach Apples Beta-Review: einmal je Build einreichen."""
    if asc.dry_run and build["id"] == "dry-run":
        return
    detail = asc.call("GET", f"/builds/{build['id']}/buildBetaDetail")["data"]
    state = detail["attributes"].get("externalBuildState")
    if state != "READY_FOR_BETA_SUBMISSION":
        print(f"  beta review {label}: {state or 'unknown'}")
        return
    asc.call("POST", "/betaAppReviewSubmissions", {"data": {
        "type": "betaAppReviewSubmissions",
        "relationships": {"build": {"data": {"type": "builds", "id": build["id"]}}}}})
    print(f"  beta review {label}: submitted")

if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as e:
        sys.exit(f"error: openssl could not sign the token ({e.stderr.decode(errors='replace').strip()})")
