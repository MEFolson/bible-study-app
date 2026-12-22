#!/usr/bin/env python3
"""Unit tests for tools/asc_testflight.py using mocked App Store Connect responses."""

from __future__ import annotations

import io
import json
import os
import sys
import unittest
from typing import Any, Optional
from unittest import mock
from urllib.parse import parse_qs, urlparse

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import asc_testflight as asc


APP_ID = "6833438092"
VERSION = "1.0.4"
BUILD_NUMBER = "42"
BUILD_ID = "build-42"
PUBLIC_GROUP_ID = "group-public"
INTERNAL_GROUP_ID = "group-internal"


def generate_p8() -> tuple[str, str]:
    key = ec.generate_private_key(ec.SECP256R1())
    private_pem = key.private_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PrivateFormat.PKCS8,
        encryption_algorithm=serialization.NoEncryption(),
    ).decode("ascii")
    public_pem = key.public_key().public_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PublicFormat.SubjectPublicKeyInfo,
    ).decode("ascii")
    return private_pem, public_pem


PRIVATE_KEY, PUBLIC_KEY = generate_p8()


class FakeClock:
    def __init__(self, start: float = 1_700_000_000.0) -> None:
        self.now = start
        self.sleeps: list[float] = []

    def time(self) -> float:
        return self.now

    def sleep(self, seconds: float) -> None:
        self.sleeps.append(seconds)
        self.now += seconds


class FakeAsc:
    """In-memory App Store Connect stand-in keyed by method and path."""

    def __init__(self) -> None:
        self.calls: list[tuple[str, str, Optional[dict[str, Any]]]] = []
        self.processing_states = ["PROCESSING", "VALID"]
        self.build_visible_after = 0
        self.find_attempts = 0
        self.group_builds: dict[str, set[str]] = {PUBLIC_GROUP_ID: set(), INTERNAL_GROUP_ID: set()}
        self.review_state = ""
        self.external_state = "READY_FOR_BETA_SUBMISSION"
        self.internal_state = "READY_FOR_BETA_TESTING"
        self.audience = "APP_STORE_ELIGIBLE"
        self.attach_status = 204
        self.submit_status = 201
        self.builds_for_status = None

    def __call__(
        self,
        method: str,
        url: str,
        headers: dict[str, str],
        body: Optional[bytes],
    ) -> tuple[int, Any]:
        parsed = urlparse(url)
        path = parsed.path
        query = parse_qs(parsed.query)
        payload = json.loads(body.decode("utf-8")) if body else None
        self.calls.append((method, path + (("?" + parsed.query) if parsed.query else ""), payload))
        if "Authorization" not in headers or not headers["Authorization"].startswith("Bearer "):
            return 401, {"errors": [{"code": "NOT_AUTHORIZED", "detail": "missing token"}]}

        if method == "GET" and path == "/v1/builds":
            return 200, self._list_builds(query)
        if method == "GET" and path == "/v1/betaGroups":
            return 200, {"data": self._groups()}
        if method == "GET" and path.startswith("/v1/builds/") and (
            path.endswith("/betaGroups") or path.endswith("/relationships/betaGroups")
        ):
            # Live App Store Connect rejects GET_RELATED on this relationship.
            return 403, {
                "errors": [
                    {
                        "code": "FORBIDDEN_ERROR",
                        "detail": (
                            "The relationship 'betaGroups' does not allow 'GET_RELATED'. "
                            "Allowed operations are: CREATE, DELETE"
                        ),
                    }
                ]
            }
        if (
            method == "GET"
            and path.startswith("/v1/betaGroups/")
            and path.endswith("/builds")
            and "/relationships/" not in path
        ):
            group_id = path.split("/")[3]
            ids = sorted(self.group_builds.get(group_id, set()))
            return 200, {
                "data": [
                    {"type": "builds", "id": build_id, "attributes": {"version": BUILD_NUMBER}}
                    for build_id in ids
                ]
            }
        if method == "GET" and path.startswith("/v1/builds/") and path.endswith("/betaAppReviewSubmission"):
            build_id = path.split("/")[3]
            if build_id != BUILD_ID or not self.review_state:
                return 404, {"errors": [{"code": "NOT_FOUND"}]}
            return 200, {
                "data": {
                    "type": "betaAppReviewSubmissions",
                    "id": "review-1",
                    "attributes": {
                        "betaReviewState": self.review_state,
                        "submittedDate": "2026-12-22T12:00:00Z",
                    },
                }
            }
        if method == "GET" and path == "/v1/betaAppReviewSubmissions":
            build_filter = (query.get("filter[build]") or [BUILD_ID])[0]
            if build_filter != BUILD_ID or not self.review_state:
                return 200, {"data": []}
            return 200, {
                "data": [
                    {
                        "type": "betaAppReviewSubmissions",
                        "id": "review-1",
                        "attributes": {
                            "betaReviewState": self.review_state,
                            "submittedDate": "2026-12-22T12:00:00Z",
                        },
                    }
                ]
            }
        if method == "GET" and path == f"/v1/builds/{BUILD_ID}/buildBetaDetail":
            return 200, {
                "data": {
                    "type": "buildBetaDetails",
                    "id": BUILD_ID,
                    "attributes": {
                        "internalBuildState": self.internal_state,
                        "externalBuildState": self.external_state,
                    },
                }
            }
        if method == "GET" and path.endswith("/relationships/builds"):
            group_id = path.split("/")[3]
            ids = sorted(self.group_builds.get(group_id, set()))
            return 200, {"data": [{"type": "builds", "id": build_id} for build_id in ids]}
        if method == "POST" and path.endswith("/relationships/builds"):
            group_id = path.split("/")[3]
            if self.attach_status not in {200, 201, 204}:
                return self.attach_status, {"errors": [{"code": "CONFLICT", "detail": "attach failed"}]}
            for item in (payload or {}).get("data") or []:
                self.group_builds.setdefault(group_id, set()).add(item["id"])
            return 204, {}
        if method == "POST" and path == "/v1/betaAppReviewSubmissions":
            if self.submit_status not in {200, 201}:
                return self.submit_status, {"errors": [{"code": "ENTITY_ERROR", "detail": "cannot submit"}]}
            self.review_state = "WAITING_FOR_REVIEW"
            self.external_state = "WAITING_FOR_BETA_REVIEW"
            return 201, {
                "data": {
                    "type": "betaAppReviewSubmissions",
                    "id": "review-1",
                    "attributes": {"betaReviewState": "WAITING_FOR_REVIEW"},
                }
            }
        return 500, {"errors": [{"code": "UNEXPECTED", "detail": f"{method} {path}"}]}

    def _groups(self) -> list[dict[str, Any]]:
        return [
            {
                "type": "betaGroups",
                "id": PUBLIC_GROUP_ID,
                "attributes": {
                    "name": "Public Testers",
                    "isInternalGroup": False,
                    "hasAccessToAllBuilds": False,
                    "publicLinkEnabled": True,
                    "publicLinkId": "WHB5rhqx",
                    "publicLink": "https://testflight.apple.com/join/WHB5rhqx",
                },
            },
            {
                "type": "betaGroups",
                "id": INTERNAL_GROUP_ID,
                "attributes": {
                    "name": "App Store Connect Users",
                    "isInternalGroup": True,
                    "hasAccessToAllBuilds": True,
                    "publicLinkEnabled": False,
                    "publicLinkId": "",
                    "publicLink": "",
                },
            },
        ]

    def _list_builds(self, query: dict[str, list[str]]) -> dict[str, Any]:
        if self.builds_for_status is not None and "sort" in query:
            return self.builds_for_status
        if "filter[preReleaseVersion.version]" in query:
            self.find_attempts += 1
        if self.find_attempts <= self.build_visible_after:
            return {"data": [], "included": []}
        state_index = min(self.find_attempts - self.build_visible_after - 1, len(self.processing_states) - 1)
        state = self.processing_states[max(state_index, 0)]
        version_filter = (query.get("filter[preReleaseVersion.version]") or [VERSION])[0]
        build_filter = (query.get("filter[version]") or [BUILD_NUMBER])[0]
        if build_filter != BUILD_NUMBER:
            return {"data": [], "included": []}
        if version_filter != VERSION and "filter[preReleaseVersion.version]" in query:
            return {"data": [], "included": []}
        return {
            "data": [
                {
                    "type": "builds",
                    "id": BUILD_ID,
                    "attributes": {
                        "version": BUILD_NUMBER,
                        "uploadedDate": "2026-12-22T11:00:00Z",
                        "processingState": state,
                        "expired": False,
                        "buildAudienceType": self.audience,
                    },
                    "relationships": {
                        "preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": "prv-1"}}
                    },
                }
            ],
            "included": [
                {
                    "type": "preReleaseVersions",
                    "id": "prv-1",
                    "attributes": {"version": VERSION},
                }
            ],
        }


def make_client(fake: FakeAsc, clock: Optional[FakeClock] = None, read_only: bool = False) -> asc.AscClient:
    clock = clock or FakeClock()
    return asc.AscClient(
        "issuer-id",
        "KEYID123",
        PRIVATE_KEY,
        http=fake,
        read_only=read_only,
        now=clock.time,
        sleeper=clock.sleep,
    )


class JwtTests(unittest.TestCase):
    def test_jwt_header_payload_and_signature(self) -> None:
        token = asc.make_asc_jwt("issuer-id", "KEYID123", PRIVATE_KEY, now=1_700_000_000)
        header, payload, signature = asc.decode_jwt_unverified(token)
        self.assertEqual(header["alg"], "ES256")
        self.assertEqual(header["kid"], "KEYID123")
        self.assertEqual(header["typ"], "JWT")
        self.assertEqual(payload["iss"], "issuer-id")
        self.assertEqual(payload["aud"], "appstoreconnect-v1")
        self.assertEqual(payload["iat"], 1_700_000_000)
        self.assertEqual(payload["exp"], 1_700_000_000 + asc.JWT_LIFETIME_SECONDS)
        self.assertEqual(len(signature), 64)
        verified = asc.verify_asc_jwt(token, PUBLIC_KEY)
        self.assertEqual(verified["iss"], "issuer-id")

    def test_escaped_newlines_in_private_key(self) -> None:
        escaped = PRIVATE_KEY.replace("\n", "\\n")
        token = asc.make_asc_jwt("issuer-id", "KEYID123", escaped, now=1_700_000_000)
        asc.verify_asc_jwt(token, PUBLIC_KEY)

    def test_rejects_lifetime_over_twenty_minutes(self) -> None:
        with self.assertRaises(asc.AscError):
            asc.make_asc_jwt("issuer-id", "KEYID123", PRIVATE_KEY, lifetime_seconds=21 * 60)


class GuardrailTests(unittest.TestCase):
    def test_refuses_external_assignment_for_internal_distribution(self) -> None:
        with self.assertRaises(asc.GuardrailError) as ctx:
            asc.check_external_assignment_guardrail("internal", True)
        self.assertIn("internal", str(ctx.exception))
        self.assertIn("external testers", str(ctx.exception))

    def test_allows_default_internal_run(self) -> None:
        asc.check_external_assignment_guardrail("internal", False)
        asc.check_external_assignment_guardrail("external-eligible", False)
        asc.check_external_assignment_guardrail("external-eligible", True)

    def test_cli_guardrail_fails_fast(self) -> None:
        stderr = io.StringIO()
        with mock.patch("sys.stderr", stderr):
            code = asc.main(
                ["guardrail", "--distribution", "internal", "--assign-external-group", "true"]
            )
        self.assertEqual(code, 1)
        self.assertIn("assign_external_group is true", stderr.getvalue())


class GroupResolutionTests(unittest.TestCase):
    def setUp(self) -> None:
        self.groups = [
            asc.BetaGroup(
                id=PUBLIC_GROUP_ID,
                name="Public Testers",
                is_internal=False,
                public_link_enabled=True,
                public_link_id="WHB5rhqx",
                public_link="https://testflight.apple.com/join/WHB5rhqx",
            ),
            asc.BetaGroup(
                id=INTERNAL_GROUP_ID,
                name="App Store Connect Users",
                is_internal=True,
                has_access_to_all_builds=True,
            ),
        ]

    def test_discovers_public_group(self) -> None:
        group = asc.resolve_external_group(self.groups, "")
        self.assertEqual(group.id, PUBLIC_GROUP_ID)

    def test_selects_group_by_name_or_id(self) -> None:
        self.assertEqual(asc.resolve_external_group(self.groups, "Public Testers").id, PUBLIC_GROUP_ID)
        self.assertEqual(asc.resolve_external_group(self.groups, PUBLIC_GROUP_ID).id, PUBLIC_GROUP_ID)

    def test_refuses_internal_group_for_external_assignment(self) -> None:
        with self.assertRaises(asc.AscError):
            asc.resolve_external_group(self.groups, INTERNAL_GROUP_ID)


class PollAndAssignTests(unittest.TestCase):
    def test_polls_until_valid(self) -> None:
        fake = FakeAsc()
        fake.build_visible_after = 1
        fake.processing_states = ["PROCESSING", "PROCESSING", "VALID"]
        clock = FakeClock()
        client = make_client(fake, clock)
        logs: list[str] = []
        build = asc.poll_for_valid_build(
            client,
            APP_ID,
            VERSION,
            BUILD_NUMBER,
            timeout_seconds=120,
            interval_seconds=10,
            log=logs.append,
        )
        self.assertEqual(build.id, BUILD_ID)
        self.assertEqual(build.processing_state, "VALID")
        self.assertGreaterEqual(len(clock.sleeps), 2)
        self.assertTrue(any("not visible" in line for line in logs))

    def test_failed_processing_stops_polling(self) -> None:
        fake = FakeAsc()
        fake.processing_states = ["FAILED"]
        client = make_client(fake)
        with self.assertRaises(asc.AscError) as ctx:
            asc.poll_for_valid_build(
                client, APP_ID, VERSION, BUILD_NUMBER, timeout_seconds=30, interval_seconds=1, log=lambda _: None
            )
        self.assertIn("FAILED", str(ctx.exception))

    def test_assign_attaches_group_and_submits_review(self) -> None:
        fake = FakeAsc()
        fake.processing_states = ["VALID"]
        client = make_client(fake)
        logs: list[str] = []
        summary = asc.assign_external_group(
            client,
            app_id=APP_ID,
            version=VERSION,
            build_number=BUILD_NUMBER,
            timeout_seconds=30,
            interval_seconds=1,
            log=logs.append,
        )
        self.assertIn(BUILD_ID, fake.group_builds[PUBLIC_GROUP_ID])
        self.assertEqual(fake.review_state, "WAITING_FOR_REVIEW")
        self.assertEqual(summary["build_id"], BUILD_ID)
        self.assertIn("Public Testers", summary["group"])
        self.assertTrue(any("Public Testers" in item for item in summary["assigned_groups"]))
        self.assertTrue(any("External TestFlight assignment summary" in line for line in logs))
        methods = [method for method, _, _ in fake.calls]
        self.assertIn("POST", methods)
        self._assert_no_build_beta_groups_get(fake)
        self.assertTrue(
            any(
                method == "GET" and path.startswith(f"/v1/betaGroups/{PUBLIC_GROUP_ID}/builds")
                for method, path, _ in fake.calls
            )
        )

    def test_assign_skips_review_when_already_ready(self) -> None:
        fake = FakeAsc()
        fake.processing_states = ["VALID"]
        fake.external_state = "READY_FOR_BETA_TESTING"
        fake.review_state = "APPROVED"
        client = make_client(fake)
        summary = asc.assign_external_group(
            client,
            app_id=APP_ID,
            version=VERSION,
            build_number=BUILD_NUMBER,
            group_selector="Public Testers",
            timeout_seconds=30,
            interval_seconds=1,
            log=lambda _: None,
        )
        posts = [path for method, path, _ in fake.calls if method == "POST"]
        self.assertTrue(any(path.endswith("/relationships/builds") for path in posts))
        self.assertFalse(any(path == "/v1/betaAppReviewSubmissions" for path in posts))
        self.assertIn("APPROVED", summary["review"])

    def test_internal_only_build_cannot_be_assigned_externally(self) -> None:
        fake = FakeAsc()
        fake.processing_states = ["VALID"]
        fake.audience = "INTERNAL_ONLY"
        client = make_client(fake)
        with self.assertRaises(asc.AscError) as ctx:
            asc.assign_external_group(
                client,
                app_id=APP_ID,
                version=VERSION,
                build_number=BUILD_NUMBER,
                timeout_seconds=30,
                interval_seconds=1,
                log=lambda _: None,
            )
        self.assertIn("INTERNAL_ONLY", str(ctx.exception))
        self.assertEqual(fake.group_builds[PUBLIC_GROUP_ID], set())

    def test_verify_internal_logs_without_mutating(self) -> None:
        fake = FakeAsc()
        fake.processing_states = ["VALID"]
        fake.audience = "INTERNAL_ONLY"
        fake.group_builds[INTERNAL_GROUP_ID].add(BUILD_ID)
        client = make_client(fake, read_only=True)
        logs: list[str] = []
        summary = asc.verify_internal_groups(
            client,
            app_id=APP_ID,
            version=VERSION,
            build_number=BUILD_NUMBER,
            timeout_seconds=30,
            interval_seconds=1,
            log=logs.append,
        )
        self.assertTrue(any("Internal TestFlight verification summary" in line for line in logs))
        self.assertTrue(any("App Store Connect Users" in item for item in summary["internal_groups_on_build"]))
        self.assertFalse(any(method != "GET" for method, _, _ in fake.calls))
        self._assert_no_build_beta_groups_get(fake)

    def _assert_no_build_beta_groups_get(self, fake: FakeAsc) -> None:
        forbidden = [
            path
            for method, path, _ in fake.calls
            if method == "GET"
            and path.startswith("/v1/builds/")
            and ("/betaGroups" in path)
        ]
        self.assertEqual(forbidden, [])


class StatusTests(unittest.TestCase):
    def test_status_formatting_and_read_only_client(self) -> None:
        fake = FakeAsc()
        fake.group_builds[PUBLIC_GROUP_ID].add(BUILD_ID)
        fake.review_state = "APPROVED"
        fake.builds_for_status = {
            "data": [
                {
                    "type": "builds",
                    "id": BUILD_ID,
                    "attributes": {
                        "version": BUILD_NUMBER,
                        "uploadedDate": "2026-12-22T11:00:00Z",
                        "processingState": "VALID",
                        "expired": False,
                        "buildAudienceType": "APP_STORE_ELIGIBLE",
                    },
                    "relationships": {
                        "preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": "prv-1"}},
                        "betaGroups": {"data": [{"type": "betaGroups", "id": PUBLIC_GROUP_ID}]},
                        "betaAppReviewSubmission": {
                            "data": {"type": "betaAppReviewSubmissions", "id": "review-1"}
                        },
                    },
                },
                {
                    "type": "builds",
                    "id": "build-41",
                    "attributes": {
                        "version": "41",
                        "uploadedDate": "2026-12-21T11:00:00Z",
                        "processingState": "PROCESSING",
                        "expired": False,
                    },
                    "relationships": {
                        "preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": "prv-1"}},
                        "betaGroups": {"data": []},
                    },
                },
            ],
            "included": [
                {"type": "preReleaseVersions", "id": "prv-1", "attributes": {"version": VERSION}},
                {
                    "type": "betaGroups",
                    "id": PUBLIC_GROUP_ID,
                    "attributes": {
                        "name": "Public Testers",
                        "isInternalGroup": False,
                        "publicLinkEnabled": True,
                        "publicLinkId": "WHB5rhqx",
                    },
                },
                {
                    "type": "betaAppReviewSubmissions",
                    "id": "review-1",
                    "attributes": {
                        "betaReviewState": "APPROVED",
                        "submittedDate": "2026-12-22T12:00:00Z",
                    },
                },
            ],
        }
        client = make_client(fake, read_only=True)
        builds = asc.latest_builds(client, APP_ID, limit=5)
        text = asc.format_status_summary(APP_ID, builds)
        self.assertIn("latest 2 TestFlight builds", text)
        self.assertIn("1.0.4 (42) processingState=VALID uploadedDate=2026-12-22T11:00:00Z", text)
        self.assertIn("Public Testers", text)
        self.assertIn("betaAppReviewSubmission: APPROVED submitted 2026-12-22T12:00:00Z", text)
        self.assertIn("1.0.4 (41) processingState=PROCESSING", text)
        self.assertIn("groups: none", text)
        self.assertIn("betaAppReviewSubmission: none", text)
        with self.assertRaises(asc.AscError):
            client.request("POST", "/v1/betaAppReviewSubmissions", {"data": {}})
        self.assertFalse(any(method != "GET" for method, _, _ in fake.calls))
        forbidden = [
            path
            for method, path, _ in fake.calls
            if method == "GET" and path.startswith("/v1/builds/") and "/betaGroups" in path
        ]
        self.assertEqual(forbidden, [])

    def test_status_resolves_groups_from_beta_group_builds(self) -> None:
        fake = FakeAsc()
        fake.group_builds[PUBLIC_GROUP_ID].add(BUILD_ID)
        fake.review_state = "APPROVED"
        fake.builds_for_status = {
            "data": [
                {
                    "type": "builds",
                    "id": BUILD_ID,
                    "attributes": {
                        "version": BUILD_NUMBER,
                        "uploadedDate": "2026-12-22T11:00:00Z",
                        "processingState": "VALID",
                        "expired": False,
                        "buildAudienceType": "APP_STORE_ELIGIBLE",
                    },
                    "relationships": {
                        "preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": "prv-1"}},
                    },
                }
            ],
            "included": [
                {"type": "preReleaseVersions", "id": "prv-1", "attributes": {"version": VERSION}},
            ],
        }
        client = make_client(fake, read_only=True)
        builds = asc.latest_builds(client, APP_ID, limit=5)
        text = asc.format_status_summary(APP_ID, builds)
        self.assertEqual([group.id for group in builds[0].groups], [PUBLIC_GROUP_ID])
        self.assertIn("Public Testers", text)
        self.assertIn("betaAppReviewSubmission: APPROVED submitted 2026-12-22T12:00:00Z", text)
        self.assertTrue(any(path.startswith("/v1/betaGroups?") for method, path, _ in fake.calls if method == "GET"))
        self.assertTrue(
            any(
                method == "GET" and path.startswith(f"/v1/betaGroups/{PUBLIC_GROUP_ID}/builds")
                for method, path, _ in fake.calls
            )
        )
        forbidden = [
            path
            for method, path, _ in fake.calls
            if method == "GET" and path.startswith("/v1/builds/") and "/betaGroups" in path
        ]
        self.assertEqual(forbidden, [])

    def test_mock_rejects_get_related_build_beta_groups(self) -> None:
        fake = FakeAsc()
        client = make_client(fake, read_only=True)
        with self.assertRaises(asc.AscError) as ctx:
            client.get(f"/v1/builds/{BUILD_ID}/betaGroups?limit=200")
        self.assertIn("HTTP 403", str(ctx.exception))
        self.assertIn("GET_RELATED", str(ctx.exception))
        self.assertIn("CREATE, DELETE", str(ctx.exception))

    def test_missing_beta_app_review_submission_is_empty(self) -> None:
        fake = FakeAsc()
        fake.review_state = ""
        client = make_client(fake, read_only=True)
        state, submitted = asc.fetch_review_submission(client, BUILD_ID)
        self.assertEqual(state, "")
        self.assertEqual(submitted, "")

    def test_status_cli_uses_env_credentials(self) -> None:
        fake = FakeAsc()
        fake.builds_for_status = {"data": [], "included": []}
        env = {
            "APP_STORE_CONNECT_ISSUER_ID": "issuer-id",
            "APP_STORE_CONNECT_KEY_ID": "KEYID123",
            "APP_STORE_CONNECT_PRIVATE_KEY": PRIVATE_KEY,
        }
        stdout = io.StringIO()
        with mock.patch.dict(os.environ, env, clear=False), mock.patch.object(
            asc, "default_http", fake
        ), mock.patch("sys.stdout", stdout):
            code = asc.main(["status", "--app-id", APP_ID, "--limit", "5"])
        self.assertEqual(code, 0)
        self.assertIn("No builds found.", stdout.getvalue())


class FindBuildVersionTests(unittest.TestCase):
    def test_skips_same_build_number_when_marketing_version_cannot_be_confirmed(self) -> None:
        calls: list[str] = []

        def http(method: str, url: str, headers: dict[str, str], body: Optional[bytes]) -> tuple[int, Any]:
            parsed = urlparse(url)
            calls.append(parsed.path)
            if parsed.path == "/v1/builds":
                return 200, {
                    "data": [
                        {
                            "type": "builds",
                            "id": "old-build-42",
                            "attributes": {
                                "version": BUILD_NUMBER,
                                "uploadedDate": "2026-11-01T11:00:00Z",
                                "processingState": "VALID",
                                "expired": False,
                                "buildAudienceType": "APP_STORE_ELIGIBLE",
                            },
                            "relationships": {
                                "preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": "prv-old"}}
                            },
                        }
                    ],
                    "included": [],
                }
            if parsed.path == "/v1/builds/old-build-42/preReleaseVersion":
                return 404, {"errors": [{"code": "NOT_FOUND"}]}
            return 500, {"errors": [{"code": "UNEXPECTED", "detail": parsed.path}]}

        client = asc.AscClient("issuer-id", "KEYID123", PRIVATE_KEY, http=http)
        found = asc.find_build(client, APP_ID, VERSION, BUILD_NUMBER)
        self.assertIsNone(found)
        self.assertIn("/v1/builds/old-build-42/preReleaseVersion", calls)

    def test_poll_keeps_waiting_until_confirmed_matching_version_appears(self) -> None:
        state = {"ready": False}

        def http(method: str, url: str, headers: dict[str, str], body: Optional[bytes]) -> tuple[int, Any]:
            parsed = urlparse(url)
            if parsed.path == "/v1/builds" and not state["ready"]:
                return 200, {
                    "data": [
                        {
                            "type": "builds",
                            "id": "old-build-42",
                            "attributes": {
                                "version": BUILD_NUMBER,
                                "processingState": "VALID",
                                "uploadedDate": "2026-11-01T11:00:00Z",
                            },
                        }
                    ],
                    "included": [],
                }
            if parsed.path == "/v1/builds/old-build-42/preReleaseVersion":
                return 200, {"data": {"type": "preReleaseVersions", "id": "prv-old", "attributes": {"version": "1.0.3"}}}
            if parsed.path == "/v1/builds":
                return 200, {
                    "data": [
                        {
                            "type": "builds",
                            "id": BUILD_ID,
                            "attributes": {
                                "version": BUILD_NUMBER,
                                "processingState": "VALID",
                                "uploadedDate": "2026-12-22T11:00:00Z",
                                "buildAudienceType": "APP_STORE_ELIGIBLE",
                            },
                            "relationships": {
                                "preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": "prv-1"}}
                            },
                        }
                    ],
                    "included": [
                        {"type": "preReleaseVersions", "id": "prv-1", "attributes": {"version": VERSION}}
                    ],
                }
            return 500, {"errors": [{"code": "UNEXPECTED", "detail": parsed.path}]}

        clock = FakeClock()

        def sleeper(seconds: float) -> None:
            clock.sleep(seconds)
            state["ready"] = True

        client = asc.AscClient(
            "issuer-id",
            "KEYID123",
            PRIVATE_KEY,
            http=http,
            now=clock.time,
            sleeper=sleeper,
        )
        logs: list[str] = []
        build = asc.poll_for_valid_build(
            client,
            APP_ID,
            VERSION,
            BUILD_NUMBER,
            timeout_seconds=30,
            interval_seconds=5,
            log=logs.append,
        )
        self.assertEqual(build.id, BUILD_ID)
        self.assertEqual(build.version, VERSION)
        self.assertTrue(any("not visible" in line for line in logs))

    def test_confirms_version_via_pre_release_version_endpoint(self) -> None:
        def http(method: str, url: str, headers: dict[str, str], body: Optional[bytes]) -> tuple[int, Any]:
            parsed = urlparse(url)
            if parsed.path == "/v1/builds":
                return 200, {
                    "data": [
                        {
                            "type": "builds",
                            "id": BUILD_ID,
                            "attributes": {
                                "version": BUILD_NUMBER,
                                "processingState": "VALID",
                                "uploadedDate": "2026-12-22T11:00:00Z",
                            },
                        }
                    ],
                    "included": [],
                }
            if parsed.path == f"/v1/builds/{BUILD_ID}/preReleaseVersion":
                return 200, {
                    "data": {
                        "type": "preReleaseVersions",
                        "id": "prv-1",
                        "attributes": {"version": VERSION},
                    }
                }
            return 500, {"errors": [{"code": "UNEXPECTED", "detail": parsed.path}]}

        client = asc.AscClient("issuer-id", "KEYID123", PRIVATE_KEY, http=http)
        found = asc.find_build(client, APP_ID, VERSION, BUILD_NUMBER)
        self.assertIsNotNone(found)
        self.assertEqual(found.id, BUILD_ID)
        self.assertEqual(found.version, VERSION)


class PaginationSafetyTests(unittest.TestCase):
    def test_rejects_spoofed_next_page_host(self) -> None:
        requested: list[str] = []

        def http(method: str, url: str, headers: dict[str, str], body: Optional[bytes]) -> tuple[int, Any]:
            requested.append(url)
            return 200, {
                "data": [{"type": "builds", "id": "build-1"}],
                "links": {"next": "https://api.appstoreconnect.apple.com.evil.example/v1/builds"},
            }

        client = asc.AscClient("issuer-id", "KEYID123", PRIVATE_KEY, http=http)
        with self.assertRaises(asc.AscError) as ctx:
            client.paged_get("/v1/builds")
        self.assertIn("pagination URL", str(ctx.exception))
        self.assertEqual(requested, ["https://api.appstoreconnect.apple.com/v1/builds"])
        self.assertFalse(any("evil.example" in url for url in requested))

    def test_follows_legitimate_app_store_connect_next_page(self) -> None:
        requested: list[str] = []

        def http(method: str, url: str, headers: dict[str, str], body: Optional[bytes]) -> tuple[int, Any]:
            requested.append(url)
            if "cursor=page2" in url:
                return 200, {"data": [{"type": "builds", "id": "build-2"}]}
            return 200, {
                "data": [{"type": "builds", "id": "build-1"}],
                "links": {"next": "https://api.appstoreconnect.apple.com/v1/builds?cursor=page2"},
            }

        client = asc.AscClient("issuer-id", "KEYID123", PRIVATE_KEY, http=http)
        items = client.paged_get("/v1/builds")
        self.assertEqual([item["id"] for item in items], ["build-1", "build-2"])
        self.assertEqual(
            requested,
            [
                "https://api.appstoreconnect.apple.com/v1/builds",
                "https://api.appstoreconnect.apple.com/v1/builds?cursor=page2",
            ],
        )


if __name__ == "__main__":
    unittest.main()
