import unittest

from release_version import release_tag


class ReleaseTest(unittest.TestCase):
    def candidate(self, value, ref="refs/heads/main"):
        return release_tag("version: " + value, "version: 0.9.0+11", "v0.9.0", ref)

    def test_numeric_version(self):
        self.assertEqual(self.candidate("0.10.0+12"), "v0.10.0")

    def test_skip_existing_and_older(self):
        for value in ("0.9.0+11", "0.9.0+12", "0.8.0+10"):
            self.assertEqual(self.candidate(value), "")

    def test_reject_non_upgradeable_build(self):
        for value in ("0.10.0+11", "0.10.0+10", "0.10.0-beta+12"):
            with self.assertRaises(ValueError):
                self.candidate(value)

    def test_tag_is_bound_to_version(self):
        self.assertEqual(self.candidate("1.0.0+12", "refs/tags/v1.0.0"), "v1.0.0")
        with self.assertRaises(ValueError):
            self.candidate("1.0.0+12", "refs/tags/v1.0.1")
