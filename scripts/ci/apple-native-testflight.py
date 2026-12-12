#!/usr/bin/env python3
"""Protected GitHub-hosted TestFlight upload and internal group verification. No local signing fallback."""
import base64
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import signal
import subprocess
import sys
import tarfile
import time
import urllib.error
import urllib.parse
import urllib.request


class DeliveryError(Exception):
    pass


class StoreHTTPError(DeliveryError):
    def __init__(self, status):
        super().__init__(f"App Store Connect request failed (HTTP {status}); no credentials logged")
        self.status = status


def require(ok, message):
    if not ok:
        raise DeliveryError(message)


# The repository's two existing visionOS App Store records, including their
# original private keychain namespaces, have independent delivery settings.
PRODUCTS = {
    "vision": ("PlankVision", "PLANK", "la.instinctual.PLANK.Client.Vision", "PLANK_VISION"),
    "avp-relay": ("PlankAVPRelay", "PLANK AVP Relay", "la.instinctual.PLANK.AVPrelay", "PLANK_AVP_RELAY"),
}


def runner_directory():
    require(sys.platform == "darwin" and os.environ.get("GITHUB_ACTIONS") == "true"
            and os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted"
            and os.environ.get("GITHUB_EVENT_NAME") == "workflow_dispatch"
            and os.environ.get("GITHUB_REPOSITORY") == "instinctual/plank"
            and os.environ.get("GITHUB_REF") == "refs/heads/main",
            "TestFlight requires a protected manual dispatch on main")
    root = Path(os.environ["RUNNER_TEMP"])
    require(root.is_absolute() and root.is_dir(), "Invalid runner scratch directory")
    return root / "plank-apple-credentials"


def cleanup(directory):
    if directory.exists():
        require(not directory.is_symlink() and directory.stat().st_uid == os.getuid(),
                "Unsafe credential cleanup path")
        shutil.rmtree(directory)


def failure_summary(text):
    # Only fixed labels/numeric codes may enter public logs. Never echo Apple
    # account names, provisioning contents, identities or API response bodies.
    patterns = {
        "missing-account": r"no accounts|no account for|not logged in",
        "missing-team": r"no team|requires a development team|could not find.*team",
        "missing-profile": r"no profiles|requires a provisioning profile|could not find.*profile",
        "missing-signing-certificate": r"no signing certificate|no valid.*certificate|requires a signing certificate",
        "unsigned-archive": r"not signed|unsigned|signing identity.*(?:missing|invalid)|no signing identity",
        "cloud-signing-denied": r"cloud signing.*(?:permission|denied)|not.*permission.*cloud",
        "authentication-failed": r"authentication.*fail|unable to authenticate|failed to authenticate|failed to log in",
        "provisioning-failed": r"failed.*provision|provision.*failed",
        "invalid-export-method": r"unsupported.*(?:method|distribution)|does not support.*method|invalid.*export.*method",
        "invalid-archive": r"invalid archive|archive.*not.*valid|not a.*app archive",
        "invalid-entitlements": r"(?:invalid|mismatch|not.*match|not.*support).*entitlement|entitlement.*(?:invalid|mismatch)",
        "upload-rejected": r"upload.*failed|validation failed|asset validation failed|ITMS-\d+",
    }
    categories = [name for name, pattern in patterns.items() if re.search(pattern, text, re.I)]
    codes = sorted(set(re.findall(r"(?:Code\s*=\s*|Error Code: |ITMS-)(-?\d+)\b", text)))
    return f"Apple codes {','.join(codes) or 'unavailable'}; categories {','.join(categories) or 'unclassified'}"


def command(stage, args, **kwargs):
    # Raw Apple output can include account metadata. Never publish it or secret argv.
    result = subprocess.run(args, capture_output=True, **kwargs)
    if result.returncode:
        text = result.stderr.decode(errors="replace") + result.stdout.decode(errors="replace")
        raise DeliveryError(f"{stage} failed (exit {result.returncode}; {failure_summary(text)})")
    return result.stdout


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def raw_signature(der):
    # ES256 uses a 64-byte r||s signature; OpenSSL produces ASN.1 DER.
    require(8 <= len(der) <= 72 and der[0] == 0x30 and der[1] == len(der) - 2, "Invalid ES256 signature")
    pos = 2
    values = []
    for _ in range(2):
        require(pos + 2 <= len(der) and der[pos] == 2, "Invalid ES256 integer")
        length = der[pos + 1]
        pos += 2
        require(0 < length <= 33 and pos + length <= len(der), "Invalid ES256 length")
        value = der[pos:pos + length]
        require(not value[0] & 0x80, "Negative ES256 integer")
        value = value.lstrip(b"\0")
        require(len(value) <= 32, "Oversized ES256 integer")
        values.append(value.rjust(32, b"\0"))
        pos += length
    require(pos == len(der), "Trailing ES256 data")
    return b"".join(values)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        raise DeliveryError("Refusing to redirect an authenticated Apple API request")


class Store:
    def __init__(self, key_file, key_id, issuer):
        self.key_file, self.key_id, self.issuer = key_file, key_id, issuer
        self.http = urllib.request.build_opener(NoRedirect())

    def token(self):
        header = b64(json.dumps({"alg": "ES256", "kid": self.key_id, "typ": "JWT"}).encode())
        now = int(time.time())
        payload = b64(json.dumps({"iss": self.issuer, "iat": now - 5, "exp": now + 600,
                                  "aud": "appstoreconnect-v1"}).encode())
        data = (header + "." + payload).encode()
        signature = command("Apple API authentication", ["openssl", "dgst", "-sha256", "-sign", str(self.key_file)], input=data)
        return header + "." + payload + "." + b64(raw_signature(signature))

    def request(self, path, body=None, *, method=None):
        require(path.startswith("/") and not path.startswith("//"), "Invalid Apple API path")
        method = method or ("POST" if body is not None else "GET")
        require(method in ("GET", "POST", "PATCH")
                and ((method == "GET") == (body is None)), "Invalid Apple API operation")
        request = urllib.request.Request("https://api.appstoreconnect.apple.com/v1" + path,
            data=json.dumps(body).encode() if body is not None else None,
            method=method,
            headers={"Authorization": "Bearer " + self.token(), "Content-Type": "application/json"})
        try:
            with self.http.open(request, timeout=30) as response:
                data = response.read(4 * 1024 * 1024)
                return json.loads(data) if data else {}
        except urllib.error.HTTPError as error:
            raise StoreHTTPError(error.code) from None
        except urllib.error.URLError:
            raise DeliveryError("App Store Connect could not be reached; no credentials logged") from None


def export_options(product, external_eligible):
    require(external_eligible in ("true", "false"), "Invalid TestFlight audience")
    require(external_eligible == "false" or product == "vision",
            "Only Vision supports external beta review")
    return {"method": "app-store-connect", "destination": "upload",
            "signingStyle": "automatic", "manageAppVersionAndBuildNumber": False,
            "uploadSymbols": True, "testFlightInternalTestingOnly": external_eligible == "false"}


def validate_audience(item, options):
    expected = "INTERNAL_ONLY" if options["testFlightInternalTestingOnly"] else "APP_STORE_ELIGIBLE"
    require(item["attributes"].get("buildAudienceType") == expected,
            "Unexpected TestFlight audience. Inspect the existing build in App Store Connect")


def validate_export_policy(policy):
    # This must come from the protected environment after the operator confirms
    # both crypto and distribution scope. It is not an app-wide/fork default.
    require(policy in ("", "standard-no-france"), "Unrecognized confirmed app export policy")


def ensure_export_compliance(store, item, policy):
    validate_export_policy(policy)
    attrs = item["attributes"]
    require(attrs.get("processingState") == "VALID" and not attrs.get("expired"),
            "Export metadata requires a processed, unexpired build")
    current = attrs.get("usesNonExemptEncryption")
    if not policy:
        require(type(current) is bool,
                "Apple processed the build. Complete its export-compliance questionnaire in TestFlight, then assign it to the internal group")
        return item

    # Standard third-party cryptography, no proprietary algorithms and no France
    # distribution: apply the operator-approved questionnaire result, not a claim
    # that the app has no encryption or only uses Apple's OS cryptography.
    require(current is None or current is False,
            "Existing export compliance conflicts with the confirmed app policy; review before changing it")
    build_id = item["id"]
    path = f"/builds/{build_id}"
    if current is None:
        store.request(path, {"data": {"type": "builds", "id": build_id,
            "attributes": {"usesNonExemptEncryption": False}}}, method="PATCH")
    saved = store.request(path)["data"]
    require(saved.get("id") == build_id
            and saved["attributes"].get("usesNonExemptEncryption") is False
            and saved["attributes"].get("processingState") == "VALID"
            and not saved["attributes"].get("expired"),
            "Confirmed app export compliance could not be verified after saving")
    print("Confirmed app export policy saved and verified", flush=True)
    return saved


def verify_receipt(receipt, archive, source, bundle, version, build):
    require(receipt.get("signed") is False and receipt.get("platform") == "device"
            and receipt.get("configuration") == "Release"
            and receipt.get("parent_commit") == source and receipt.get("bundle_id") == bundle
            and receipt.get("version") == version and receipt.get("build_number") == build
            and receipt.get("artifact") == archive.name, "Archive provenance mismatch")
    with archive.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    require(digest == receipt.get("artifact_sha256"), "Archive checksum mismatch")


def poll_build(store, app_id, build, version, deadline):
    query = urllib.parse.urlencode({"filter[app]": app_id, "filter[version]": build,
                                   "filter[preReleaseVersion.version]": version,
                                   "filter[preReleaseVersion.platform]": "VISION_OS"})
    while time.monotonic() < deadline:
        candidates = store.request("/builds?" + query)["data"]
        require(len(candidates) <= 1, "Ambiguous processed build")
        if candidates:
            item = candidates[0]
            state = item["attributes"]["processingState"]
            print(f"Apple processing: {state}", flush=True)
            require(state not in ("FAILED", "INVALID"), "Apple rejected the uploaded build; inspect App Store Connect")
            if state == "VALID":
                return item
        time.sleep(20)
    raise DeliveryError("Upload completed, but Apple processing is still pending; inspect TestFlight before uploading again")


def poll_internal_testing(store, build_id, deadline):
    pending = {"PROCESSING", "READY_FOR_BETA_TESTING"}
    while time.monotonic() < deadline:
        details = store.request(f"/builds/{build_id}/buildBetaDetail")["data"]["attributes"]
        state = details.get("internalBuildState")
        if state == "IN_BETA_TESTING":
            return state
        require(state in pending,
                "Apple has not enabled internal testing; inspect export compliance and beta status in TestFlight")
        time.sleep(10)
    raise DeliveryError("The build is assigned, but Apple has not enabled internal testing yet; do not upload a duplicate")


def group_contains_build(store, group_id, build_id):
    endpoint = f"/betaGroups/{group_id}/relationships/builds"
    path = endpoint + "?limit=200"
    visited = set()
    while path not in visited:
        visited.add(path)
        page = store.request(path)
        if any(link["type"] == "builds" and link["id"] == build_id for link in page["data"]):
            return True
        following = page.get("links", {}).get("next")
        if not following:
            return False
        target = urllib.parse.urlsplit(following)
        require(target.scheme == "https" and target.netloc == "api.appstoreconnect.apple.com"
                and target.path == "/v1" + endpoint and target.query and not target.fragment,
                "Unexpected Apple internal-group pagination link")
        path = endpoint + "?" + target.query
    raise DeliveryError("Apple repeated an internal-group pagination link")


def ensure_internal_testing(store, group_id, build_id, deadline, *, automatic=False):
    requested = False
    while time.monotonic() < deadline:
        try:
            if group_contains_build(store, group_id, build_id):
                return poll_internal_testing(store, build_id, deadline)
            # Automatic groups reject manual assignment while Apple is still
            # propagating the build. Both modes require exact membership and state.
            if not automatic and not requested:
                try:
                    store.request(f"/betaGroups/{group_id}/relationships/builds",
                                  {"data": [{"type": "builds", "id": build_id}]})
                except StoreHTTPError as error:
                    # Automatic distribution may assign the build at the same time.
                    if error.status != 409:
                        raise
                requested = True
        except StoreHTTPError as error:
            # Newly processed builds and their beta details can appear separately.
            if error.status != 404:
                raise
        time.sleep(10)
    raise DeliveryError("Apple has not confirmed the build in its internal group; check the existing upload in TestFlight")


def stage_signing_entitlements(archive, directory, bundle, team, prefix, app_name="PLANK"):
    require(re.fullmatch(r"[A-Z0-9]{10}", prefix), "Invalid application identifier prefix")
    app = archive / "Products/Applications" / (app_name + ".app")
    info_path = app / "Info.plist"
    info = plistlib.loads(info_path.read_bytes())
    # Public compilation has no provisioning prefix. Bind drawing receipts to
    # the distributing account at packaging, not a contributor or empty prefix.
    group = prefix + ".la.instinctual.PLANK.DrawingRegistration"
    info["PLANKRegistrationAccessGroup"] = group
    info_path.write_bytes(plistlib.dumps(info))
    entitlements = directory / "distribution-entitlements.plist"
    entitlements.write_bytes(plistlib.dumps({
        "application-identifier": prefix + "." + bundle,
        "com.apple.developer.team-identifier": team,
        "keychain-access-groups": [prefix + "." + bundle, group],
        "get-task-allow": False,
    }))
    # Preserve requested entitlements for Apple's export re-signing. This
    # local ad-hoc seal is NOT the final distribution signature.
    command("archive entitlement preparation", ["codesign", "--force", "--sign", "-",
        "--entitlements", str(entitlements), "--generate-entitlement-der", str(app)])


def interrupted(signum, frame):
    raise DeliveryError("Delivery interrupted; removing temporary API credentials")


def main():
    directory = runner_directory()
    if sys.argv[1:] == ["--cleanup"]:
        cleanup(directory)
        return
    require(not sys.argv[1:], "Unexpected delivery arguments")
    # Limit credential lifetime to this process and Apple tools. No secrets in child environments.
    material = {name: os.environ.pop(name, "") for name in
                ("PLANK_ASC_KEY_ID", "PLANK_ASC_ISSUER_ID", "PLANK_ASC_PRIVATE_KEY")}
    require(all(material.values()), "Missing protected App Store Connect credentials")
    key_id, issuer = material["PLANK_ASC_KEY_ID"], material["PLANK_ASC_ISSUER_ID"]
    require(re.fullmatch(r"[A-Z0-9]{10}", key_id) and re.fullmatch(r"[A-Fa-f0-9-]{36}", issuer), "Invalid API key metadata")
    team = os.environ.get("PLANK_APPLE_TEAM_ID", "")
    product = os.environ["PLANK_TESTFLIGHT_PRODUCT"]
    require(product in PRODUCTS, "Unknown TestFlight product")
    project, app_name, bundle, config_key = PRODUCTS[product]
    options = export_options(product, os.environ.get("PLANK_VISION_EXTERNAL_ELIGIBLE", "false"))
    app_id = os.environ.get(config_key + "_APP_ID", "")
    group_id = os.environ.get(config_key + "_GROUP_ID", "")
    require(re.fullmatch(r"[A-Z0-9]{10}", team) and app_id.isdecimal() and re.fullmatch(r"[A-Za-z0-9-]+", group_id),
            "Configure the protected Team, App Store app and internal beta group first")
    export_policy = os.environ.get(config_key + "_EXPORT_POLICY", "")
    validate_export_policy(export_policy)
    source = os.environ["EXPECTED_SOURCE_SHA"]
    require(command("checkout verification", ["git", "rev-parse", "HEAD"]).decode().strip() == source == os.environ["GITHUB_SHA"],
            "Signing checkout does not match requested source")
    scratch = directory.parent
    incoming = scratch / "plank-apple-input"
    tar = incoming / (project + ".xcarchive.tar.gz")
    receipt = json.loads((incoming / "provenance.json").read_text())
    version, build = os.environ["PLANK_NATIVE_VERSION"], os.environ["PLANK_NATIVE_BUILD"]
    require(version == (Path(__file__).resolve().parents[2] / "packaging/VERSION").read_text().strip(),
            "TestFlight version differs from the checked-out PLANK version")
    verify_receipt(receipt, tar, source, bundle, version, build)
    directory.mkdir(mode=0o700)
    signal.signal(signal.SIGTERM, interrupted)
    signal.signal(signal.SIGINT, interrupted)
    try:
        key = directory / f"AuthKey_{key_id}.p8"
        with key.open("x") as stream:
            os.fchmod(stream.fileno(), 0o600)
            stream.write(material.pop("PLANK_ASC_PRIVATE_KEY"))
        material.clear()
        store = Store(key, key_id, issuer)
        app = store.request(f"/apps/{app_id}")["data"]
        require(app["attributes"]["bundleId"] == bundle, "App Store application does not match this archive")
        group = store.request(f"/betaGroups/{group_id}?include=app")["data"]
        require(group["attributes"].get("isInternalGroup") is True
                and group["relationships"]["app"]["data"]["id"] == app_id,
                "Only this app's configured internal test group may receive builds")
        with tarfile.open(tar) as stream:
            require(all(Path(item.name).parts[0] == project + ".xcarchive" for item in stream.getmembers()),
                    "Unexpected archive root")
            stream.extractall(directory, filter="data")
        archive = directory / (project + ".xcarchive")
        info = plistlib.loads((archive / "Products/Applications" / (app_name + ".app") / "Info.plist").read_bytes())
        require(info["CFBundleIdentifier"] == bundle and info["CFBundleVersion"] == build
                and info["CFBundleShortVersionString"] == version, "Archived application metadata mismatch")
        identifiers = store.request("/bundleIds?" + urllib.parse.urlencode({"filter[identifier]": bundle}))["data"]
        require(len(identifiers) == 1, "Distribution account must own this bundle identifier")
        stage_signing_entitlements(archive, directory, bundle, team, identifiers[0]["attributes"]["seedId"], app_name)
        options_file = directory / "ExportOptions.plist"
        options_file.write_bytes(plistlib.dumps(dict(options, teamID=team)))
        # Apple cloud signing: no developer's Keychain export or reusable private signing key on CI.
        command("TestFlight cloud signing/upload", ["xcodebuild", "-exportArchive", "-archivePath", str(archive),
            "-exportOptionsPlist", str(options_file), "-exportPath", str(directory / "export"),
            "-allowProvisioningUpdates", "-authenticationKeyPath", str(key),
            "-authenticationKeyID", key_id, "-authenticationKeyIssuerID", issuer])
        print(f"{app_name} archive uploaded; waiting for Apple processing", flush=True)
        item = poll_build(store, app_id, build, version, time.monotonic() + 25 * 60)
        validate_audience(item, options)
        item = ensure_export_compliance(store, item, export_policy)
        internal_state = ensure_internal_testing(
            store, group_id, item["id"], time.monotonic() + 5 * 60,
            automatic=group["attributes"].get("hasAccessToAllBuilds") is True)
        delivery = scratch / "plank-apple-delivery"
        delivery.mkdir()
        receipt.update(testflight_build_id=item["id"], processing_state="VALID", internal_group_assigned=True,
                       build_audience=item["attributes"]["buildAudienceType"],
                       export_compliance_policy=export_policy or "app-store-connect",
                       internal_testing_state=internal_state)
        (delivery / "testflight.json").write_text(json.dumps(receipt, indent=2) + "\n")
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as stream:
            stream.write(f"### {app_name} TestFlight\n\nVersion {version}, build {build}: processed and assigned to the internal group. "
                         "Install using TestFlight on Apple Vision Pro. No App Store release was submitted.\n")
            if not options["testFlightInternalTestingOnly"]:
                stream.write("External beta review is available as a separate step. No external group was changed.\n")
    finally:
        material.clear()
        cleanup(directory)


if __name__ == "__main__":
    try:
        main()
    except (DeliveryError, OSError, ValueError, KeyError) as error:
        print("TestFlight: " + (str(error) if isinstance(error, DeliveryError) else "local setup/response validation failed"), file=sys.stderr)
        sys.exit(1)
