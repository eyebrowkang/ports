"""Offline regression checks for upstream and official version lookups."""
import contextlib
import io
import runpy
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError


scout = runpy.run_path(str(Path(__file__).resolve().parents[1] / "scripts/check-upstream.py"))
repo = scout["PORTS"]["forgejo-runner"][0]


def release(tag, *, draft=False, prerelease=False):
    return dict(tag_name=tag, draft=draft, prerelease=prerelease)


class RunnerReleaseTest(unittest.TestCase):
    def test_highest_stable_release_even_when_published_earlier(self):
        first_page = [release("v12.13.3"), release("v14.0.0", draft=True),
                      release("v15.0.0", prerelease=True), release("v16.0.0-rc1")]
        first_page += [release("v12.13.2")] * (50 - len(first_page))
        def get(url):
            if url.endswith("/latest"):
                return first_page[0]
            if url.endswith("&page=1"):
                return first_page
            self.assertTrue(url.endswith("&page=2"), url)
            return [release("v13.3.0")]

        with patch.dict(scout["upstream_latest"].__globals__, {"get": get}):
            self.assertEqual(scout["upstream_latest"](repo)[0], "13.3.0")

    def test_incomplete_query_does_not_return_older_version(self):
        def get(url):
            if url.endswith("&page=1"):
                return [release("v12.13.3")] * 50
            raise TimeoutError("release page unavailable")

        with patch.dict(scout["upstream_latest"].__globals__, {"get": get}):
            self.assertIsNone(scout["upstream_latest"](repo)[0])

    def test_lower_version_is_unknown_not_an_upgrade(self):
        out = io.StringIO()
        with patch.dict(scout["main"].__globals__, {
            "upstream_latest": lambda _: ("12.13.3", "test"),
            "local_version": lambda _: "13.2.2",
            "official_macports": lambda _: (None, None),
        }), contextlib.redirect_stdout(out):
            self.assertEqual(scout["main"](), 2)
        self.assertIn("UNKNOWN", out.getvalue())
        self.assertNotIn("to update", out.getvalue())


class OfficialLookupTest(unittest.TestCase):
    def check(self, response, latest="1.0.0"):
        def get(url):
            self.assertIn("ports.macports.org/", url)
            if isinstance(response, Exception):
                raise response
            return response

        out = io.StringIO()
        with patch.dict(scout["main"].__globals__, {
            "get": get,
            "upstream_latest": lambda _: (latest, "test"),
            "local_version": lambda _: "1.0.0",
        }), contextlib.redirect_stdout(out):
            status = scout["main"](["docker-buildx-plugin"])
        return status, out.getvalue()

    def test_incomplete_lookup_is_not_success(self):
        for response in (TimeoutError(), {}, {"version": None}):
            with self.subTest(response=response):
                status, output = self.check(response)
                self.assertEqual(status, 2)
                self.assertIn("UNKNOWN", output)
                self.assertNotIn("not in the official tree", output)
                self.assertNotIn("everything checked is up to date", output)

    def test_lookup_failure_preserves_upstream_update(self):
        status, output = self.check(TimeoutError(), "1.1.0")
        self.assertEqual(status, 2)
        self.assertIn("1.0.0 -> 1.1.0", output)

    def test_missing_port_is_a_valid_result(self):
        status, output = self.check(HTTPError("", 404, "Not Found", {}, None))
        self.assertEqual(status, 0)
        self.assertIn("not in the official tree", output)

    def test_two_failures_count_one_port(self):
        status, output = self.check(HTTPError("", 503, "Unavailable", {}, None), None)
        self.assertEqual(status, 2)
        self.assertIn("UNKNOWN (HTTP 503)", output)
        self.assertIn("1 could not be compared: docker-buildx-plugin", output)


if __name__ == "__main__":
    unittest.main()
