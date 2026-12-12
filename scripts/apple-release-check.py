#!/usr/bin/env python3
"""Pre-release safety checks for PourPaint (runs on ubuntu-latest).

Verifies the release-critical invariants without touching Apple signing:
bundle identity, platform floor, App-Store-review safety (no http:// URLs,
no analytics/tracking SDK imports, no external-open calls), and the
non-exempt-encryption declaration. Fails loudly on any violation.
"""

import argparse
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXPECTED_BUNDLE = "app.pourpaint.game"
EXPECTED_DISPLAY_NAME = "Pour Paint"
MIN_DEPLOYMENT = (17, 0)

# Third-party SDKs that would violate the zero-data-collection promise.
# NOTE: GoogleMobileAds is intentionally NOT banned — it is the app's ad
# network (rewarded + interstitial), added in milestone 2. No other
# analytics/tracking SDKs are allowed.
BANNED_IMPORTS = [
    "Firebase",
    "AppTrackingTransparency",
    "AdSupport",
    "Facebook",
    "Amplitude",
    "Mixpanel",
]

failures = []


def check(condition, message):
    print(("PASS" if condition else "FAIL") + ": " + message)
    if not condition:
        failures.append(message)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--production", action="store_true", help="Reject sample or placeholder advertising IDs")
    args = parser.parse_args()
    info_path = ROOT / "PourPaint" / "Info.plist"
    check(info_path.exists(), "PourPaint/Info.plist exists")
    if info_path.exists():
        with info_path.open("rb") as fh:
            info = plistlib.load(fh)
        check(info.get("CFBundleDisplayName") == EXPECTED_DISPLAY_NAME,
              f"CFBundleDisplayName == {EXPECTED_DISPLAY_NAME}")
        check(info.get("ITSAppUsesNonExemptEncryption") is False,
              "ITSAppUsesNonExemptEncryption is false (no export-compliance prompt)")
        orientations = info.get("UISupportedInterfaceOrientations", [])
        # Landscape-only (Henry decision Dec 9 00:16): both landscape
        # orientations, no portrait.
        check(orientations == ["UIInterfaceOrientationLandscapeLeft",
                               "UIInterfaceOrientationLandscapeRight"],
              "landscape-only orientations declared")
        app_id = info.get("GADApplicationIdentifier", "")
        check(bool(re.fullmatch(r"ca-app-pub-\d{16}~\d{10}", app_id)),
              "GADApplicationIdentifier has valid syntax (not account verification)")
        if args.production:
            check("3940256099942544" not in app_id, "Production AdMob app ID is not Google's sample")

    if args.production:
        ads = (ROOT / "PourPaint/Game/AdsManager.swift").read_text(encoding="utf-8")
        release = ads.split("#else", 1)[1].split("#endif", 1)[0]
        for name in ["rewardedAdUnitID", "interstitialAdUnitID"]:
            match = re.search(rf'{name}\s*=\s*"([^"]+)"', release)
            value = match.group(1) if match else ""
            check(bool(re.fullmatch(r"ca-app-pub-\d{16}/\d{10}", value)) and
                  "3940256099942544" not in value,
                  f"Production {name} is configured and is not a sample")

    pbx = ROOT / "PourPaint.xcodeproj" / "project.pbxproj"
    check(pbx.exists(), "PourPaint.xcodeproj/project.pbxproj exists")
    if pbx.exists():
        text = pbx.read_text()
        check(f"PRODUCT_BUNDLE_IDENTIFIER = {EXPECTED_BUNDLE};" in text,
              f"bundle identifier {EXPECTED_BUNDLE} present in project")
        m = re.search(r"IPHONEOS_DEPLOYMENT_TARGET = ([0-9]+)\.([0-9]+);", text)
        if m:
            ver = (int(m.group(1)), int(m.group(2)))
            check(ver >= MIN_DEPLOYMENT, f"deployment target {ver} >= 17.0")
        else:
            check(False, "IPHONEOS_DEPLOYMENT_TARGET found in project")

    swift_files = sorted((ROOT / "PourPaint").rglob("*.swift"))
    check(len(swift_files) > 0, f"Swift sources present ({len(swift_files)} files)")
    for path in swift_files:
        rel = path.relative_to(ROOT)
        src = path.read_text()
        for banned in BANNED_IMPORTS:
            if re.search(rf"^\s*import\s+{re.escape(banned)}\b", src, re.MULTILINE):
                check(False, f"{rel}: banned import {banned}")
        for match in re.finditer(r"https?://[^\s\"']+", src):
            url = match.group(0)
            if url.startswith("http://"):
                check(False, f"{rel}: non-https URL {url}")
        if "UIApplication.shared.open" in src:
            check(False, f"{rel}: external URL open() call (no web links allowed)")

    workflow = ROOT / ".github" / "workflows" / "apple-release.yml"
    check(workflow.exists(), ".github/workflows/apple-release.yml exists")
    if workflow.exists():
        wf = workflow.read_text()
        check("environment: app-store-release-pourpaint" in wf,
              "workflow uses the dedicated app-store-release-pourpaint environment")
        check("APP_BUNDLE_ID: app.pourpaint.game" in wf,
              "workflow signs bundle app.pourpaint.game")

    if failures:
        print(f"\nPOURPAINT-RELEASE-CHECK: {len(failures)} FAILURE(S)")
        sys.exit(1)
    print("\nPOURPAINT-RELEASE-CHECK: PASS")


if __name__ == "__main__":
    main()
