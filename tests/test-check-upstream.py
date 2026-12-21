"""Offline regression checks for Runner's parallel release branches."""
import contextlib
import io
import runpy
import unittest
from pathlib import Path
from unittest.mock import patch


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
            "official_macports": lambda _: None,
        }), contextlib.redirect_stdout(out):
            self.assertEqual(scout["main"](), 2)
        self.assertIn("UNKNOWN", out.getvalue())
        self.assertNotIn("to update", out.getvalue())


if __name__ == "__main__":
    unittest.main()
