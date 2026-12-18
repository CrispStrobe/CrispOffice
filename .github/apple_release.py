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
import unicodedata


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
    try:
        uploads = listing(f"/v1/apps/{app}/buildUploads", {
            "filter[cfBundleVersion]": "54,55",
            "fields[buildUploads]": "cfBundleShortVersionString,cfBundleVersion,uploadedDate,state,platform",
        })
        show("Build 54 and 55 delivery status", uploads,
             ["platform", "cfBundleShortVersionString", "cfBundleVersion", "uploadedDate", "state"])
    except RuntimeError as error:
        print(error)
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
                                            "fields[profiles]": "profileState,expirationDate,bundleId", "include": "bundleId"})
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
        record = request(base + "/appStoreReviewDetail", {
            "fields[appStoreReviewDetails]": "contactFirstName,contactLastName,contactPhone,contactEmail,demoAccountRequired,notes",
        })["data"]
        detail = record["attributes"] if record else {}
        missing = [k for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail") if not detail.get(k)]
        notes = detail.get("notes") or ""
        print(f"{platform} review contact missing fields: {missing}; reviewer notes present: {bool(notes)} ({len(notes.encode())} bytes)")
        if record:
            attachments = listing(f"/v1/appStoreReviewDetails/{record['id']}/appStoreReviewAttachments",
                                 {"fields[appStoreReviewAttachments]": "fileName,fileSize,assetDeliveryState"})
            print(f"{platform} review attachments: " + (", ".join(
                f"{item['attributes'].get('fileName')} ({item['attributes'].get('assetDeliveryState', {}).get('state', 'pending')})"
                for item in attachments) or "none"))
            if platform == "IOS":
                print(f"{platform} Guideline 2.1 notes present: {IOS_REVIEW_RESPONSE_MARKER in notes}; "
                      f"physical-device recording attached: {any(item['attributes'].get('assetDeliveryState', {}).get('state') == 'COMPLETE' for item in attachments)}")
    except RuntimeError as error:
        print(f"{platform} review detail: {error}")
    for local in listing(base + "/appStoreVersionLocalizations",
                         {"fields[appStoreVersionLocalizations]": "locale,description,keywords,supportUrl"}):
        a = local["attributes"]
        missing = [k for k in ("description", "keywords", "supportUrl") if not a.get(k)]
        shots = listing(f"/v1/appStoreVersionLocalizations/{local['id']}/appScreenshotSets",
                        {"fields[appScreenshotSets]": "screenshotDisplayType"})
        print(f"{platform} {a['locale']} missing listing fields: {missing}")
        for shot in shots:
            data = listing(f"/v1/appScreenshotSets/{shot['id']}/appScreenshots",
                           {"fields[appScreenshots]": "assetDeliveryState"})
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


def resource(kind, identifier):
    return {"type": kind, "id": identifier}


def link(kind, identifier):
    return {"data": resource(kind, identifier)}


def attributes(path, kind, identifier, values):
    return request(path, method="PATCH", data={"data": {
        **resource(kind, identifier), "attributes": values,
    }})


def release_records(platform):
    app = app_id()
    version = version_by_platform(app, platform)
    builds = matching_builds(app, platform)
    if len(builds) != 1 or builds[0]["attributes"]["processingState"] != "VALID":
        state = [item["attributes"]["processingState"] for item in builds]
        raise ValueError(f"{platform} build {build_number(platform)} is not VALID: {state}")
    return app, version, builds[0]


def build_number(platform):
    return "55" if platform == "IOS" else "54"


def matching_builds(app, platform):
    builds = listing("/v1/builds", {
        "filter[app]": app, "filter[version]": build_number(platform), "filter[preReleaseVersion.platform]": platform,
    })
    return builds


def await_release(platform):
    for attempt in range(24):
        try:
            return release_records(platform)
        except ValueError as error:
            if "is not VALID" not in str(error) or "FAILED" in str(error) or "INVALID" in str(error):
                raise
            print(error, flush=True)
            time.sleep(300)
    raise TimeoutError(f"{platform} build {build_number(platform)} did not reach VALID")


def configure_testflight(app, build):
    identifier = build["id"]
    if build["attributes"].get("usesNonExemptEncryption") is None:
        attributes(f"/v1/builds/{identifier}", "builds", identifier, {"usesNonExemptEncryption": False})
    internal_groups = listing(f"/v1/apps/{app}/betaGroups")
    internal_groups = [item for item in internal_groups if item["attributes"]["isInternalGroup"]]
    if len(internal_groups) != 1:
        raise ValueError("Expected a single existing internal TestFlight group")
    group = internal_groups[0]
    existing = listing("/v1/betaGroups", {"filter[builds]": identifier})
    if not any(item["id"] == group["id"] for item in existing):
        request(f"/v1/builds/{identifier}/relationships/betaGroups", method="POST",
                data={"data": [resource("betaGroups", group["id"])]})
    detail = request(f"/v1/builds/{identifier}/buildBetaDetail")["data"]["attributes"]
    print(f"TestFlight internal: {detail['internalBuildState']}; external: {detail['externalBuildState']}")


def inspect_beta(platform):
    app, _, build = release_records(platform)
    identifier = build["id"]
    checks = [
        ("Build", f"/v1/builds/{identifier}", {"fields[builds]": "buildAudienceType,expired,processingState,usesNonExemptEncryption"}),
        ("Beta readiness", f"/v1/builds/{identifier}/buildBetaDetail", None),
        ("Beta groups holding the build", "/v1/betaGroups", {"filter[builds]": identifier,
                                                          "fields[betaGroups]": "isInternalGroup,hasAccessToAllBuilds"}),
        ("App beta groups", f"/v1/apps/{app}/betaGroups", {"fields[betaGroups]": "isInternalGroup,hasAccessToAllBuilds"}),
    ]
    for label, path, query in checks:
        try:
            data = request(path, query).get("data")
            records = data if isinstance(data, list) else [data] if data else []
            print(label, [item.get("attributes", {}) for item in records])
            if label == "Beta groups holding the build":
                for group in records:
                    if group["attributes"]["isInternalGroup"]:
                        testers = request(f"/v1/betaGroups/{group['id']}/betaTesters", {"limit": 1})
                        print("Internal group has testers:", bool(testers["data"]))
        except RuntimeError as error:
            print(label, error)


def normalized_name(value):
    return "".join(character for character in unicodedata.normalize("NFKD", value.casefold())
                   if not unicodedata.combining(character))


def invite_owner():
    app, _, build = release_records("IOS")
    groups = listing("/v1/betaGroups", {"filter[builds]": build["id"]})
    groups = [group for group in groups if group["attributes"]["isInternalGroup"]]
    if len(groups) != 1:
        raise ValueError("Expected one internal group already assigned to iOS build 55")
    group_id = groups[0]["id"]
    users = listing("/v1/users", {"fields[users]": "username,firstName,lastName,roles"})
    matches = [
        item["attributes"] for item in users
        if normalized_name(item["attributes"].get("firstName", "")) == "christian"
        and normalized_name(item["attributes"].get("lastName", "")) == "strobele"
        and "ACCOUNT_HOLDER" in item["attributes"].get("roles", [])
    ]
    if len(matches) != 1:
        raise ValueError("Could not uniquely verify the approved App Store Connect account")
    owner = matches[0]
    email = owner["username"]
    if "@" not in email:
        raise ValueError("The verified account has no usable TestFlight email")
    try:
        group_testers = listing(f"/v1/betaGroups/{group_id}/betaTesters", {"fields[betaTesters]": "email"})
        if any(t["attributes"].get("email", "").casefold() == email.casefold() for t in group_testers):
            print("Approved account is already in the internal group")
            return
        testers = listing("/v1/betaTesters", {
            "filter[apps]": app, "filter[email]": email, "fields[betaTesters]": "email",
        })
        if len(testers) == 1:
            request(f"/v1/betaGroups/{group_id}/relationships/betaTesters", method="POST",
                    data={"data": [resource("betaTesters", testers[0]["id"])]})
        else:
            request("/v1/betaTesters", method="POST", data={"data": {
                "type": "betaTesters",
                "attributes": {"email": email, "firstName": owner["firstName"], "lastName": owner["lastName"]},
                "relationships": {"betaGroups": {"data": [resource("betaGroups", group_id)]}},
            }})
        group_testers = listing(f"/v1/betaGroups/{group_id}/betaTesters", {"fields[betaTesters]": "email"})
        if not any(t["attributes"].get("email", "").casefold() == email.casefold() for t in group_testers):
            raise ValueError("Apple accepted the change and group membership is still processing")
        print("Verified the approved App Store Connect account in the internal group for iOS build 55")
    except RuntimeError as error:
        raise RuntimeError(str(error).replace(email, "[account email]")) from None


def mac_review_notes(version_id):
    detail = request(f"/v1/appStoreVersions/{version_id}/appStoreReviewDetail")["data"]
    current_notes = detail["attributes"].get("notes") or ""
    marker = "Follow-up to the automated macOS review of build 53."
    if marker in current_notes:
        return
    update = f"""{marker} CrispOffice needs com.apple.security.network.server for two short-lived inbound listeners on the loopback interface only. Gmail and Microsoft 365 browser sign-in use a loopback OAuth redirect. Mail, Calendar and Tasks can also grant a local MCP client temporary access on 127.0.0.1. Live MCP is off until the user grants access, expires after ten minutes, and can be revoked.

To reproduce the OAuth listener, open Mail, add a Gmail or Microsoft 365 account, enter a mailbox address and application client ID, and choose Sign in with browser. The app closes the loopback listener after the callback or cancellation.

The replacement source uses SheenBidi for the OCR helper. The macOS App Store packaging script checks for private ICU imports, including ubiditransform_open, ubiditransform_transform and ubiditransform_close."""
    identifier = detail["id"]
    attributes(f"/v1/appStoreReviewDetails/{identifier}", "appStoreReviewDetails", identifier,
               {"notes": "\n\n".join(part for part in (current_notes.rstrip(), update) if part)})


def configure_review_contact(platform, app, version_id):
    record = request(f"/v1/appStoreVersions/{version_id}/appStoreReviewDetail")["data"]
    contact_fields = ("contactFirstName", "contactLastName", "contactPhone", "contactEmail")
    if not record and platform == "IOS":
        mac_version = version_by_platform(app, "MAC_OS")
        mac_detail = request(f"/v1/appStoreVersions/{mac_version['id']}/appStoreReviewDetail")["data"]
        if mac_detail and all(mac_detail["attributes"].get(field) for field in contact_fields):
            contact = {field: mac_detail["attributes"][field] for field in contact_fields}
            record = request("/v1/appStoreReviewDetails", method="POST", data={"data": {
                "type": "appStoreReviewDetails",
                "attributes": {**contact, "demoAccountRequired": False,
                               "notes": "Local document, spreadsheet, presentation and PDF viewing and editing can be tested without an account. Online mail and the optional AI assistant require a configured provider. The assistant asks permission before the first external request and shows the provider and data scope."},
                "relationships": {"appStoreVersion": link("appStoreVersions", version_id)},
            }})["data"]
    if not record or any(not record["attributes"].get(field) for field in contact_fields):
        raise ValueError(f"{platform} App Review contact information is incomplete")


IOS_REVIEW_RESPONSE_MARKER = "Response to Guideline 2.1 - Information Needed"

IOS_REVIEW_RESPONSE = """Response to Guideline 2.1 - Information Needed (iOS 1.0, build 55)

1. Device screen recording
{recording}

2. Purpose, audience, value
CrispOffice is a local-first office workspace for iPhone and iPad. Users open, view and edit Word (.docx), Excel (.xlsx), PowerPoint (.pptx) and PDF files and save or export copies, without a CrispOffice account or Microsoft Office. Audience: individuals, students and small teams doing quick reviews and edits on iPhone/iPad. Value: files stay where the user chooses (device or Files); editing and layout run locally; proofing and AI are optional.

3. Setup and testing
No account, registration, login, demo credentials or subscription is needed. At launch the app opens bundled samples: "CrispOffice product brief.docx" (Documents), "Budget.xlsx" (Spreadsheets), "Studio deck.pptx" (Presentations) and a sample PDF. Use the Documents/Spreadsheets/Presentations/PDF buttons in the title bar to switch. The File menu (document icon) has New, Open..., Save, Save As..., Share..., Print..., Export PDF... and, in Word, Export ODT. Open/Save use the iOS Files picker. The gear opens Settings; Settings > Downloads installs optional spelling, grammar, language and OCR packs. The person icon is only "Local account" and About; there is no sign-up, login or account deletion. The sparkle opens the optional AI assistant, inactive until the user configures an OpenAI-compatible endpoint, model and key (or local Ollama). First Send asks permission, naming provider and data scope; edits are reviewed before applying. Web search is off by default and needs a separate Tavily key. Local editing needs no AI.

4. External services/tools/platforms
No CrispOffice backend, analytics, advertising or tracking. Network access occurs only on user action or to user-configured services:
- AI assistant: user-chosen OpenAI-compatible endpoint (presets: Nebius, Scaleway, Hetzner, OpenAI, Mistral, OpenRouter, Groq, Together AI, Cerebras, Google Gemini, Cohere, Hugging Face, Requesty, local Ollama, or custom URL), called directly with the user's key. Optional web search calls Tavily (api.tavily.com).
- On-demand downloads from Hugging Face (huggingface.co) for spelling, grammar, language and OCR packs; optional link-safety lists from raw.githubusercontent.com (phishdestroy/destroylist) and hole.cert.pl (CERT Polska).
- Optional Mail, Calendar, Tasks and Contacts: only accounts the user adds with their own providers (IMAP/SMTP, Gmail, Microsoft 365/Exchange or compatible servers), connected directly from the device.
- Optional Zotero library access for citations.
- Links open crispstro.be (support/privacy) or github.com (source).
No analytics, crash, advertising or social SDKs. System services: Files picker, share sheet, printing, photo picker only when inserting a photo (Info.plist).

5. Regional differences
None. No region-specific features, content or behavior; the app works the same in every territory where offered. Interface languages: English, German, Arabic.

6. Regulated industry / protected material
General-purpose productivity app, not a regulated medical, financial, legal or gambling service; gives no regulated advice or credentials. It opens user-supplied files and bundles no third-party copyrighted content or templates; built-in samples are generated by CrispOffice. Open-source components and licences are in Account > About > Open-source licences and the public repository. Microsoft, Word, Excel and PowerPoint are named only for file-format compatibility; CrispOffice is independent and not affiliated with Microsoft.

7. In-app purchases
None. No in-app purchases, subscriptions, restore purchases or paid content; all features are included with the app download."""


def review_attachments(detail_id):
    return listing(f"/v1/appStoreReviewDetails/{detail_id}/appStoreReviewAttachments",
                   {"fields[appStoreReviewAttachments]": "fileName,fileSize,assetDeliveryState"})


def ios_review_notes(version_id):
    record = request(f"/v1/appStoreVersions/{version_id}/appStoreReviewDetail")["data"]
    if not record:
        raise ValueError("iOS App Review detail does not exist yet")
    attachments = review_attachments(record["id"])
    complete = [item for item in attachments
                if item["attributes"].get("assetDeliveryState", {}).get("state") == "COMPLETE"]
    if complete:
        names = ", ".join(item["attributes"].get("fileName", "attachment") for item in complete[:2])
        recording = (
            f"Attached: {names}, a continuous screen recording made on a physical iPhone or iPad with "
            f"build {build_number('IOS')}, starting at app launch from the Home Screen. It shows the complete "
            "local workflow below and contains no account, IAP or UGC flow."
        )
    else:
        recording = (
            f"Not yet attached. A continuous screen recording made on a physical iPhone or iPad with build "
            f"{build_number('IOS')} will be attached to App Review Information before the reply is sent."
        )
    notes = IOS_REVIEW_RESPONSE.replace("{recording}", recording)
    size = len(notes.encode())
    if size > 4000:
        raise ValueError(f"iOS App Review notes exceed Apple's 4000-byte limit ({size} bytes)")
    attributes(f"/v1/appStoreReviewDetails/{record['id']}", "appStoreReviewDetails", record["id"],
               {"notes": notes})
    return size, bool(complete)


def attach_review_attachment(version_id, path):
    file = Path(path)
    if not file.is_file():
        raise ValueError(f"Attachment does not exist: {file}")
    data = file.read_bytes()
    if not data:
        raise ValueError("Attachment is empty")
    record = request(f"/v1/appStoreVersions/{version_id}/appStoreReviewDetail")["data"]
    if not record:
        raise ValueError("iOS App Review detail does not exist yet")
    existing = review_attachments(record["id"])
    if any(item["attributes"].get("fileName") == file.name
           and item["attributes"].get("assetDeliveryState", {}).get("state") == "COMPLETE"
           for item in existing):
        print(f"Attachment already uploaded: {file.name}")
        return
    reserve = request("/v1/appStoreReviewAttachments", method="POST", data={"data": {
        "type": "appStoreReviewAttachments",
        "attributes": {"fileName": file.name, "fileSize": len(data)},
        "relationships": {"appStoreReviewDetail": link("appStoreReviewDetails", record["id"])},
    }})["data"]
    asset_id = reserve["id"]
    operations = reserve["attributes"].get("uploadOperations") or []
    if not operations:
        raise ValueError("Apple returned no upload operations for the review attachment")
    for operation in operations:
        if urllib.parse.urlsplit(operation["url"]).scheme != "https":
            raise ValueError("Apple asset upload is not HTTPS")
        offset, length = operation["offset"], operation["length"]
        headers = {header["name"]: header["value"] for header in operation.get("requestHeaders", [])}
        upload = urllib.request.Request(operation["url"], data=data[offset:offset + length], headers=headers,
                                        method=operation["method"])
        with urllib.request.urlopen(upload, timeout=300):
            pass
    attributes(f"/v1/appStoreReviewAttachments/{asset_id}", "appStoreReviewAttachments", asset_id,
               {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()})
    for attempt in range(30):
        asset = request(f"/v1/appStoreReviewAttachments/{asset_id}",
                        {"fields[appStoreReviewAttachments]": "fileName,assetDeliveryState"})["data"]
        state = asset["attributes"].get("assetDeliveryState", {}).get("state")
        if state == "COMPLETE":
            print(f"Uploaded review attachment: {file.name} ({len(data)} bytes)")
            return
        if state == "FAILED":
            raise ValueError(f"Apple rejected the review attachment: {file.name}")
        time.sleep(10)
    raise ValueError(f"Apple is still processing the review attachment: {file.name}")


def version_by_platform(app, platform):
    versions = listing(f"/v1/apps/{app}/appStoreVersions")
    matches = [item for item in versions if item["attributes"]["platform"] == platform
               and item["attributes"]["versionString"] in ("1.0", "1.0.0")]
    if len(matches) != 1:
        raise ValueError(f"Expected one {platform} CrispOffice 1.0 version")
    return matches[0]


def prepare_ios(app):
    ios = version_by_platform(app, "IOS")
    mac = version_by_platform(app, "MAC_OS")
    configure_review_contact("IOS", app, ios["id"])
    notes_size, recording_attached = ios_review_notes(ios["id"])
    print(f"iOS App Review notes saved ({notes_size} bytes); physical-device recording attached: {recording_attached}")
    if not ios["attributes"].get("copyright") and mac["attributes"].get("copyright"):
        attributes(f"/v1/appStoreVersions/{ios['id']}", "appStoreVersions", ios["id"],
                   {"copyright": mac["attributes"]["copyright"]})
    localization_type = "appStoreVersionLocalizations"
    ios_loc = next(item for item in listing(f"/v1/appStoreVersions/{ios['id']}/{localization_type}")
                   if item["attributes"]["locale"] == "en-GB")
    mac_loc = next(item for item in listing(f"/v1/appStoreVersions/{mac['id']}/{localization_type}")
                   if item["attributes"]["locale"] == "en-GB")
    values = {
        "description": (
            "CrispOffice is a local office workspace for iPhone and iPad. Open and edit Word documents, "
            "Excel spreadsheets and PowerPoint presentations. Work with files on your device or from a "
            "location you choose in Files. Save your changes or export a copy.\n\n"
            "The optional AI assistant connects to a compatible service you configure. You choose the "
            "document context to share and review proposed edits before applying them. Optional web search "
            "requires a Tavily key. Local document editing works without an AI account."
        ),
        "keywords": "office,docx,xlsx,pptx,word,spreadsheet,presentation,pdf,documents",
        "supportUrl": mac_loc["attributes"]["supportUrl"],
    }
    missing = {key: value for key, value in values.items() if not ios_loc["attributes"].get(key)}
    if missing:
        attributes(f"/v1/{localization_type}/{ios_loc['id']}", localization_type, ios_loc["id"], missing)
        print(f"Filled iOS en-GB fields: {', '.join(missing)}")
    return ios_loc["id"]


def upload_screenshots(directory):
    localization_id = prepare_ios(app_id())
    variants = {"iphone": "APP_IPHONE_67", "ipad": "APP_IPAD_PRO_3GEN_129"}
    for device, display in variants.items():
        files = sorted(Path(directory, f"crisp-office-{device}-app-store-screenshots").glob("*.png"))
        if len(files) != 3:
            raise ValueError(f"Expected three tested {device} screenshots")
        destination = f"/v1/appStoreVersionLocalizations/{localization_id}/appScreenshotSets"
        sets = listing(destination, {"filter[screenshotDisplayType]": display})
        if sets:
            screenshot_set = sets[0]["id"]
        else:
            screenshot_set = request("/v1/appScreenshotSets", method="POST", data={"data": {
                "type": "appScreenshotSets", "attributes": {"screenshotDisplayType": display},
                "relationships": {"appStoreVersionLocalization": link("appStoreVersionLocalizations", localization_id)},
            }})["data"]["id"]
        initial = listing(f"/v1/appScreenshotSets/{screenshot_set}/appScreenshots")
        names = {asset["attributes"]["fileName"] for asset in initial}
        if names and not names.issubset({file.name for file in files}):
            print(f"{device} already has screenshots; preserving those assets")
            continue
        screenshot_ids = []
        for file in files:
            if file.name in names:
                screenshot_ids.append(next(asset["id"] for asset in initial
                                           if asset["attributes"]["fileName"] == file.name))
                continue
            data = file.read_bytes()
            reserve = request("/v1/appScreenshots", method="POST", data={"data": {
                "type": "appScreenshots", "attributes": {"fileName": file.name, "fileSize": len(data)},
                "relationships": {"appScreenshotSet": link("appScreenshotSets", screenshot_set)},
            }})["data"]
            asset_id = reserve["id"]
            screenshot_ids.append(asset_id)
            for operation in reserve["attributes"]["uploadOperations"]:
                if urllib.parse.urlsplit(operation["url"]).scheme != "https":
                    raise ValueError("Apple asset upload is not HTTPS")
                offset, length = operation["offset"], operation["length"]
                headers = {header["name"]: header["value"] for header in operation["requestHeaders"]}
                upload = urllib.request.Request(operation["url"], data[offset:offset + length], headers,
                                                method=operation["method"])
                with urllib.request.urlopen(upload, timeout=100):
                    pass
            attributes(f"/v1/appScreenshots/{asset_id}", "appScreenshots", asset_id,
                       {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()})
        for attempt in range(24):
            assets = listing(f"/v1/appScreenshotSets/{screenshot_set}/appScreenshots")
            state = {asset["id"]: asset["attributes"]["assetDeliveryState"]["state"] for asset in assets}
            values = [state.get(asset_id) for asset_id in screenshot_ids]
            if all(value == "COMPLETE" for value in values):
                print(f"{device}: all screenshot assets processed")
                break
            if "FAILED" in values:
                raise ValueError(f"{device}: Apple rejected a screenshot asset")
            time.sleep(10)
        else:
            raise ValueError(f"{device}: Apple is still processing screenshot assets")


def submit_store(platform, app, version, build, stage_only=False):
    version_id = version["id"]
    submissions = listing(f"/v1/apps/{app}/reviewSubmissions")
    submissions = [item for item in submissions if item["attributes"]["platform"] == platform]
    platform_state = version["attributes"].get("appVersionState")
    if platform_state in {"WAITING_FOR_REVIEW", "IN_REVIEW", "ACCEPTED", "PENDING_DEVELOPER_RELEASE"}:
        print(f"{platform} is already {platform_state}")
        return
    existing_build = request(f"/v1/appStoreVersions/{version_id}/build").get("data")
    if not existing_build or existing_build["id"] != build["id"]:
        request(f"/v1/appStoreVersions/{version_id}/relationships/build", method="PATCH",
                data=link("builds", build["id"]))
    configure_review_contact(platform, app, version_id)
    if platform == "MAC_OS":
        mac_review_notes(version_id)
    if stage_only:
        print(f"{platform} build staged for App Review")
        return
    if platform == "MAC_OS":
        unresolved = [item for item in submissions if item["attributes"]["state"] == "UNRESOLVED_ISSUES"]
        if unresolved and os.environ.get("MAC_REVIEW_REPLY_SENT") != "yes":
            raise ValueError("The rejected Mac submission remains open for its App Review reply")
        for item in unresolved:
            previous_id = item["id"]
            attributes(f"/v1/reviewSubmissions/{previous_id}", "reviewSubmissions", previous_id,
                       {"canceled": True})
            for attempt in range(24):
                current = request(f"/v1/reviewSubmissions/{previous_id}")["data"]
                if current["attributes"]["state"] == "COMPLETE":
                    break
                time.sleep(10)
            else:
                raise ValueError("The old Mac review submission has not finished closing")
    drafts = [item for item in submissions if item["attributes"]["state"] == "READY_FOR_REVIEW"]
    if len(drafts) > 1:
        raise ValueError(f"More than one {platform} App Review draft")
    if drafts:
        submission = drafts[0]
    else:
        submission = request("/v1/reviewSubmissions", method="POST", data={"data": {
            "type": "reviewSubmissions", "attributes": {"platform": platform},
            "relationships": {"app": link("apps", app)},
        }})["data"]
    submission_id = submission["id"]
    items = listing(f"/v1/reviewSubmissions/{submission_id}/items", {"include": "appStoreVersion"})
    matching = [item for item in items if item.get("relationships", {}).get("appStoreVersion", {})
                .get("data", {}).get("id") == version_id]
    if len(matching) != len(items):
        raise ValueError(f"The {platform} App Review draft contains additional items")
    if not matching:
        request("/v1/reviewSubmissionItems", method="POST", data={"data": {
            "type": "reviewSubmissionItems", "relationships": {
                "reviewSubmission": link("reviewSubmissions", submission_id),
                "appStoreVersion": link("appStoreVersions", version_id),
            },
        }})
    path = f"/v1/reviewSubmissions/{submission_id}"
    attributes(path, "reviewSubmissions", submission_id, {"submitted": True})
    final = request(path)["data"]
    print(f"{platform} App Review submission: {final['attributes']['state']}")


if __name__ == "__main__":
    operation = sys.argv[1] if len(sys.argv) > 1 else "inspect"
    if operation == "ios-profile":
        ios_profile(sys.argv[2])
    elif operation == "uploaded":
        builds = matching_builds(app_id(), sys.argv[2])
        if any(build["attributes"]["processingState"] in ("VALID", "PROCESSING") for build in builds):
            print("true")
        else:
            print("false")
    elif operation == "prepare-ios":
        prepare_ios(app_id())
    elif operation == "ios-review-notes":
        notes_size, recording_attached = ios_review_notes(version_by_platform(app_id(), "IOS")["id"])
        print(f"Saved iOS Guideline 2.1 notes ({notes_size} bytes); physical-device recording attached: {recording_attached}")
    elif operation == "attach-review":
        ios = version_by_platform(app_id(), "IOS")
        configure_review_contact("IOS", app_id(), ios["id"])
        attach_review_attachment(ios["id"], sys.argv[2])
        notes_size, recording_attached = ios_review_notes(ios["id"])
        print(f"Updated iOS Guideline 2.1 notes ({notes_size} bytes); physical-device recording attached: {recording_attached}")
    elif operation == "mac-review-notes":
        mac_review_notes(version_by_platform(app_id(), "MAC_OS")["id"])
        print("Saved the macOS entitlement explanation in App Review Information")
    elif operation == "inspect-beta":
        inspect_beta(sys.argv[2])
    elif operation == "invite-ios-owner":
        invite_owner()
    elif operation == "screenshots":
        upload_screenshots(sys.argv[2])
    elif operation in ("testflight", "submit", "stage-ios", "wait-testflight", "wait-submit", "wait-stage-mac"):
        platform = sys.argv[2]
        app, version, build = (await_release(platform) if operation.startswith("wait-")
                               else release_records(platform))
        if operation in ("testflight", "wait-testflight"):
            configure_testflight(app, build)
        else:
            submit_store(platform, app, version, build, stage_only=operation in ("stage-ios", "wait-stage-mac"))
    else:
        inspect()
