import base64
import json
import os
from pathlib import Path
import hashlib
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request


API = "https://api.appstoreconnect.apple.com"
BUNDLE = "com.crispstrobe.crispoffice"


def b64(value):
    return base64.urlsafe_b64encode(value).rstrip(b"=")


def token():
    now = int(time.time())
    header = {"alg": "ES256", "kid": os.environ["ASC_KEY_ID"], "typ": "JWT"}
    claims = {"iss": os.environ["ASC_ISSUER_ID"], "iat": now,
              "exp": now + 900, "aud": "appstoreconnect-v1"}
    payload = b".".join(b64(json.dumps(part).encode()) for part in (header, claims))
    signature = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", os.environ["ASC_KEY_PATH"]],
        input=payload, stdout=subprocess.PIPE, check=True,
    ).stdout
    r_size = signature[3]
    r = int.from_bytes(signature[4:4 + r_size], "big").to_bytes(32, "big")
    s = int.from_bytes(signature[6 + r_size:], "big").to_bytes(32, "big")
    return (payload + b"." + b64(r + s)).decode()


def request(path, query=None, method="GET", data=None):
    url = urllib.parse.urljoin(API, path)
    if urllib.parse.urlsplit(url).netloc != "api.appstoreconnect.apple.com":
        raise ValueError("Unexpected App Store Connect API host")
    if query:
        url += "?" + urllib.parse.urlencode(query)
    headers = {"Authorization": f"Bearer {token()}"}
    body = None
    if data is not None:
        headers["Content-Type"] = "application/json"
        body = json.dumps(data).encode()
    try:
        with urllib.request.urlopen(urllib.request.Request(url, body, headers, method=method), timeout=40) as response:
            return json.loads(response.read()) if response.status != 204 else {}
    except urllib.error.HTTPError as error:
        try:
            items = json.loads(error.read()).get("errors", [])
            message = "; ".join(f"{e.get('code')}: {e.get('detail')}" for e in items)
        except ValueError:
            message = error.reason
        raise RuntimeError(f"{method} {path.split('?')[0]}: {error.code} {message}") from None


def listing(path, query=None):
    results = []
    while path:
        response = request(path, query)
        results.extend(response["data"])
        path = response.get("links", {}).get("next")
        query = None
    return results


def app_id():
    apps = listing("/v1/apps", {"filter[bundleId]": BUNDLE, "fields[apps]": "bundleId"})
    if len(apps) != 1 or apps[0]["id"] != os.environ["ASC_APP_ID"]:
        raise ValueError("The configured App Store Connect app does not match CrispOffice")
    return apps[0]["id"]


def show(label, records, keys):
    print(label)
    for item in records:
        a = item["attributes"]
        print("  " + " ".join(f"{key}={a.get(key)}" for key in keys))


def inspect():
    app = app_id()
    versions = listing(f"/v1/apps/{app}/appStoreVersions",
                       {"fields[appStoreVersions]": "platform,versionString,appStoreState,appVersionState,releaseType"})
    show("Store versions", versions, ["platform", "versionString", "appVersionState", "appStoreState", "releaseType"])
    for version in versions:
        inspect_review_metadata(version)
    for platform in ("IOS", "MAC_OS"):
        builds = listing("/v1/builds", {"filter[app]": app, "filter[preReleaseVersion.platform]": platform,
                                         "fields[builds]": "version,processingState,uploadedDate",
                                         "sort": "-uploadedDate", "limit": 10})
        show(f"{platform} builds", builds[:10], ["version", "processingState", "uploadedDate"])
    for route, fields, label in [
        ("betaGroups", ["isInternalGroup", "hasAccessToAllBuilds", "publicLinkEnabled"], "TestFlight groups"),
        ("reviewSubmissions", ["platform", "state"], "App Review submissions"),
    ]:
        try:
            show(label, listing(f"/v1/apps/{app}/{route}", {f"fields[{route}]": ",".join(fields)}), fields)
        except RuntimeError as error:
            print(error)
    try:
        profiles = listing("/v1/profiles", {"filter[profileType]": "IOS_APP_STORE",
                                            "fields[profiles]": "profileState,expirationDate", "include": "bundleId"})
        response = request("/v1/bundleIds", {"filter[identifier]": BUNDLE, "fields[bundleIds]": "identifier"})
        bundle_ids = {item["id"] for item in response["data"]}
        show("Matching iOS signing profiles",
             [item for item in profiles if item.get("relationships", {}).get("bundleId", {}).get("data", {}).get("id") in bundle_ids],
             ["profileState", "expirationDate"])
    except RuntimeError as error:
        print(error)


def inspect_review_metadata(version):
    base = f"/v1/appStoreVersions/{version['id']}"
    platform = version["attributes"]["platform"]
    try:
        detail = request(base + "/appStoreReviewDetail", {
            "fields[appStoreReviewDetails]": "contactFirstName,contactLastName,contactPhone,contactEmail,demoAccountRequired,notes",
        })["data"]["attributes"]
        missing = [k for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail") if not detail.get(k)]
        print(f"{platform} review contact missing fields: {missing}; reviewer notes present: {bool(detail.get('notes'))}")
    except RuntimeError as error:
        print(f"{platform} review detail: {error}")
    for local in listing(base + "/appStoreVersionLocalizations",
                         {"fields[appStoreVersionLocalizations]": "locale,description,keywords,supportUrl"}):
        a = local["attributes"]
        missing = [k for k in ("description", "keywords", "supportUrl") if not a.get(k)]
        shots = listing(f"/v1/appStoreVersionLocalizations/{local['id']}/appScreenshotSets",
                        {"fields[appScreenshotSets]": "screenshotDisplayType", "include": "appScreenshots"})
        print(f"{platform} {a['locale']} missing listing fields: {missing}")
        for shot in shots:
            data = shot.get("relationships", {}).get("appScreenshots", {}).get("data", [])
            print(f"  {shot['attributes']['screenshotDisplayType']}: {len(data)} screenshots")


def ios_profile(destination):
    profile_secret = os.environ.get("IOS_PROFILE_BASE64")
    if profile_secret:
        Path(destination).write_bytes(base64.b64decode(profile_secret))
        return
    app_id()
    bundles = listing("/v1/bundleIds", {"filter[identifier]": BUNDLE})
    if len(bundles) != 1:
        raise ValueError("Expected one registered CrispOffice bundle ID")
    bundle = bundles[0]["id"]
    fingerprint = os.environ["APPLE_SIGN_SHA1"].upper()
    certificates = listing("/v1/certificates", {"fields[certificates]": "certificateContent,certificateType"})
    cert_ids = {
        item["id"] for item in certificates
        if item["attributes"].get("certificateContent")
        and hashlib.sha1(base64.b64decode(item["attributes"]["certificateContent"])).hexdigest().upper() == fingerprint
    }
    if len(cert_ids) != 1:
        raise ValueError("Could not match the existing distribution certificate to the Apple account")
    response = request("/v1/profiles", {
        "filter[profileType]": "IOS_APP_STORE", "filter[profileState]": "ACTIVE",
        "include": "bundleId,certificates",
    })
    for profile in response["data"]:
        rel = profile["relationships"]
        if (rel["bundleId"]["data"]["id"] == bundle
                and {item["id"] for item in rel["certificates"]["data"]} & cert_ids):
            profile = request("/v1/profiles/" + profile["id"])["data"]
            break
    else:
        profile = request("/v1/profiles", method="POST", data={"data": {
            "type": "profiles", "attributes": {"name": "CrispOffice iOS App Store CI",
                                               "profileType": "IOS_APP_STORE"},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": bundle}},
                "certificates": {"data": [{"type": "certificates", "id": next(iter(cert_ids))}]},
            },
        }})["data"]
    Path(destination).write_bytes(base64.b64decode(profile["attributes"]["profileContent"]))
    print("Selected an iOS App Store profile for the existing Apple Distribution certificate")


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "ios-profile":
        ios_profile(sys.argv[2])
    else:
        inspect()
