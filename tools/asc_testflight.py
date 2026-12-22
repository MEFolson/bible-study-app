#!/usr/bin/env python3
"""App Store Connect helpers for TestFlight upload follow-up and status checks.

Secrets stay in the process environment. This script never writes the API key
to disk. Temporary key files used by xcodebuild are the workflow's job to
create and delete.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from typing import Any, Callable, Iterable, Mapping, Optional

API_BASE = "https://api.appstoreconnect.apple.com"
DEFAULT_APP_ID = "6833438092"
DEFAULT_PUBLIC_LINK_ID = "WHB5rhqx"
JWT_AUDIENCE = "appstoreconnect-v1"
JWT_LIFETIME_SECONDS = 19 * 60
FAILED_PROCESSING_STATES = {"FAILED", "INVALID"}
REVIEW_ALREADY_OPEN = {
    "WAITING_FOR_REVIEW",
    "IN_REVIEW",
    "APPROVED",
}
EXTERNAL_STATES_NEEDING_REVIEW = {"READY_FOR_BETA_SUBMISSION"}
EXTERNAL_STATES_ALREADY_SUBMITTED = {
    "WAITING_FOR_BETA_REVIEW",
    "IN_BETA_REVIEW",
    "BETA_APPROVED",
    "READY_FOR_BETA_TESTING",
    "IN_BETA_TESTING",
}
EXTERNAL_STATES_BLOCKING = {
    "PROCESSING_EXCEPTION",
    "MISSING_EXPORT_COMPLIANCE",
    "EXPIRED",
    "BETA_REJECTED",
    "NOT_APPLICABLE",
}

HttpFn = Callable[[str, str, Mapping[str, str], Optional[bytes]], tuple[int, Any]]


class AscError(RuntimeError):
    """Raised when App Store Connect returns an unexpected response."""


class GuardrailError(ValueError):
    """Raised when an internal build would be sent toward external testers."""


def parse_bool(value: Any) -> bool:
    if isinstance(value, bool):
        return value
    text = str(value).strip().lower()
    if text in {"1", "true", "yes", "on"}:
        return True
    if text in {"0", "false", "no", "off", ""}:
        return False
    raise ValueError(f"not a boolean: {value!r}")


def check_external_assignment_guardrail(distribution: str, assign_external_group: Any) -> None:
    """Refuse external group assignment for internal-only uploads."""
    assign = parse_bool(assign_external_group)
    dist = (distribution or "").strip()
    if assign and dist == "internal":
        raise GuardrailError(
            "assign_external_group is true while distribution is internal. "
            "Refusing before upload so an internal build cannot reach external testers."
        )
    if assign and dist != "external-eligible":
        raise GuardrailError(
            f"assign_external_group requires distribution=external-eligible, got {dist!r}."
        )


def normalize_private_key(raw: str) -> str:
    text = (raw or "").strip()
    if "\\n" in text and "-----BEGIN" in text:
        text = text.replace("\\n", "\n")
    if "-----BEGIN" not in text:
        raise AscError("App Store Connect private key is not a PEM document")
    if not text.endswith("\n"):
        text += "\n"
    return text


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _b64url_decode(text: str) -> bytes:
    padding = "=" * ((4 - len(text) % 4) % 4)
    return base64.urlsafe_b64decode(text + padding)


def make_asc_jwt(
    issuer_id: str,
    key_id: str,
    private_key_pem: str,
    *,
    now: Optional[int] = None,
    lifetime_seconds: int = JWT_LIFETIME_SECONDS,
) -> str:
    """Return an ES256 JWT accepted by the App Store Connect API."""
    if not issuer_id or not key_id:
        raise AscError("issuer id and key id are required to sign an App Store Connect JWT")
    if lifetime_seconds <= 0 or lifetime_seconds > 20 * 60:
        raise AscError("JWT lifetime must be between 1 second and 20 minutes")
    try:
        from cryptography.hazmat.primitives import hashes, serialization
        from cryptography.hazmat.primitives.asymmetric import ec
        from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
    except ImportError as exc:
        raise AscError("the cryptography package is required to sign App Store Connect JWTs") from exc

    issued_at = int(time.time() if now is None else now)
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    payload = {
        "iss": issuer_id,
        "iat": issued_at,
        "exp": issued_at + lifetime_seconds,
        "aud": JWT_AUDIENCE,
    }
    signing_input = (
        _b64url(json.dumps(header, separators=(",", ":")).encode("utf-8"))
        + "."
        + _b64url(json.dumps(payload, separators=(",", ":")).encode("utf-8"))
    )
    key = serialization.load_pem_private_key(
        normalize_private_key(private_key_pem).encode("utf-8"),
        password=None,
    )
    der = key.sign(signing_input.encode("ascii"), ec.ECDSA(hashes.SHA256()))
    r, s = decode_dss_signature(der)
    signature = r.to_bytes(32, "big") + s.to_bytes(32, "big")
    return signing_input + "." + _b64url(signature)


def decode_jwt_unverified(token: str) -> tuple[dict[str, Any], dict[str, Any], bytes]:
    header_b64, payload_b64, signature_b64 = token.split(".")
    header = json.loads(_b64url_decode(header_b64))
    payload = json.loads(_b64url_decode(payload_b64))
    return header, payload, _b64url_decode(signature_b64)


def verify_asc_jwt(token: str, public_key_pem: str) -> dict[str, Any]:
    """Verify an ES256 JWT and return its payload. Used by unit tests."""
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.asymmetric.utils import encode_dss_signature

    header, payload, raw = decode_jwt_unverified(token)
    if header.get("alg") != "ES256":
        raise AscError("JWT alg is not ES256")
    if payload.get("aud") != JWT_AUDIENCE:
        raise AscError("JWT audience is not appstoreconnect-v1")
    signing_input = ".".join(token.split(".")[:2]).encode("ascii")
    public_key = serialization.load_pem_public_key(public_key_pem.encode("utf-8"))
    der = encode_dss_signature(int.from_bytes(raw[:32], "big"), int.from_bytes(raw[32:], "big"))
    public_key.verify(der, signing_input, ec.ECDSA(hashes.SHA256()))
    return payload


def credentials_from_env(env: Optional[Mapping[str, str]] = None) -> tuple[str, str, str]:
    source = env if env is not None else os.environ
    issuer = source.get("APP_STORE_CONNECT_ISSUER_ID") or source.get("ASC_ISSUER_ID") or ""
    key_id = source.get("APP_STORE_CONNECT_KEY_ID") or source.get("ASC_KEY_ID") or ""
    private_key = source.get("APP_STORE_CONNECT_PRIVATE_KEY") or source.get("ASC_PRIVATE_KEY") or ""
    missing = [
        name
        for name, value in (
            ("APP_STORE_CONNECT_ISSUER_ID", issuer),
            ("APP_STORE_CONNECT_KEY_ID", key_id),
            ("APP_STORE_CONNECT_PRIVATE_KEY", private_key),
        )
        if not value
    ]
    if missing:
        raise AscError("missing App Store Connect credentials: " + ", ".join(missing))
    return issuer, key_id, private_key


def default_http(
    method: str,
    url: str,
    headers: Mapping[str, str],
    body: Optional[bytes],
) -> tuple[int, Any]:
    request = urllib.request.Request(url, data=body, method=method)
    for key, value in headers.items():
        request.add_header(key, value)
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            raw = response.read()
            parsed: Any = json.loads(raw.decode("utf-8")) if raw else {}
            return response.status, parsed
    except urllib.error.HTTPError as err:
        raw = err.read()
        try:
            parsed = json.loads(raw.decode("utf-8")) if raw else {}
        except json.JSONDecodeError:
            parsed = {"errors": [{"detail": raw.decode("utf-8", "replace")}]}
        return err.code, parsed


def _error_detail(body: Any) -> str:
    if not isinstance(body, dict):
        return str(body)
    errors = body.get("errors") or []
    if not errors:
        return json.dumps(body, sort_keys=True)
    parts = []
    for item in errors:
        code = item.get("code") or "unknown"
        detail = item.get("detail") or item.get("title") or ""
        parts.append(f"{code}: {detail}".strip())
    return "; ".join(parts)


def _quote(value: str) -> str:
    return urllib.parse.quote(str(value), safe="")


@dataclass
class BetaGroup:
    id: str
    name: str
    is_internal: bool
    public_link_enabled: bool = False
    public_link_id: str = ""
    public_link: str = ""
    has_access_to_all_builds: bool = False

    @property
    def kind(self) -> str:
        return "internal" if self.is_internal else "external"

    def label(self) -> str:
        extra = ""
        if self.public_link_enabled:
            extra = ", public link"
        return f"{self.name or '<unnamed>'} ({self.id}, {self.kind}{extra})"


@dataclass
class BuildInfo:
    id: str
    version: str
    build_number: str
    processing_state: str
    uploaded_date: str
    audience_type: str = ""
    expired: bool = False
    groups: list[BetaGroup] = field(default_factory=list)
    review_state: str = ""
    review_submitted_date: str = ""
    internal_build_state: str = ""
    external_build_state: str = ""


class AscClient:
    def __init__(
        self,
        issuer_id: str,
        key_id: str,
        private_key_pem: str,
        *,
        http: Optional[HttpFn] = None,
        read_only: bool = False,
        now: Optional[Callable[[], float]] = None,
        sleeper: Optional[Callable[[float], None]] = None,
    ) -> None:
        self.issuer_id = issuer_id
        self.key_id = key_id
        self.private_key_pem = private_key_pem
        self.http = http or default_http
        self.read_only = read_only
        self._now = now or time.time
        self._sleep = sleeper or time.sleep
        self._token = ""
        self._token_expires_at = 0.0

    def token(self) -> str:
        now = self._now()
        if self._token and now < self._token_expires_at - 30:
            return self._token
        self._token = make_asc_jwt(
            self.issuer_id,
            self.key_id,
            self.private_key_pem,
            now=int(now),
        )
        self._token_expires_at = now + JWT_LIFETIME_SECONDS
        return self._token

    def request(self, method: str, path: str, payload: Optional[dict[str, Any]] = None) -> tuple[int, Any]:
        method = method.upper()
        if self.read_only and method != "GET":
            raise AscError(f"read-only client refused {method} {path}")
        url = path if path.startswith("http") else API_BASE + path
        headers = {
            "Authorization": "Bearer " + self.token(),
            "Accept": "application/json",
        }
        body = None
        if payload is not None:
            headers["Content-Type"] = "application/json"
            body = json.dumps(payload).encode("utf-8")
        return self.http(method, url, headers, body)

    def get(self, path: str) -> Any:
        status, body = self.request("GET", path)
        if status != 200:
            raise AscError(f"GET {path} failed HTTP {status}: {_error_detail(body)}")
        return body

    def paged_get(self, path: str) -> list[dict[str, Any]]:
        items: list[dict[str, Any]] = []
        next_path: Optional[str] = path
        pages = 0
        while next_path:
            if pages >= 50:
                raise AscError("too many App Store Connect pages")
            body = self.get(next_path)
            items.extend(body.get("data") or [])
            next_url = (body.get("links") or {}).get("next")
            next_path = _next_page_path(next_url) if next_url else None
            pages += 1
        return items


def _next_page_path(next_url: str) -> str:
    """Return a same-host App Store Connect path, or raise if the URL is off-host."""
    if next_url.startswith("/") and not next_url.startswith("//"):
        return next_url
    parsed = urllib.parse.urlparse(next_url)
    if (
        parsed.scheme == "https"
        and parsed.netloc == "api.appstoreconnect.apple.com"
        and parsed.path.startswith("/")
    ):
        path = parsed.path
        if parsed.query:
            path += "?" + parsed.query
        return path
    raise AscError("unexpected App Store Connect pagination URL")


def _group_from_resource(item: Mapping[str, Any]) -> BetaGroup:
    attrs = item.get("attributes") or {}
    return BetaGroup(
        id=str(item.get("id") or ""),
        name=str(attrs.get("name") or ""),
        is_internal=bool(attrs.get("isInternalGroup")),
        public_link_enabled=bool(attrs.get("publicLinkEnabled")),
        public_link_id=str(attrs.get("publicLinkId") or ""),
        public_link=str(attrs.get("publicLink") or ""),
        has_access_to_all_builds=bool(attrs.get("hasAccessToAllBuilds")),
    )


def list_beta_groups(client: AscClient, app_id: str) -> list[BetaGroup]:
    raw = client.paged_get(
        f"/v1/betaGroups?filter[app]={_quote(app_id)}"
        "&fields[betaGroups]=name,isInternalGroup,hasAccessToAllBuilds,"
        "publicLinkEnabled,publicLinkId,publicLink&limit=200"
    )
    return [_group_from_resource(item) for item in raw]


def list_group_build_ids(client: AscClient, group_id: str) -> set[str]:
    """Return build ids assigned to a beta group.

    App Store Connect does not allow GET_RELATED on a build's betaGroups
    relationship, so membership is read from the group side.
    """
    raw = client.paged_get(
        f"/v1/betaGroups/{_quote(group_id)}/builds?fields[builds]=version&limit=200"
    )
    return {str(item.get("id") or "") for item in raw if item.get("id")}


def beta_group_membership(
    client: AscClient,
    app_id: str,
) -> tuple[list[BetaGroup], dict[str, set[str]]]:
    groups = list_beta_groups(client, app_id)
    membership = {group.id: list_group_build_ids(client, group.id) for group in groups}
    return groups, membership


def groups_for_build(
    groups: Iterable[BetaGroup],
    membership: Mapping[str, set[str]],
    build_id: str,
) -> list[BetaGroup]:
    return [group for group in groups if build_id in membership.get(group.id, set())]


def resolve_external_group(
    groups: Iterable[BetaGroup],
    selector: str = "",
    *,
    public_link_id: str = DEFAULT_PUBLIC_LINK_ID,
) -> BetaGroup:
    groups = list(groups)
    wanted = (selector or "").strip()
    if wanted:
        by_id = [group for group in groups if group.id == wanted]
        by_name = [group for group in groups if group.name == wanted]
        matches = by_id or by_name
        if not matches:
            known = ", ".join(group.label() for group in groups) or "none"
            raise AscError(f"no beta group matched {wanted!r}. Known groups: {known}")
        if len(matches) > 1:
            raise AscError(
                f"multiple beta groups matched {wanted!r}: "
                + ", ".join(group.label() for group in matches)
            )
        group = matches[0]
        if group.is_internal:
            raise AscError(f"beta group {group.label()} is internal; external assignment needs an external group")
        return group

    public_matches = [
        group
        for group in groups
        if (not group.is_internal)
        and (
            group.public_link_id == public_link_id
            or (group.public_link and public_link_id in group.public_link)
        )
    ]
    if len(public_matches) == 1:
        return public_matches[0]
    if len(public_matches) > 1:
        raise AscError(
            "multiple public TestFlight groups matched "
            f"{public_link_id}: " + ", ".join(group.label() for group in public_matches)
        )

    enabled = [group for group in groups if (not group.is_internal) and group.public_link_enabled]
    if len(enabled) == 1:
        return enabled[0]
    if len(enabled) > 1:
        raise AscError(
            "multiple external groups have a public TestFlight link; pass beta_group. Candidates: "
            + ", ".join(group.label() for group in enabled)
        )

    external = [group for group in groups if not group.is_internal]
    known = ", ".join(group.label() for group in groups) or "none"
    if not external:
        raise AscError(f"no external TestFlight group found. Known groups: {known}")
    raise AscError(
        "could not discover the public TestFlight group; pass beta_group with a name or id. "
        f"Known groups: {known}"
    )


def _included_index(body: Mapping[str, Any]) -> dict[tuple[str, str], dict[str, Any]]:
    index: dict[tuple[str, str], dict[str, Any]] = {}
    for item in body.get("included") or []:
        index[(str(item.get("type") or ""), str(item.get("id") or ""))] = item
    return index


def _related_id(resource: Mapping[str, Any], name: str) -> str:
    rel = ((resource.get("relationships") or {}).get(name) or {}).get("data")
    if isinstance(rel, dict):
        return str(rel.get("id") or "")
    return ""


def _related_ids(resource: Mapping[str, Any], name: str) -> list[str]:
    rel = ((resource.get("relationships") or {}).get(name) or {}).get("data")
    if isinstance(rel, list):
        return [str(item.get("id") or "") for item in rel if item.get("id")]
    return []


def _pre_release_version(resource: Mapping[str, Any], included: Mapping[tuple[str, str], dict[str, Any]]) -> str:
    version_id = _related_id(resource, "preReleaseVersion")
    if version_id:
        item = included.get(("preReleaseVersions", version_id))
        if item:
            return str((item.get("attributes") or {}).get("version") or "")
    return ""


def _confirm_marketing_version(
    client: AscClient,
    resource: Mapping[str, Any],
    included: Mapping[tuple[str, str], dict[str, Any]],
) -> str:
    """Return the build's marketing version only when App Store Connect confirms it."""
    marketing = _pre_release_version(resource, included)
    if marketing:
        return marketing
    build_id = str(resource.get("id") or "")
    if not build_id:
        return ""
    status, body = client.request(
        "GET",
        f"/v1/builds/{_quote(build_id)}/preReleaseVersion?fields[preReleaseVersions]=version",
    )
    if status != 200:
        return ""
    data = body.get("data") if isinstance(body, dict) else None
    if not isinstance(data, dict):
        return ""
    return str((data.get("attributes") or {}).get("version") or "")


def _build_info_from_resource(item: Mapping[str, Any], marketing: str) -> BuildInfo:
    attrs = item.get("attributes") or {}
    return BuildInfo(
        id=str(item.get("id") or ""),
        version=marketing,
        build_number=str(attrs.get("version") or ""),
        processing_state=str(attrs.get("processingState") or ""),
        uploaded_date=str(attrs.get("uploadedDate") or ""),
        audience_type=str(attrs.get("buildAudienceType") or ""),
        expired=bool(attrs.get("expired")),
    )


def _matching_builds(
    client: AscClient,
    body: Mapping[str, Any],
    version: str,
    build_number: str,
) -> list[BuildInfo]:
    included = _included_index(body)
    matches: list[BuildInfo] = []
    for item in body.get("data") or []:
        attrs = item.get("attributes") or {}
        if str(attrs.get("version") or "") != str(build_number):
            continue
        marketing = _confirm_marketing_version(client, item, included)
        if marketing != str(version):
            continue
        matches.append(_build_info_from_resource(item, marketing))
    return matches


def find_build(
    client: AscClient,
    app_id: str,
    version: str,
    build_number: str,
) -> Optional[BuildInfo]:
    path = (
        f"/v1/builds?filter[app]={_quote(app_id)}"
        f"&filter[version]={_quote(build_number)}"
        f"&filter[preReleaseVersion.version]={_quote(version)}"
        "&include=preReleaseVersion"
        "&fields[builds]=version,uploadedDate,processingState,expired,buildAudienceType,preReleaseVersion"
        "&fields[preReleaseVersions]=version"
        "&limit=10"
    )
    matches = _matching_builds(client, client.get(path), version, build_number)
    if not matches:
        # The version filter can lag while Apple is still creating the pre-release version.
        fallback = client.get(
            f"/v1/builds?filter[app]={_quote(app_id)}"
            f"&filter[version]={_quote(build_number)}"
            "&include=preReleaseVersion"
            "&fields[builds]=version,uploadedDate,processingState,expired,buildAudienceType,preReleaseVersion"
            "&fields[preReleaseVersions]=version"
            "&limit=10"
        )
        matches = _matching_builds(client, fallback, version, build_number)
    if not matches:
        return None
    if len(matches) > 1:
        raise AscError(
            f"multiple builds matched app {app_id} version {version} ({build_number})"
        )
    return matches[0]


def poll_for_valid_build(
    client: AscClient,
    app_id: str,
    version: str,
    build_number: str,
    *,
    timeout_seconds: float = 50 * 60,
    interval_seconds: float = 30,
    log: Callable[[str], None] = print,
) -> BuildInfo:
    deadline = client._now() + timeout_seconds
    last_state = "not yet visible"
    while True:
        build = find_build(client, app_id, version, build_number)
        if build is not None:
            last_state = build.processing_state or "unknown"
            log(
                f"Found build {version} ({build_number}) id={build.id} "
                f"processingState={last_state}"
            )
            if build.processing_state == "VALID":
                return build
            if build.processing_state in FAILED_PROCESSING_STATES:
                raise AscError(
                    f"build {version} ({build_number}) processingState={build.processing_state}"
                )
        else:
            log(f"Build {version} ({build_number}) is not visible in App Store Connect yet")
        if client._now() >= deadline:
            raise AscError(
                f"timed out waiting for build {version} ({build_number}) to become VALID "
                f"(last state: {last_state})"
            )
        client._sleep(interval_seconds)


def fetch_build_groups(client: AscClient, app_id: str, build_id: str) -> list[BetaGroup]:
    groups, membership = beta_group_membership(client, app_id)
    return groups_for_build(groups, membership, build_id)


def fetch_review_submission(client: AscClient, build_id: str) -> tuple[str, str]:
    status, body = client.request(
        "GET",
        f"/v1/builds/{_quote(build_id)}/betaAppReviewSubmission"
        "?fields[betaAppReviewSubmissions]=betaReviewState,submittedDate",
    )
    if status == 404:
        return "", ""
    if status != 200:
        # Some builds return an empty relationship instead of 404.
        listed = client.get(
            f"/v1/betaAppReviewSubmissions?filter[build]={_quote(build_id)}"
            "&fields[betaAppReviewSubmissions]=betaReviewState,submittedDate&limit=1"
        )
        data = listed.get("data") or []
        if not data:
            return "", ""
        attrs = data[0].get("attributes") or {}
        return str(attrs.get("betaReviewState") or ""), str(attrs.get("submittedDate") or "")
    data = body.get("data")
    if not data:
        return "", ""
    attrs = data.get("attributes") or {}
    return str(attrs.get("betaReviewState") or ""), str(attrs.get("submittedDate") or "")


def fetch_build_beta_detail(client: AscClient, build_id: str) -> tuple[str, str]:
    body = client.get(
        f"/v1/builds/{_quote(build_id)}/buildBetaDetail"
        "?fields[buildBetaDetails]=autoNotifyEnabled,internalBuildState,externalBuildState"
    )
    attrs = (body.get("data") or {}).get("attributes") or {}
    return str(attrs.get("internalBuildState") or ""), str(attrs.get("externalBuildState") or "")


def attach_build_to_group(client: AscClient, group_id: str, build_id: str) -> None:
    existing = client.paged_get(f"/v1/betaGroups/{_quote(group_id)}/relationships/builds?limit=200")
    if any(str(item.get("id") or "") == build_id for item in existing):
        return
    status, body = client.request(
        "POST",
        f"/v1/betaGroups/{_quote(group_id)}/relationships/builds",
        {"data": [{"type": "builds", "id": build_id}]},
    )
    if status in {200, 201, 204}:
        return
    if status == 409:
        # Already attached, or Apple reported a conflict after a concurrent add.
        existing = client.paged_get(f"/v1/betaGroups/{_quote(group_id)}/relationships/builds?limit=200")
        if any(str(item.get("id") or "") == build_id for item in existing):
            return
    raise AscError(f"attaching build {build_id} to group {group_id} failed HTTP {status}: {_error_detail(body)}")


def submit_beta_review_if_required(client: AscClient, build: BuildInfo) -> str:
    review_state, _ = fetch_review_submission(client, build.id)
    if review_state in REVIEW_ALREADY_OPEN:
        return f"beta app review already {review_state}"
    if review_state == "REJECTED":
        raise AscError(f"build {build.version} ({build.build_number}) beta app review was REJECTED")

    _, external_state = fetch_build_beta_detail(client, build.id)
    if external_state in EXTERNAL_STATES_BLOCKING:
        raise AscError(
            f"build {build.version} ({build.build_number}) externalBuildState={external_state}"
        )
    if external_state in EXTERNAL_STATES_ALREADY_SUBMITTED:
        return f"externalBuildState={external_state}; beta app review submission not required"
    if external_state and external_state not in EXTERNAL_STATES_NEEDING_REVIEW | {"PROCESSING", "IN_EXPORT_COMPLIANCE_REVIEW", ""}:
        return f"externalBuildState={external_state}; no beta app review submission created"

    if external_state in {"PROCESSING", "IN_EXPORT_COMPLIANCE_REVIEW"}:
        return f"externalBuildState={external_state}; waiting for Apple before beta app review"

    status, body = client.request(
        "POST",
        "/v1/betaAppReviewSubmissions",
        {
            "data": {
                "type": "betaAppReviewSubmissions",
                "relationships": {"build": {"data": {"type": "builds", "id": build.id}}},
            }
        },
    )
    if status in {200, 201}:
        attrs = ((body.get("data") or {}).get("attributes") or {})
        state = str(attrs.get("betaReviewState") or "WAITING_FOR_REVIEW")
        return f"submitted for beta app review ({state})"
    # If Apple says a submission already exists, treat that as success.
    review_state, _ = fetch_review_submission(client, build.id)
    if review_state in REVIEW_ALREADY_OPEN:
        return f"beta app review already {review_state}"
    raise AscError(
        f"beta app review submission failed HTTP {status}: {_error_detail(body)}"
    )


def assign_external_group(
    client: AscClient,
    *,
    app_id: str,
    version: str,
    build_number: str,
    group_selector: str = "",
    timeout_seconds: float = 50 * 60,
    interval_seconds: float = 30,
    log: Callable[[str], None] = print,
) -> dict[str, Any]:
    groups = list_beta_groups(client, app_id)
    target = resolve_external_group(groups, group_selector)
    log(f"Target external TestFlight group: {target.label()}")
    build = poll_for_valid_build(
        client,
        app_id,
        version,
        build_number,
        timeout_seconds=timeout_seconds,
        interval_seconds=interval_seconds,
        log=log,
    )
    if build.audience_type == "INTERNAL_ONLY":
        raise AscError(
            f"build {version} ({build_number}) is INTERNAL_ONLY and cannot be added to an external group"
        )
    attach_build_to_group(client, target.id, build.id)
    review_note = submit_beta_review_if_required(client, build)
    assigned = fetch_build_groups(client, app_id, build.id)
    review_state, review_date = fetch_review_submission(client, build.id)
    summary = {
        "app_id": app_id,
        "version": version,
        "build_number": str(build_number),
        "build_id": build.id,
        "processing_state": build.processing_state,
        "group": target.label(),
        "assigned_groups": [group.label() for group in assigned],
        "review": review_note,
        "review_state": review_state,
        "review_submitted_date": review_date,
    }
    log("External TestFlight assignment summary:")
    log(f"  app: {app_id}")
    log(f"  build: {version} ({build_number}) id={build.id} processingState={build.processing_state}")
    log(f"  target group: {target.label()}")
    log("  groups now on the build: " + (", ".join(summary["assigned_groups"]) or "none"))
    log(f"  review: {review_note}")
    if review_state:
        log(f"  betaAppReviewSubmission: {review_state}")
    return summary


def verify_internal_groups(
    client: AscClient,
    *,
    app_id: str,
    version: str,
    build_number: str,
    timeout_seconds: float = 50 * 60,
    interval_seconds: float = 30,
    log: Callable[[str], None] = print,
) -> dict[str, Any]:
    build = poll_for_valid_build(
        client,
        app_id,
        version,
        build_number,
        timeout_seconds=timeout_seconds,
        interval_seconds=interval_seconds,
        log=log,
    )
    all_groups, membership = beta_group_membership(client, app_id)
    assigned = groups_for_build(all_groups, membership, build.id)
    internal_assigned = [group for group in assigned if group.is_internal]
    internal_groups = [group for group in all_groups if group.is_internal]
    internal_state, external_state = fetch_build_beta_detail(client, build.id)
    summary = {
        "app_id": app_id,
        "version": version,
        "build_number": str(build_number),
        "build_id": build.id,
        "processing_state": build.processing_state,
        "audience_type": build.audience_type,
        "internal_build_state": internal_state,
        "external_build_state": external_state,
        "internal_groups_on_build": [group.label() for group in internal_assigned],
        "internal_groups_on_app": [group.label() for group in internal_groups],
    }
    log("Internal TestFlight verification summary:")
    log(f"  app: {app_id}")
    log(f"  build: {version} ({build_number}) id={build.id} processingState={build.processing_state}")
    log(f"  audience: {build.audience_type or 'unknown'}")
    log(f"  internalBuildState: {internal_state or 'unknown'}")
    log(f"  externalBuildState: {external_state or 'unknown'}")
    log(
        "  internal groups on this build: "
        + (", ".join(summary["internal_groups_on_build"]) or "none")
    )
    log(
        "  internal groups on this app: "
        + (", ".join(summary["internal_groups_on_app"]) or "none")
    )
    return summary


def latest_builds(client: AscClient, app_id: str, limit: int = 5) -> list[BuildInfo]:
    body = client.get(
        f"/v1/builds?filter[app]={_quote(app_id)}"
        "&sort=-uploadedDate"
        f"&limit={int(limit)}"
        "&include=preReleaseVersion,betaGroups,betaAppReviewSubmission"
        "&fields[builds]=version,uploadedDate,processingState,expired,buildAudienceType,"
        "preReleaseVersion,betaGroups,betaAppReviewSubmission"
        "&fields[preReleaseVersions]=version"
        "&fields[betaGroups]=name,isInternalGroup,publicLinkEnabled,publicLinkId"
        "&fields[betaAppReviewSubmissions]=betaReviewState,submittedDate"
    )
    included = _included_index(body)
    app_groups: Optional[list[BetaGroup]] = None
    membership: dict[str, set[str]] = {}
    builds: list[BuildInfo] = []
    for item in body.get("data") or []:
        attrs = item.get("attributes") or {}
        groups = []
        for group_id in _related_ids(item, "betaGroups"):
            resource = included.get(("betaGroups", group_id))
            if resource:
                groups.append(_group_from_resource(resource))
        if not groups:
            if app_groups is None:
                app_groups, membership = beta_group_membership(client, app_id)
            groups = groups_for_build(app_groups, membership, str(item.get("id") or ""))
        review_state = ""
        review_date = ""
        review_id = _related_id(item, "betaAppReviewSubmission")
        if review_id:
            resource = included.get(("betaAppReviewSubmissions", review_id))
            if resource:
                review_attrs = resource.get("attributes") or {}
                review_state = str(review_attrs.get("betaReviewState") or "")
                review_date = str(review_attrs.get("submittedDate") or "")
        if not review_state:
            review_state, review_date = fetch_review_submission(client, str(item.get("id") or ""))
        builds.append(
            BuildInfo(
                id=str(item.get("id") or ""),
                version=_pre_release_version(item, included) or "?",
                build_number=str(attrs.get("version") or ""),
                processing_state=str(attrs.get("processingState") or ""),
                uploaded_date=str(attrs.get("uploadedDate") or ""),
                audience_type=str(attrs.get("buildAudienceType") or ""),
                expired=bool(attrs.get("expired")),
                groups=groups,
                review_state=review_state,
                review_submitted_date=review_date,
            )
        )
    return builds


def format_status_summary(app_id: str, builds: Iterable[BuildInfo]) -> str:
    builds = list(builds)
    lines = [f"App Store Connect app {app_id}: latest {len(builds)} TestFlight builds"]
    if not builds:
        lines.append("No builds found.")
        return "\n".join(lines)
    for index, build in enumerate(builds, start=1):
        group_text = ", ".join(group.label() for group in build.groups) or "none"
        review = build.review_state or "none"
        if build.review_submitted_date:
            review = f"{review} submitted {build.review_submitted_date}"
        expired = " expired" if build.expired else ""
        lines.append(
            f"{index}. {build.version} ({build.build_number}) "
            f"processingState={build.processing_state or 'unknown'} "
            f"uploadedDate={build.uploaded_date or 'unknown'}{expired}"
        )
        lines.append(f"   groups: {group_text}")
        lines.append(f"   betaAppReviewSubmission: {review}")
    return "\n".join(lines)


def client_from_env(*, read_only: bool = False, env: Optional[Mapping[str, str]] = None) -> AscClient:
    issuer, key_id, private_key = credentials_from_env(env)
    return AscClient(issuer, key_id, private_key, read_only=read_only)


def _add_common_build_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--app-id", default=DEFAULT_APP_ID)
    parser.add_argument("--version", required=True)
    parser.add_argument("--build-number", required=True)
    parser.add_argument("--timeout-seconds", type=float, default=50 * 60)
    parser.add_argument("--interval-seconds", type=float, default=30)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="App Store Connect TestFlight helper")
    sub = parser.add_subparsers(dest="command", required=True)

    guard = sub.add_parser("guardrail", help="Fail if external assignment is requested for an internal build")
    guard.add_argument("--distribution", required=True)
    guard.add_argument("--assign-external-group", required=True)

    assign = sub.add_parser("assign-external", help="Wait for a VALID build and attach it to an external group")
    _add_common_build_args(assign)
    assign.add_argument("--group", default="", help="External beta group name or id; empty discovers the public group")

    verify = sub.add_parser("verify-internal", help="Wait for a VALID build and log internal group membership")
    _add_common_build_args(verify)

    status = sub.add_parser("status", help="Print a read-only summary of the latest builds")
    status.add_argument("--app-id", default=DEFAULT_APP_ID)
    status.add_argument("--limit", type=int, default=5)
    return parser


def main(argv: Optional[list[str]] = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        if args.command == "guardrail":
            check_external_assignment_guardrail(args.distribution, args.assign_external_group)
            print(
                "Guardrail passed: "
                f"distribution={args.distribution} assign_external_group={parse_bool(args.assign_external_group)}"
            )
            return 0
        if args.command == "assign-external":
            client = client_from_env(read_only=False)
            assign_external_group(
                client,
                app_id=args.app_id,
                version=args.version,
                build_number=args.build_number,
                group_selector=args.group,
                timeout_seconds=args.timeout_seconds,
                interval_seconds=args.interval_seconds,
            )
            return 0
        if args.command == "verify-internal":
            client = client_from_env(read_only=True)
            verify_internal_groups(
                client,
                app_id=args.app_id,
                version=args.version,
                build_number=args.build_number,
                timeout_seconds=args.timeout_seconds,
                interval_seconds=args.interval_seconds,
            )
            return 0
        if args.command == "status":
            client = client_from_env(read_only=True)
            builds = latest_builds(client, args.app_id, limit=args.limit)
            print(format_status_summary(args.app_id, builds))
            return 0
        raise AscError(f"unknown command {args.command}")
    except GuardrailError as exc:
        print(f"::error::{exc}", file=sys.stderr)
        return 1
    except (AscError, ValueError) as exc:
        print(f"::error::{exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
