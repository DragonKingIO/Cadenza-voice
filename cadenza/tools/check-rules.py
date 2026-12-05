#!/usr/bin/env python3
"""Project rules that a machine can check. Each rule here replaced a sentence somebody had to remember.

    cadenza/tools/check-rules.py                 # every rule
    cadenza/tools/check-rules.py --list          # rule names and what each protects
    cadenza/tools/check-rules.py --root <dir>    # check another copy of the repository (used by the tests)

Exit status 0 means every rule holds. The tests in test_check_rules.py break each rule in a copy and expect it to fail.
"""
import argparse
import glob
import os
import re
import subprocess
import sys

BUNDLE_ID = "local.cadenza.app"
EXECUTABLE = "Cadenza"
INSTALL_PATH = "/Applications/随言.app"
SIGNING_IDENTITY = "0f20bc528fd015ac71e1fea73d8185707ed22c27"

# Files that may still name the product's retired identifiers: the one-time migration, the Keychain label repair and their tests.
RETIRED_NAME_FILES = {
    "cadenza/src/LegacyMigration.swift", "cadenza/src/LegacyMigrationFixtures.swift", "cadenza/src/Capsule.swift",
    "cadenza/src/PrivacyFixtures.swift", "cadenza/src/SelfTest.swift",
}
# Probes and fixtures that switch the unaccepted trigger path on inside their own throwaway configuration.
TRIGGER_ON_FILES = {"cadenza/src/TriggerNetworkProbe.swift", "cadenza/src/TriggerStage2Fixtures.swift"}
# Strings whose value may contain a product name. Everything else takes the name as a %@ argument from Brand.name.
BRANDED_KEYS = {"app.name", "mapping.help", "update.locked", "onboard.updates.detail", "refine.privacy.local", "hardware.group.app"}
# Swift string literals that spell a product name on purpose (technical names, diagnostics, retired Keychain labels).
BRAND_LITERALS = {
    ("AppUpdate.swift", "DragonKingIO/Cadenza-voice"), ("AppUpdate.swift", "Cadenza-update-check"),
    ("Capsule.swift", "Cadenza"), ("Capsule.swift", "随言"), ("Capsule.swift", "随言 ·"), ("Capsule.swift", "Cadenza ·"),
    ("Config.swift", "Cadenza"), ("HardwareRemoteKit.swift", "Cadenza remote power key"),
    ("InsertionDiagnostics.swift", "Cadenza native insertion check"), ("InsertionDiagnostics.swift", "随言 · 受控原生写入诊断"),
    ("ShortcutEventTap.swift", "Cadenza shortcut events"), ("ShortcutInputProbe.swift", "/Applications/随言.app"),
}
# A diagnostic window that is only written in Chinese.
BRAND_LITERAL_FILES = {"WechatDiagnosticWindow.swift"}
MEDIA_EXTENSIONS = (".mp4", ".mov", ".m4v", ".wav", ".m4a", ".mp3", ".caf", ".aiff")
PRIVATE_PATHS = (".local-project-notes/", "cadenza/internal/", ".claude/settings.local.json", "video/")
MAX_DOC_IMAGE_BYTES = 300 * 1024
# Historical records may mention files and flags that no longer exist.
HISTORY_DOCS = {"cadenza/CHANGELOG.md"}
# Flags in the documentation that belong to other programs.
FOREIGN_FLAGS = {"--select", "--package-path", "--signoff"}


class Repo:
    def __init__(self, root):
        self.root = root
        try:
            out = subprocess.run(["git", "-C", root, "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                                 capture_output=True, check=True).stdout.decode("utf-8")
            self.files = sorted(f for f in out.split("\0") if f and os.path.isfile(os.path.join(root, f)))
        except (subprocess.CalledProcessError, FileNotFoundError):
            sys.exit("check-rules: %s is not a git checkout" % root)

    def read(self, path):
        with open(os.path.join(self.root, path), encoding="utf-8", errors="replace") as handle:
            return handle.read()

    def exists(self, path):
        return os.path.exists(os.path.join(self.root, path))

    def matching(self, pattern):
        regex = re.compile(pattern)
        return [f for f in self.files if regex.fullmatch(f)]

    def swift(self, fixtures=True):
        return [f for f in self.matching(r"cadenza/src/[^/]+\.swift") if fixtures or "Fixtures" not in f]


RULES = {}


def rule(name, protects):
    def register(function):
        RULES[name] = (protects, function)
        return function
    return register


def strings_table(text):
    return re.findall(r'^\s*"((?:\\.|[^"\\])*)"\s*=\s*"((?:\\.|[^"\\])*)";', text, re.M)


def swift_literals(text):
    for number, line in enumerate(text.split("\n"), 1):
        if line.lstrip().startswith("//"):
            continue
        for match in re.finditer(r'"((?:\\.|[^"\\])*)"|//.*$', line):
            if match.group(1) is not None:
                yield number, match.group(1)


@rule("trigger-off", "the unaccepted mixed trigger path stays off by default")
def trigger_off(repo):
    config = repo.read("cadenza/src/Config.swift")
    if not re.search(r"\bvar triggerCoordinatorEnabled\s*=\s*false\b", config):
        yield "cadenza/src/Config.swift: triggerCoordinatorEnabled must be declared with default false"
    if not re.search(r"forKey:\s*\.triggerCoordinatorEnabled\)\s*\?\?\s*false", config):
        yield "cadenza/src/Config.swift: a saved configuration without triggerCoordinatorEnabled must decode to false"
    for path in repo.swift():
        # Any write whose whole value is not "false" (or exactly the decoder above), including a toggle or a SwiftUI binding.
        plain = r"\s*false[ \t]*(?:[;}]|//|$)"
        decoder = r"\s*try d\.decodeIfPresent\(Bool\.self, forKey: \.triggerCoordinatorEnabled\) \?\? false[ \t]*$"
        writes = r"triggerCoordinatorEnabled\s*=(?!=)(?!%s)(?!%s)|triggerCoordinatorEnabled\.toggle|\$[A-Za-z_][\w.]*\btriggerCoordinatorEnabled|\\[A-Z]?\w*\.triggerCoordinatorEnabled" % (plain, decoder)
        if path not in TRIGGER_ON_FILES and re.search(writes, repo.read(path), re.M):
            yield "%s: can switch triggerCoordinatorEnabled on" % path


@rule("identity-frozen", "Bundle ID, executable, Keychain service, support folder, install path and signing identity")
def identity_frozen(repo):
    expected = [
        ("cadenza/build.sh", r"<key>CFBundleIdentifier</key><string>%s</string>" % re.escape(BUNDLE_ID), "Bundle ID " + BUNDLE_ID),
        ("cadenza/build.sh", r"<key>CFBundleExecutable</key><string>%s</string>" % EXECUTABLE, "executable " + EXECUTABLE),
        ("cadenza/build.sh", r'INSTALL_APP="%s"' % re.escape(INSTALL_PATH), "install path " + INSTALL_PATH),
        ("cadenza/build.sh", r'SIGN_ID="\$\{CADENZA_SIGN_IDENTITY:-%s\}"' % SIGNING_IDENTITY, "default signing identity"),
        ("cadenza/src/Capsule.swift", r'static let service\s*=\s*"Cadenza"', 'Keychain service "Cadenza"'),
        ("cadenza/src/Config.swift", r'appendingPathComponent\("Cadenza",\s*isDirectory:\s*true\)', 'support folder "Cadenza"'),
    ]
    for path, pattern, what in expected:
        if not re.search(pattern, repo.read(path)):
            yield "%s: the %s changed; installed permissions and saved data are tied to it" % (path, what)
    if not repo.exists("cadenza/src/LegacyMigration.swift"):
        yield "cadenza/src/LegacyMigration.swift: existing installs still need the one-time move"


@rule("retired-names", "the retired product identifier does not come back")
def retired_names(repo):
    for path in repo.matching(r"cadenza/.*\.(swift|sh|plist|h)"):
        if path not in RETIRED_NAME_FILES and re.search(r"yansui", repo.read(path), re.I):
            yield "%s: uses the retired name; only the migration code may" % path


@rule("brand-strings", "product names come from Brand.name, and one interface never shows both")
def brand_strings(repo):
    for path in repo.matching(r"cadenza/resources/[^/]+\.lproj/Localizable\.strings"):
        language = path.split("/")[-2][: -len(".lproj")]
        for key, value in strings_table(repo.read(path)):
            chinese_name = re.search("随言|隨言", value)
            latin_name = re.search(r"\bCadenza\b", value)
            if (chinese_name or latin_name) and key not in BRANDED_KEYS:
                yield "%s: %s spells a product name; pass Brand.name as a %%@ argument" % (path, key)
            if language.startswith("zh") and latin_name and key != "mapping.help":
                yield "%s: %s shows the English name in a Chinese interface" % (path, key)
            if not language.startswith("zh") and chinese_name:
                yield "%s: %s shows the Chinese name in a non-Chinese interface" % (path, key)
        if language == "en" and any(re.search("[\u4e00-\u9fff]", v) for _, v in strings_table(repo.read(path))):
            yield "%s: the English interface contains Chinese" % path


@rule("brand-literals", "Swift code does not hardcode a product name")
def brand_literals(repo):
    for path in repo.swift(fixtures=False):
        name = os.path.basename(path)
        if name in BRAND_LITERAL_FILES or name == "SelfTest.swift":
            continue
        for number, literal in swift_literals(repo.read(path)):
            if re.search(r"随言|隨言|\bCadenza\b", literal) and (name, literal) not in BRAND_LITERALS:
                yield '%s:%d: "%s" hardcodes a product name; use Brand.name' % (path, number, literal[:60])


# One piece of a host name as Swift writes it: a plain character or a \(...) interpolation (one level of nested brackets).
INTERPOLATION = r"\\\((?:[^()\"]|\([^()\"]*\))*\)"
HOST = r"(?:https?|wss?)://((?:%s|[A-Za-z0-9])(?:%s|[A-Za-z0-9.\-])*)" % (INTERPOLATION, INTERPOLATION)


def source_hosts(repo):
    hosts = {}
    for path in repo.swift(fixtures=False):
        if path.endswith("SelfTest.swift"):
            continue
        for host in re.findall(HOST, repo.read(path)):
            # A host that is nothing but interpolations is an address the user typed; there is no name to review.
            if re.search("[A-Za-z0-9]", re.sub(INTERPOLATION, "", host)):
                hosts.setdefault(host.rstrip(".").lower(), path)
    return hosts


@rule("network-hosts", "no new network destination appears without being listed for review")
def network_hosts(repo):
    listing = "cadenza/tools/allowed-hosts.txt"
    allowed = {line.split("#")[0].strip().lower() for line in repo.read(listing).split("\n")} - {""}
    used = source_hosts(repo)
    for host in sorted(set(used) - allowed):
        yield ("%s: new network destination %s. It must be something the user turns on, described in PRIVACY.md; "
               "then list it in %s" % (used[host], host, listing))
    for host in sorted(allowed - set(used)):
        yield "%s: %s is listed but no source file uses it" % (listing, host)


@rule("trigger-core-pure", "the trigger state machine has no dependencies, platform APIs or clock of its own")
def trigger_core_pure(repo):
    base = "cadenza/trigger-state-machine"
    if re.search(r"\.package\s*\(", repo.read(base + "/Package.swift")):
        yield base + "/Package.swift: the package must stay free of dependencies"
    for path in repo.matching(base + r"/Sources/.*\.swift"):
        text = repo.read(path)
        for module in re.findall(r"^\s*(?:@\w+\s+)*import\s+([\w.]+)", text, re.M):
            if module != "Foundation":
                yield "%s: imports %s; only Foundation is allowed" % (path, module)
        for call in re.findall(r"\b(Date\(\)|DispatchTime\.now|CFAbsoluteTimeGetCurrent|systemUptime|ContinuousClock|Timer\.)", text):
            yield "%s: reads time through %s; use the injected TriggerClock" % (path, call)


@rule("version-changelog", "the version being built has a changelog entry")
def version_changelog(repo):
    match = re.search(r"<key>CFBundleShortVersionString</key><string>([^<]+)</string>", repo.read("cadenza/build.sh"))
    if not match:
        yield "cadenza/build.sh: no CFBundleShortVersionString"
        return
    if not re.search(r"^## \[?%s\]?(\s|$)" % re.escape(match.group(1)), repo.read("cadenza/CHANGELOG.md"), re.M):
        yield "cadenza/CHANGELOG.md: no section for version %s from build.sh" % match.group(1)
    if not re.search(r"<key>CFBundleVersion</key><string>\d+</string>", repo.read("cadenza/build.sh")):
        yield "cadenza/build.sh: CFBundleVersion must be a whole number"


@rule("languages-bundled", "every interface language in the source reaches the app")
def languages_bundled(repo):
    build = repo.read("cadenza/build.sh")
    declared = re.search(r"<key>CFBundleLocalizations</key><array>(.*?)</array>", build)
    declared = set(re.findall(r"<string>([^<]+)</string>", declared.group(1))) if declared else set()
    present = {p.split("/")[-2][: -len(".lproj")] for p in repo.matching(r"cadenza/resources/[^/]+\.lproj/Localizable\.strings")}
    for language in sorted(present - declared):
        yield "cadenza/build.sh: %s is missing from CFBundleLocalizations" % language
    for language in sorted(declared - present):
        yield "cadenza/build.sh: CFBundleLocalizations lists %s, which has no resources" % language
    if "resources/*.lproj" not in build:
        for language in sorted(present):
            if "resources/%s.lproj" % language not in build:
                yield "cadenza/build.sh: does not copy resources/%s.lproj into the app" % language
        for language in sorted(present):
            if not repo.exists("cadenza/resources/%s.lproj/InfoPlist.strings" % language):
                yield "cadenza/resources/%s.lproj: InfoPlist.strings is missing" % language


@rule("repository-contents", "no recordings, video, private notes or oversized documentation images are committed")
def repository_contents(repo):
    for path in repo.files:
        if path.lower().endswith(MEDIA_EXTENSIONS):
            yield "%s: audio and video are never committed" % path
        if path.startswith(PRIVATE_PATHS):
            yield "%s: this path is private to one machine" % path
        if re.match(r"(cadenza/)?docs/.*\.(png|jpe?g|gif|webp)$", path):
            size = os.path.getsize(os.path.join(repo.root, path))
            if size > MAX_DOC_IMAGE_BYTES:
                yield "%s: %d KB; keep documentation images under %d KB" % (path, size // 1024, MAX_DOC_IMAGE_BYTES // 1024)


@rule("third-party-versions", "license texts match the library versions that are linked")
def third_party_versions(repo):
    fetch = repo.read("cadenza/tools/fetch-sherpa-onnx.sh")
    for variable, component in (("VERSION", "sherpa-onnx"), ("ORT_VERSION", "onnxruntime")):
        match = re.search(r'^%s="v([^"]+)"' % variable, fetch, re.M)
        if not match:
            yield "cadenza/tools/fetch-sherpa-onnx.sh: %s is not pinned" % variable
            continue
        folder = "cadenza/licenses/%s-%s/" % (component, match.group(1))
        if not any(f.startswith(folder) for f in repo.files):
            yield "%s: the license texts for the linked version are missing" % folder
        if folder.split("/")[2] not in repo.read("cadenza/licenses/README.md"):
            yield "cadenza/licenses/README.md: does not list %s %s" % (component, match.group(1))
        if component == "onnxruntime" and "v" + match.group(1) not in repo.read("cadenza/vendor/onnxruntime-headers/README.md"):
            yield "cadenza/vendor/onnxruntime-headers: headers are not the linked version v%s" % match.group(1)


def markdown_files(repo):
    return [f for f in repo.files if f.endswith(".md") and f not in HISTORY_DOCS and not f.startswith("cadenza/licenses/")]


def heading_anchors(text):
    anchors, fenced = set(), False
    for line in text.split("\n"):
        if line.startswith("```"):
            fenced = not fenced
        match = None if fenced else re.match(r"#{1,6}\s+(.*)", line)
        if match:
            title = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", match.group(1)).strip().lower()
            anchors.add(re.sub(r"[^\w\- ]", "", title).replace(" ", "-"))
    return anchors


@rule("doc-links", "documentation links to files and headings that exist")
def doc_links(repo):
    for path in markdown_files(repo):
        text = re.sub(r"```.*?```", "", repo.read(path), flags=re.S)
        for target in re.findall(r"\]\(([^)\s]+)\)", text):
            if re.match(r"[a-z]+:", target):
                continue
            file_part, _, anchor = target.partition("#")
            resolved = os.path.normpath(os.path.join(os.path.dirname(path), file_part)) if file_part else path
            if not repo.exists(resolved):
                yield "%s: broken link %s" % (path, target)
            elif anchor and resolved.endswith(".md") and anchor.lower() not in heading_anchors(repo.read(resolved)):
                yield "%s: no heading for link %s" % (path, target)


@rule("doc-paths", "documentation names source files and scripts that exist")
def doc_paths(repo):
    for path in markdown_files(repo):
        for span in re.findall(r"`([^`\n]+)`", repo.read(path)):
            for token in re.findall(r"(?<![\w/.~$\"-])((?:\./)?(?:cadenza/)?(?:src|tools|docs|bridge|resources|vocab|licenses|trigger-state-machine)/[\w.*+/\-]+\.(?:swift|sh|py|md|json|h|html))", span):
                token = token[2:] if token.startswith("./") else token
                bases = ["", "cadenza", os.path.dirname(path), os.path.dirname(os.path.dirname(path))]
                if not any(glob.glob(os.path.join(repo.root, base, token)) for base in bases):
                    yield "%s: names %s, which does not exist" % (path, token)


@rule("doc-flags", "documented command-line flags exist")
def doc_flags(repo):
    code = "".join(repo.read(f) for f in repo.matching(r"cadenza/(src/.*\.swift|build\.sh|tools/[^/]+\.(sh|py|swift)|trigger-state-machine/.*\.(sh|py))")
                   if not os.path.basename(f).startswith("test_"))
    for path in markdown_files(repo):
        if not (path.startswith("cadenza/") or path in ("CONTRIBUTING.md", "AGENTS.md", "BRAND.md")):
            continue
        for flag in sorted(set(re.findall(r"(?<![\w-])(--[a-z][a-z0-9-]*[a-z0-9])", repo.read(path)))):
            # Suite and preview flags are often assembled in code from a prefix, so the stem is enough for those.
            if flag in FOREIGN_FLAGS or flag in code or flag.lstrip("-") in code:
                continue
            yield "%s: documents %s, which no source file or script knows" % (path, flag)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--root", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--only", action="append", choices=sorted(RULES))
    options = parser.parse_args()
    if options.list:
        for name, (protects, _) in RULES.items():
            print("%-22s %s" % (name, protects))
        return 0
    repo = Repo(os.path.abspath(options.root))
    failures = 0
    for name, (_, function) in RULES.items():
        if options.only and name not in options.only:
            continue
        try:
            problems = list(function(repo))
        except FileNotFoundError as error:
            problems = ["missing file %s" % os.path.relpath(error.filename, repo.root)]
        for problem in problems:
            print("FAIL %s: %s" % (name, problem))
        failures += len(problems)
    print("check-rules: %d rules, failures=%d" % (len(options.only or RULES), failures))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
