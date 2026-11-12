"""companion/project.yml keeps the Eden names the owner sees on the iPhone and Watch.

XcodeGen writes every target's Info.plist from the `info: properties:` in project.yml, so a
name fixed only in a plist comes back as "J.A.R.V.I.S." the next time someone runs
`xcodegen generate`. That happened after the J.A.R.V.I.S. -> Eden rename (2026-10-09, Eden
Secretary 2026-10-12): the plists said Eden, project.yml still said Jarvis.

Two checks:
- no user-visible value in project.yml (display names, Siri's alternative names, every
  permission prompt) says J.A.R.V.I.S. / JARVIS / Jarvis. Internal identifiers (bundle ids,
  app groups, the _jarvis._tcp Bonjour type, URL schemes, target names) keep "jarvis" on
  purpose and are not looked at.
- every committed Info.plist already holds what project.yml would write, so regenerating the
  project changes nothing the owner would see.

Cost policy: no model calls; reads two kinds of local files.
"""

import plistlib
import re
from pathlib import Path

import pytest
import yaml

COMPANION = Path(__file__).resolve().parent.parent / "companion"
OLD_NAME = re.compile(r"J\.A\.R\.V\.I\.S\.|jarvis", re.IGNORECASE)
# Keys whose values the owner reads on screen (Home Screen, Settings, Siri, permission alerts).
VISIBLE_KEY = re.compile(r"^(CFBundleDisplayName|CFBundleName|INAlternativeAppName|NS\w+UsageDescription)$")


def _project():
    return yaml.safe_load((COMPANION / "project.yml").read_text(encoding="utf-8"))


def _targets_with_info():
    for name, target in _project()["targets"].items():
        info = target.get("info")
        if info and info.get("properties"):
            yield name, info


def _visible_values(node, path=""):
    """Yields (key path, value) for every user-visible string anywhere in a properties tree."""
    if isinstance(node, dict):
        for key, value in node.items():
            if isinstance(value, str) and VISIBLE_KEY.match(key):
                yield f"{path}{key}", value
            else:
                yield from _visible_values(value, f"{path}{key}.")
    elif isinstance(node, list):
        for i, item in enumerate(node):
            yield from _visible_values(item, f"{path}{i}.")


def test_project_yml_has_targets_with_info():
    names = [name for name, _ in _targets_with_info()]
    assert "JarvisCompanion" in names and "EdenCode" in names


@pytest.mark.parametrize("target,info", list(_targets_with_info()), ids=lambda v: v if isinstance(v, str) else "")
def test_no_jarvis_wording_in_visible_values(target, info):
    leftovers = [f"{key}: {value}" for key, value in _visible_values(info["properties"]) if OLD_NAME.search(value)]
    assert not leftovers, f"{target} still shows the old name: {leftovers}"


@pytest.mark.parametrize("target,info", list(_targets_with_info()), ids=lambda v: v if isinstance(v, str) else "")
def test_committed_plist_matches_project_yml(target, info):
    plist = plistlib.loads((COMPANION / info["path"]).read_bytes())
    drift = {k: (v, plist.get(k)) for k, v in info["properties"].items() if plist.get(k) != v}
    assert not drift, f"{target}: {info['path']} differs from project.yml (yml, plist): {drift}"


def test_old_name_detector_catches_the_old_wording():
    old = {"CFBundleDisplayName": "J.A.R.V.I.S.", "X": [{"INAlternativeAppName": "Jarvis"}],
           "NSMicrophoneUsageDescription": "Listens for “Hey Jarvis”.", "CFBundleURLName": "com.askeden.jarvis.open"}
    hits = [key for key, value in _visible_values(old) if OLD_NAME.search(value)]
    assert hits == ["CFBundleDisplayName", "X.0.INAlternativeAppName", "NSMicrophoneUsageDescription"]


def test_wake_word_in_prompts_is_hey_eden():
    """The wake word is "Hey Eden" (the listener matches "Eden"), not the app's full name."""
    prompts = [f"{target}.{key}: {value}" for target, info in _targets_with_info()
               for key, value in _visible_values(info["properties"]) if "Hey Eden Secretary" in value]
    assert not prompts, f"say “Hey Eden”, not “Hey Eden Secretary”: {prompts}"


# A Swift string literal that names the old assistant as a word. Internal identifiers that only
# happen to sit inside a string (notification category ids like JARVIS_APPROVAL, launch-argument
# keys like JARVISTestServer, the X-Jarvis-Install header) are not words, so they don't match.
OLD_WORD_IN_STRING = re.compile(r'"[^"\n]*(?<![\w-])(J\.A\.R\.V\.I\.S\.|JARVIS|Jarvis(?:es)?)(?![\w-])[^"\n]*"')


def test_no_jarvis_wording_in_companion_swift_strings():
    """Widget names, App Intent titles, tabs, Watch titles, Live Activity text: Eden, not Jarvis.

    Comments and test sources are skipped; type names and other identifiers are outside quotes.
    """
    leftovers = []
    for path in sorted(COMPANION.rglob("*.swift")):
        rel = path.relative_to(COMPANION)
        if rel.parts[0] in {"Tests", "UITests", "EdenCodeTests", "build"}:
            continue
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            code = line.split("//", 1)[0] if not line.lstrip().startswith("//") else ""
            if OLD_WORD_IN_STRING.search(code):
                leftovers.append(f"{rel}:{number}: {line.strip()}")
    assert not leftovers, "user-visible Swift text still says Jarvis:\n" + "\n".join(leftovers)


def test_swift_detector_catches_the_old_wording():
    assert OLD_WORD_IN_STRING.search('Text("JARVIS")')
    assert OLD_WORD_IN_STRING.search('.configurationDisplayName("Jarvis")')
    assert OLD_WORD_IN_STRING.search('Text("Your Jarvises")')
    assert not OLD_WORD_IN_STRING.search('static let approval = "JARVIS_APPROVAL"')
    assert not OLD_WORD_IN_STRING.search('defaults.string(forKey: "JARVISTestServer")')
    assert not OLD_WORD_IN_STRING.search('forHTTPHeaderField: "X-Jarvis-Install"')


# Eden Code (its own App Store app) never shows the companion's name either: the Eden Secretary
# app shares its code (companion/Shared), so Eden Code's own folders and Info.plists are checked.
EDEN_CODE_FOLDERS = ("EdenCode", "EdenCodeWidgets", "EdenCodeNotify", "EdenCodeCommon")
SECRETARY_IN_STRING = re.compile(r'"[^"\n]*(Eden Secretary|Secretary)[^"\n]*"')


def _eden_code_secretary_leftovers():
    leftovers = []
    for folder in EDEN_CODE_FOLDERS:
        for path in sorted((COMPANION / folder).rglob("*.swift")):
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                code = line.split("//", 1)[0] if not line.lstrip().startswith("//") else ""
                # (Problem.swift swaps the shared words for Eden Code's: the name is what it replaces.)
                if "replacingOccurrences(of:" in code:
                    continue
                if SECRETARY_IN_STRING.search(code) or OLD_WORD_IN_STRING.search(code):
                    leftovers.append(f"{path.relative_to(COMPANION)}:{number}: {line.strip()}")
    return leftovers


def test_no_eden_secretary_wording_in_eden_code_swift_strings():
    leftovers = _eden_code_secretary_leftovers()
    assert not leftovers, "Eden Code's own text names the companion app:\n" + "\n".join(leftovers)


@pytest.mark.parametrize("target", ["EdenCode", "EdenCodeWidgets", "EdenCodeNotify"])
def test_eden_code_targets_show_only_eden_code(target):
    info = _project()["targets"][target]["info"]["properties"]
    assert info["CFBundleDisplayName"] == "Eden Code"
    leftovers = [f"{key}: {value}" for key, value in _visible_values(info) if "Secretary" in value or OLD_NAME.search(value)]
    assert not leftovers, f"{target} shows another app's name: {leftovers}"


def test_secretary_detector_catches_the_companions_name():
    assert SECRETARY_IN_STRING.search('throw JarvisError.unreachable("Sign in to Eden Secretary on this iPad first")')
    assert not SECRETARY_IN_STRING.search("// the Eden Secretary app shares this code")
