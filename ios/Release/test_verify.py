import datetime
import unittest
from verify import validate


class ReleaseChecks(unittest.TestCase):
    def setUp(self):
        self.now = datetime.datetime(2026, 12, 13)
        self.bundle = "org.sample.deep"
        self.group = "group.org.sample.deep"
        self.info = {"CFBundleIdentifier": self.bundle, "CFBundleSupportedPlatforms": ["iPhoneOS"],
                     "DeepAppGroup": self.group}
        self.signed = {"application-identifier": "PREFIX." + self.bundle,
                       "com.apple.developer.team-identifier": "TEAM",
                       "com.apple.security.application-groups": [self.group],
                       "com.apple.developer.family-controls": True}
        self.profile = {"ExpirationDate": self.now + datetime.timedelta(days=1), "TeamIdentifier": ["TEAM"],
                        "ApplicationIdentifierPrefix": ["PREFIX"], "Entitlements": self.signed.copy()}
        self.privacy = {"NSPrivacyTracking": False, "NSPrivacyCollectedDataTypes": []}

    def check(self, monitor=True):
        validate(self.info, self.signed, self.profile, self.privacy, self.bundle, "TEAM", self.group, monitor, self.now)

    def test_distribution(self):
        self.check()
        del self.signed["com.apple.developer.family-controls"]
        self.check(monitor=False)
        with self.assertRaises(ValueError):
            self.check()

    def test_rejections(self):
        for mapping, key, value in [
            (self.signed, "get-task-allow", True),
            (self.profile, "ProvisionedDevices", ["phone"]),
            (self.profile, "ExpirationDate", self.now),
            (self.info, "CFBundleSupportedPlatforms", ["iPhoneSimulator"]),
            (self.privacy, "NSPrivacyTracking", True),
            (self.profile["Entitlements"], "com.apple.developer.family-controls", False),
            (self.signed, "com.apple.security.application-groups", []),
            (self.profile, "TeamIdentifier", ["OTHER"]),
        ]:
            with self.subTest(key=key):
                original = mapping.copy()
                mapping[key] = value
                with self.assertRaises(ValueError):
                    self.check()
                mapping.clear()
                mapping.update(original)
        self.bundle = "com.example.DeepFocus"
        with self.assertRaisesRegex(ValueError, "example"):
            self.check()
