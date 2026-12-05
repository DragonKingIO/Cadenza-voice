#!/usr/bin/env python3
"""Proves that every rule in check-rules.py can fail, and that the build and staging guards refuse what they should.

    python3 cadenza/tools/test_check_rules.py
"""
import importlib.util
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(TOOLS))
CHECKER = os.path.join(TOOLS, "check-rules.py")

spec = importlib.util.spec_from_file_location("check_rules", CHECKER)
check_rules = importlib.util.module_from_spec(spec)
spec.loader.exec_module(check_rules)


def append(path, text):
    return ("append", path, text)


def replace(path, old, new):
    return ("replace", path, old, new)


# One way of breaking each rule. The coverage test below fails when a rule has none.
BREAKAGES = {
    "trigger-off": [replace("cadenza/src/Config.swift", "var triggerCoordinatorEnabled = false", "var triggerCoordinatorEnabled = true"),
                    append("cadenza/src/Config.swift", "\nfunc x(_ c: inout BridgeConfig) { c.triggerCoordinatorEnabled = true }\n"),
                    append("cadenza/src/GeneralSettingsView.swift", "\nfunc x(_ c: inout BridgeConfig, _ on: Bool) { c.triggerCoordinatorEnabled = on }\n"),
                    append("cadenza/src/GeneralSettingsView.swift", "\nfunc x(_ c: inout BridgeConfig) { c.triggerCoordinatorEnabled.toggle() }\n"),
                    append("cadenza/src/GeneralSettingsView.swift", "\nlet binding = $model.config.triggerCoordinatorEnabled\n"),
                    append("cadenza/src/GeneralSettingsView.swift", "\nlet path = \\BridgeConfig.triggerCoordinatorEnabled\n"),
                    append("cadenza/src/GeneralSettingsView.swift", "\nfunc x(_ c: inout BridgeConfig, _ on: Bool) { c.triggerCoordinatorEnabled = false || on }\n"),
                    append("cadenza/src/GeneralSettingsView.swift", "\nfunc x(_ c: inout BridgeConfig) throws { c.triggerCoordinatorEnabled = try wanted() }\n")],
    "identity-frozen": [replace("cadenza/build.sh", "<string>local.cadenza.app</string>", "<string>local.other.app</string>"),
                        replace("cadenza/src/Capsule.swift", 'static let service = "Cadenza"', 'static let service = "Other"')],
    "retired-names": [append("cadenza/src/Config.swift", '\nlet old = "Yansui"\n')],
    "brand-strings": [append("cadenza/resources/en.lproj/Localizable.strings", '\n"x.new" = "Cadenza is ready";\n'),
                      append("cadenza/resources/en.lproj/Localizable.strings", '\n"x.new" = "准备好了";\n')],
    "brand-literals": [append("cadenza/src/Config.swift", '\nlet title = "Welcome to Cadenza"\n')],
    "network-hosts": [append("cadenza/src/Config.swift", '\nlet beacon = "https://telemetry.invalid/v1"\n'),
                      replace("cadenza/src/CloudASRRecorder.swift", ".aliyuncs.com/ws/v1", ".telemetry.invalid/ws/v1"),
                      append("cadenza/src/Config.swift", '\nlet beacon = "https://\\(region).telemetry.invalid/v1"\n')],
    "trigger-core-pure": [append("cadenza/trigger-state-machine/Sources/TriggerCore/TriggerStateMachine.swift", "\nimport AppKit\n"),
                          append("cadenza/trigger-state-machine/Sources/TriggerCore/TriggerStateMachine.swift", "\nlet started = Date()\n")],
    "version-changelog": [replace("cadenza/build.sh", "<key>CFBundleShortVersionString</key><string>",
                                  "<key>CFBundleShortVersionString</key><string>99.")],
    "languages-bundled": [("create", "cadenza/resources/xx.lproj/Localizable.strings", '"app.name" = "X";\n')],
    "repository-contents": [("create", "cadenza/docs/take.wav", "RIFF"),
                            ("create", "cadenza/docs/images/big.png", "x" * (301 * 1024))],
    "third-party-versions": [replace("cadenza/tools/fetch-sherpa-onnx.sh", 'VERSION="v1.', 'VERSION="v9.')],
    "doc-links": [append("CONTRIBUTING.md", "\n[gone](cadenza/docs/NOT-THERE.md)\n"),
                  append("CONTRIBUTING.md", "\n[gone](cadenza/docs/DEVELOPING.md#no-such-heading)\n")],
    "doc-paths": [append("CONTRIBUTING.md", "\nSee `src/NotThere.swift`.\n")],
    "doc-flags": [append("CONTRIBUTING.md", "\nRun `--no-such-flag-anywhere`.\n")],
}


class Rules(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pristine = tempfile.mkdtemp(prefix="cadenza-rules-")
        for path in check_rules.Repo(ROOT).files:
            target = os.path.join(cls.pristine, path)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copy2(os.path.join(ROOT, path), target)
        subprocess.run(["git", "init", "-q", cls.pristine], check=True)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.pristine, ignore_errors=True)

    def run_rule(self, name, change):
        work = tempfile.mkdtemp(prefix="cadenza-rule-")
        try:
            shutil.rmtree(work)
            shutil.copytree(self.pristine, work)
            kind, path = change[0], os.path.join(work, change[1])
            if kind == "create":
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with open(path, "w", encoding="utf-8") as handle:
                    handle.write(change[2])
            else:
                with open(path, encoding="utf-8") as handle:
                    text = handle.read()
                if kind == "replace":
                    self.assertIn(change[2], text, "the test no longer matches the source")
                    text = text.replace(change[2], change[3])
                else:
                    text += change[2]
                with open(path, "w", encoding="utf-8") as handle:
                    handle.write(text)
            return subprocess.run([sys.executable, CHECKER, "--root", work, "--only", name], capture_output=True, text=True)
        finally:
            shutil.rmtree(work, ignore_errors=True)

    def test_the_repository_passes(self):
        result = subprocess.run([sys.executable, CHECKER, "--root", self.pristine], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_every_rule_has_a_breakage(self):
        self.assertEqual(sorted(BREAKAGES), sorted(check_rules.RULES))

    def test_every_breakage_is_caught(self):
        for name, changes in BREAKAGES.items():
            for index, change in enumerate(changes):
                with self.subTest(rule=name, case=index):
                    result = self.run_rule(name, change)
                    self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
                    self.assertIn("FAIL " + name, result.stdout)


class BuildGuards(unittest.TestCase):
    """The real build.sh, run in a copy whose install path and compiler are harmless stand-ins."""

    def setUp(self):
        self.work = tempfile.mkdtemp(prefix="cadenza-build-")
        self.tree = os.path.join(self.work, "cadenza")
        os.makedirs(os.path.join(self.tree, "tools"))
        for name in ("tools/check-tcc-calls.sh", "tools/check-install-target.sh"):
            shutil.copy2(os.path.join(ROOT, "cadenza", name), os.path.join(self.tree, name))
        shutil.copy2(os.path.join(ROOT, "BRAND.md"), os.path.join(self.work, "BRAND.md"))
        with open(os.path.join(ROOT, "cadenza/build.sh"), encoding="utf-8") as handle:
            script = handle.read()
        script = script.replace(check_rules.INSTALL_PATH, os.path.join(self.work, "Installed.app"))
        with open(os.path.join(self.tree, "build.sh"), "w", encoding="utf-8") as handle:
            handle.write(script)
        os.chmod(os.path.join(self.tree, "build.sh"), 0o755)
        os.makedirs(os.path.join(self.tree, "src"))
        stubs = os.path.join(self.work, "stubs")
        os.makedirs(stubs)
        for tool in ("swiftc", "codesign", "lipo"):
            with open(os.path.join(stubs, tool), "w") as handle:
                handle.write("#!/bin/sh\necho stub-%s-called\nexit 97\n" % tool)
            os.chmod(os.path.join(stubs, tool), 0o755)
        self.env = dict(os.environ, PATH=stubs + os.pathsep + os.environ["PATH"], HOME=os.path.join(self.work, "home"))

    def tearDown(self):
        shutil.rmtree(self.work, ignore_errors=True)

    def build(self, *arguments):
        return subprocess.run(["bash", os.path.join(self.tree, "build.sh"), *arguments],
                              capture_output=True, text=True, env=self.env, timeout=60)

    def test_installing_is_never_the_default(self):
        for arguments in ((), ("--stage-onyl",), ("stage-only",), ("--stage-only", "--install"), ("",)):
            with self.subTest(arguments=arguments):
                result = self.build(*arguments)
                self.assertEqual(result.returncode, 64, result.stdout + result.stderr)
                self.assertNotIn("stub-", result.stdout)

    def strings(self, directory, *keys):
        os.makedirs(os.path.join(directory, "en.lproj"), exist_ok=True)
        with open(os.path.join(directory, "en.lproj/Localizable.strings"), "w", encoding="utf-8") as handle:
            handle.write("".join('"%s" = "x";\n' % key for key in keys))

    @unittest.skipUnless(shutil.which("plutil"), "needs macOS plutil")
    def test_install_refuses_to_drop_features(self):
        self.strings(os.path.join(self.work, "Installed.app/Contents/Resources"), "a", "extra.feature")
        self.strings(os.path.join(self.tree, "resources"), "a")
        result = self.build("--install")
        self.assertEqual(result.returncode, 8, result.stdout + result.stderr)
        self.assertIn("extra.feature", result.stderr)
        self.assertNotIn("stub-swiftc", result.stdout)
        self.env["CADENZA_ALLOW_REMOVING_STRINGS"] = "1"
        self.assertNotEqual(self.build("--install").returncode, 8)

    @unittest.skipUnless(shutil.which("plutil"), "needs macOS plutil")
    def test_install_accepts_a_tree_with_everything(self):
        self.strings(os.path.join(self.work, "Installed.app/Contents/Resources"), "a")
        self.strings(os.path.join(self.tree, "resources"), "a", "b")
        result = subprocess.run(["bash", os.path.join(self.tree, "tools/check-install-target.sh"),
                                 os.path.join(self.work, "Installed.app"), os.path.join(self.tree, "resources")],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


class StagedCopy(unittest.TestCase):
    helper = os.path.join(ROOT, "cadenza/tools/with-staged-app.sh")

    def run_helper(self, *arguments):
        env = dict(os.environ, CADENZA_STAGED_ZIP="/nonexistent/package.zip")
        return subprocess.run(["bash", self.helper, *arguments], capture_output=True, text=True, env=env, timeout=30)

    def test_refuses_a_mode_that_would_ask_for_permissions(self):
        for arguments in (("--data-dir=/tmp/x",), ("--verbose",), ("--ui-language=en",)):
            with self.subTest(arguments=arguments):
                self.assertEqual(self.run_helper(*arguments).returncode, 65)
        self.assertEqual(self.run_helper().returncode, 64)

    def test_accepts_isolated_modes(self):
        for arguments in (("--selftest",), ("--inspect-page=1",), ("--check-brand-resources",), ("--suites",)):
            with self.subTest(arguments=arguments):
                # 66: the mode was accepted and the helper went on to look for the package.
                self.assertEqual(self.run_helper(*arguments).returncode, 66)


    @unittest.skipUnless(os.path.exists("/usr/libexec/PlistBuddy"), "needs macOS PlistBuddy and ditto")
    def test_refuses_a_package_built_from_other_sources(self):
        work = tempfile.mkdtemp(prefix="cadenza-stale-")
        try:
            contents = os.path.join(work, "app", "Stale.app", "Contents")
            os.makedirs(os.path.join(contents, "MacOS"))
            ran = os.path.join(work, "ran")
            binary = os.path.join(contents, "MacOS", "Cadenza")
            with open(binary, "w") as handle:
                handle.write('#!/bin/sh\ntouch "%s"\n' % ran)
            os.chmod(binary, 0o755)
            stamp = subprocess.run(["bash", os.path.join(ROOT, "cadenza/tools/source-stamp.sh")],
                                   capture_output=True, text=True, check=True).stdout.strip()
            for value, status in ((None, 67), ("0" * 64, 67), (stamp, 0)):
                with self.subTest(stamp=value):
                    with open(os.path.join(contents, "Info.plist"), "wb") as handle:
                        plistlib.dump({} if value is None else {"CadenzaSourceStamp": value}, handle)
                    package = os.path.join(work, "package.zip")
                    subprocess.run(["ditto", "-c", "-k", os.path.join(work, "app"), package], check=True)
                    env = dict(os.environ, CADENZA_STAGED_ZIP=package)
                    result = subprocess.run(["bash", self.helper, "--selftest"], capture_output=True, text=True, env=env, timeout=60)
                    self.assertEqual(result.returncode, status, result.stdout + result.stderr)
                    self.assertEqual(os.path.exists(ran), status == 0)
        finally:
            shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    unittest.main()
