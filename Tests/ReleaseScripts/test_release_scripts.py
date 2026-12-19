"""Exercise publishing and installer safeguards without GitHub or disk mounts."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
ASSETS = ["Auvylet.zip", "Auvylet.zip.sha256", "Auvylet.dmg", "Auvylet.dmg.sha256",
          "FluxBar.zip", "FluxBar.zip.sha256", "FluxBar.dmg", "FluxBar.dmg.sha256"]
GH_STUB = r'''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
args = sys.argv[1:]
with open(os.environ["GH_MOCK_LOG"], "a") as log:
    log.write(json.dumps(args) + "\n")
if args[:2] == ["release", "view"]:
    field = args[args.index("--json") + 1]
    if field == "isDraft":
        existing = os.environ.get("GH_MOCK_EXISTING", "new")
        if existing == "new": sys.exit(1)
        print("true" if existing == "draft" else "false")
    elif field == "assets":
        names = ["Auvylet.zip", "Auvylet.zip.sha256", "Auvylet.dmg", "Auvylet.dmg.sha256",
                 "FluxBar.zip", "FluxBar.zip.sha256", "FluxBar.dmg", "FluxBar.dmg.sha256"]
        print("\n".join(name for name in names if name != os.environ.get("GH_MOCK_MISSING")))
elif args[:2] == ["release", "upload"] and os.environ.get("GH_MOCK_UPLOAD_FAIL"):
    sys.exit(1)
'''


class ReleaseScriptsTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="fluxbar-release-test-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        for directory in ["scripts", "Sources/ClipCore", "docs/releases", "dist", "bin"]:
            (self.root / directory).mkdir(parents=True, exist_ok=True)
        for name in ["check-release.sh", "publish-release.sh"]:
            shutil.copy2(ROOT / "scripts" / name, self.root / "scripts" / name)
        for asset in ASSETS:
            (self.root / "dist" / asset).write_text("test fixture")
        gh = self.root / "bin/gh"
        gh.write_text(GH_STUB)
        gh.chmod(0o755)
        self.log = self.root / "gh.jsonl"
        self.environment = dict(os.environ, PATH=str(self.root / "bin") + os.pathsep + os.environ["PATH"], GH_MOCK_LOG=str(self.log))
        self.version = "2.0.0"
        self.set_version(self.version)

    def set_version(self, version):
        self.version = version
        (self.root / "Sources/ClipCore/FluxBarInfo.swift").write_text(f'public static let version = "{version}"\n')
        (self.root / f"docs/releases/v{version}.md").write_text(f"# Auvylet {version}\n\nRelease notes.\n")

    def run_publish(self, tag=None):
        return subprocess.run(["bash", str(self.root / "scripts/publish-release.sh"), tag or "v" + self.version],
                              env=self.environment, text=True, capture_output=True)

    def calls(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []

    def published(self):
        return any(call[:2] == ["release", "edit"] and "--draft=false" in call for call in self.calls())

    def test_new_release_stays_draft_until_all_eight_assets_are_uploaded(self):
        result = self.run_publish()
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        create = next(call for call in calls if call[:2] == ["release", "create"])
        self.assertIn("--draft", create)
        self.assertIn("--verify-tag", create)
        self.assertIn("--notes-file", create)
        self.assertEqual(create[create.index("--title") + 1], "Auvylet 2.0.0")
        upload = next(call for call in calls if call[:2] == ["release", "upload"])
        for name in ASSETS:
            self.assertIn(str(self.root / "dist" / name), upload)
        self.assertEqual({Path(arg).name for arg in upload if arg.startswith(str(self.root / "dist"))}, set(ASSETS))
        asset_listing = next(index for index, call in enumerate(calls) if call[:2] == ["release", "view"] and "assets" in call)
        publish_index = next(index for index, call in enumerate(calls) if "--draft=false" in call)
        self.assertLess(calls.index(upload), asset_listing)
        self.assertLess(asset_listing, publish_index)
        self.assertEqual(calls[-1][:3], ["release", "edit", "v2.0.0"])
        self.assertIn("--draft=false", calls[-1])
        self.assertIn("--latest", calls[-1])

    def test_upload_failure_never_publishes(self):
        self.environment["GH_MOCK_UPLOAD_FAIL"] = "1"
        self.assertNotEqual(self.run_publish().returncode, 0)
        self.assertFalse(self.published())

    def test_missing_any_uploaded_asset_never_publishes(self):
        for asset in ASSETS:
            with self.subTest(asset=asset):
                self.log.unlink(missing_ok=True)
                self.environment["GH_MOCK_MISSING"] = asset
                self.assertNotEqual(self.run_publish().returncode, 0)
                self.assertFalse(self.published())

    def test_missing_local_asset_is_rejected_before_github_calls(self):
        for asset in ASSETS:
            with self.subTest(asset=asset):
                path = self.root / "dist" / asset
                path.unlink()
                self.assertNotEqual(self.run_publish().returncode, 0)
                self.assertEqual(self.calls(), [])
                path.write_text("test fixture")

    def test_legacy_fluxbar_release_notes_remain_accepted(self):
        (self.root / "docs/releases/v2.0.0.md").write_text("# FluxBar 2.0.0\n\nLegacy release notes.\n")
        self.assertEqual(self.run_publish().returncode, 0)
        self.assertTrue(self.published())

    def test_published_release_is_immutable_on_retry(self):
        self.environment["GH_MOCK_EXISTING"] = "published"
        self.assertEqual(self.run_publish().returncode, 0)
        self.assertEqual(len(self.calls()), 1)

    def test_failed_draft_can_be_resumed(self):
        self.environment["GH_MOCK_EXISTING"] = "draft"
        self.assertEqual(self.run_publish().returncode, 0)
        self.assertFalse(any(call[:2] == ["release", "create"] for call in self.calls()))
        self.assertTrue(self.published())

    def test_prerelease_does_not_replace_latest_stable(self):
        self.set_version("2.0.0-beta.1")
        self.assertEqual(self.run_publish().returncode, 0)
        create = next(call for call in self.calls() if call[:2] == ["release", "create"])
        self.assertIn("--prerelease", create)
        self.assertIn("--latest=false", self.calls()[-1])

    def test_wrong_tag_is_rejected_before_github_calls(self):
        self.assertNotEqual(self.run_publish("v9.9.9").returncode, 0)
        self.assertEqual(self.calls(), [])

    def test_missing_notes_are_rejected_before_github_calls(self):
        (self.root / "docs/releases/v2.0.0.md").unlink()
        self.assertNotEqual(self.run_publish().returncode, 0)
        self.assertEqual(self.calls(), [])


class DiskImageVerificationTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="fluxbar-dmg-test-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        for directory in ["scripts", "bin", "image/Auvylet.app/Contents/MacOS"]:
            (self.root / directory).mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / "scripts/verify-dmg.sh", self.root / "scripts/verify-dmg.sh")
        self.log = self.root / "verified-app.txt"
        (self.root / "scripts/verify-app.sh").write_text('printf "%s\\n" "$1" > "$DMG_MOCK_LOG"\n')
        (self.root / "image/Install Auvylet.txt").write_text("Drag Auvylet to Applications.\n")
        (self.root / "image/Applications").symlink_to("/Applications")
        (self.root / "image/Auvylet.app/Contents/MacOS/FluxBar").write_text("current release")
        self.expected = self.root / "Expected App/Auvylet.app"
        shutil.copytree(self.root / "image/Auvylet.app", self.expected)
        stub = '''#!/usr/bin/env python3
import os, shutil, sys
from pathlib import Path
args = sys.argv[1:]
if Path(sys.argv[0]).name == "ditto":
    shutil.copytree(args[0], args[1], symlinks=True, dirs_exist_ok=True)
elif args[0] == "attach":
    mount = args[args.index("-mountpoint") + 1]
    shutil.copytree(os.environ["DMG_MOCK_CONTENTS"], mount, symlinks=True, dirs_exist_ok=True)
'''
        for name in ["hdiutil", "ditto"]:
            tool = self.root / "bin" / name
            tool.write_text(stub)
            tool.chmod(0o755)
        self.environment = dict(os.environ, PATH=str(self.root / "bin") + os.pathsep + os.environ["PATH"],
                                DMG_MOCK_LOG=str(self.log), DMG_MOCK_CONTENTS=str(self.root / "image"))

    def run_verification(self):
        return subprocess.run(["bash", str(self.root / "scripts/verify-dmg.sh"), "test.dmg", str(self.expected)],
                              env=self.environment, text=True, capture_output=True)

    def test_matching_installer_is_copied_to_a_path_with_spaces_and_verified(self):
        result = self.run_verification()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Applications With Spaces/Auvylet.app", self.log.read_text())

    def test_legacy_bundle_root_is_accepted_and_installed_as_auvylet(self):
        (self.root / "image/Auvylet.app").rename(self.root / "image/FluxBar.app")
        result = self.run_verification()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Applications With Spaces/Auvylet.app", self.log.read_text())

    def test_missing_bundle_is_rejected_before_verification(self):
        shutil.rmtree(self.root / "image/Auvylet.app")
        result = self.run_verification()
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.log.exists())

    def test_stale_installer_is_rejected_before_its_app_is_run(self):
        (self.root / "image/Auvylet.app/Contents/MacOS/FluxBar").write_text("previous release")
        result = self.run_verification()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("differ", result.stdout)
        self.assertFalse(self.log.exists())


if __name__ == "__main__":
    unittest.main()
