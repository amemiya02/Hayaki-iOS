#!/usr/bin/env python3
"""Checks the conventions of this repository that no compiler checks.

    scripts/check.py

It reads the source only: no build, no dependencies, about a second. CI runs it
first, and so does scripts/test.sh. Each line it prints names the place, the
rule, what to do, and where the rule is written.

Most rules have no exceptions. The rest have some from before the rule existed,
listed in ALLOWED. That list may only get shorter.
"""
import collections
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PACKAGES_DOC = "docs/feature-packages.md"
DESIGN_DOC = "docs/specs/ink-and-signal.md"

# Which local modules each module may import. Frameworks are not listed.
BASE = "AnkiCore AnkiProto CollectionStore HayakiAppearance "
MAY_IMPORT = {
    "AnkiProto": "",
    "AnkiCore": "AnkiProto HayakiBridge",
    "CollectionStore": "AnkiCore AnkiProto",
    "CollectionTesting": "AnkiCore AnkiProto CollectionStore",
    "HayakiAppearance": "",
    "ExtensionBridge": "",
    "StudyFeature": BASE,
    "DeckOptionsFeature": BASE,
    "StatisticsFeature": BASE,
    "SyncFeature": BASE,
    "SyncTesting": "CollectionTesting",
    "PackagesFeature": BASE,
    "ReminderFeature": BASE,
    "NoteEditorFeature": BASE + "StudyFeature",
    "DecksFeature": BASE + "DeckOptionsFeature PackagesFeature ReminderFeature StudyFeature",
    "BrowseFeature": BASE + "DecksFeature NoteEditorFeature PackagesFeature StudyFeature",
    "SettingsFeature": BASE + "NoteEditorFeature PackagesFeature ReminderFeature StatisticsFeature StudyFeature SyncFeature",
    "AppShell": BASE + "BrowseFeature DeckOptionsFeature DecksFeature ExtensionBridge NoteEditorFeature PackagesFeature "
                       "ReminderFeature SettingsFeature StatisticsFeature StudyFeature SyncFeature",
    "App": "AppShell",
    # Only the app process opens the collection, so extensions never link the Engine.
    "Extensions/Share": "ExtensionBridge",
    "Extensions/Widgets": "ExtensionBridge HayakiAppearance",
}
ENGINE = {"AnkiCore", "AnkiProto", "CollectionStore", "HayakiBridge"}

# What was there before each rule, counted per file (or per string).
ALLOWED = {
    "fixed font": {
        "DecksFeature/DeckListScreen.swift": 1,
        "DecksFeature/StudyAccessory.swift": 1,
        "NoteEditorFeature/EditorMediaScreen.swift": 1,
        "NoteEditorFeature/ImageOcclusionEditor.swift": 1,  # drawn on the image, scales with it
        "SyncFeature/DeckSyncButton.swift": 1,
    },
    "motion": {
        "BrowseFeature/BrowseScreen.swift": 1,
        "SettingsFeature/AppearanceSettingsScreen.swift": 2,
        "SettingsFeature/ThemePicker.swift": 1,
    },
    "colour": {
        "BrowseFeature/BrowseScreen.swift": 1,  # flags
        "NoteEditorFeature/ImageOcclusionEditor.swift": 3,  # masks, saved in the note
        "StudyFeature/CardWebView.swift": 1,  # the card's own background
        "StudyFeature/ReviewerWhiteboard.swift": 3,  # the learner's pens
        "Extensions/Widgets/DeckWidgets.swift": 1,  # the accent the app sends
    },
    "direct write": {
        "BrowseFeature/CardBrowserModel.swift": 2,
        "PackagesFeature/CollectionMaintenanceModel.swift": 4,
        "StatisticsFeature/StatisticsPreferences.swift": 1,
        "SyncFeature/SyncModel.swift": 1,
    },
    "bundle": {},
    "plural": {
        "DeckOptionsFeature: Preset %u of %u · %u reviews": 1,
        "DeckOptionsFeature: Processing %u reviews": 1,
        "DeckOptionsFeature: The %lld decks using it will use the Default preset instead. Takes effect when you save.": 1,
        "DeckOptionsFeature: Used by %lld decks. Changes apply to all of them.": 1,
        "DecksFeature: %lld new cards available.": 1,
        "DecksFeature: %lld review cards available.": 1,
        "NoteEditorFeature: %lld Notes Selected": 1,
        "NoteEditorFeature: %u Notes": 1,
        "StudyFeature: You reviewed %lld cards in %lld minutes.": 1,
    },
    "scroll background": {
        "Extensions/Share/ShareViewController.swift": 1,  # Share sheet extension does not link HayakiAppearance
    },
}

problems = []


def report(path, line, message, where):
    problems.append((str(path), line, f"{message} ({where})"))


def ratchet(name, found, message, where):
    """Reports what `found` ({key: [(path, line)]}) has beyond ALLOWED[name], and entries of it that are out of date."""
    allowed = ALLOWED[name]
    for key, places in found.items():
        limit = allowed.get(key, 0)
        if len(places) > limit:
            note = f" ALLOWED permits {limit} in this file and there are {len(places)}." if limit else ""
            for path, line in places:
                report(path, line, message + note, where)
    script = Path(__file__).read_text(encoding="utf-8")
    for key, limit in allowed.items():
        left = len(found.get(key, []))
        if left < limit:
            line = script.count("\n", 0, script.index(f'"{key}":', script.index(f'"{name}": {{'))) + 1
            fix = f"Lower it to {left}" if left else "Remove the entry"
            report("scripts/check.py", line, f'ALLOWED["{name}"] permits {limit} for "{key}" and {left} are left. {fix}.', PACKAGES_DOC)


# Reading Swift


def opening_bracket(code, i):
    """The offset of the bracket still open before `i`, or -1."""
    depth = 0
    while (i := i - 1) >= 0:
        depth += (code[i] in ")]}") - (code[i] in "([{")
        if depth < 0:
            break
    return i


def closing_bracket(code, start):
    """The offset of the bracket that closes the one at `start`."""
    depth = 0
    for i in range(start, len(code)):
        depth += (code[i] in "([{") - (code[i] in ")]}")
        if depth == 0:
            return i
    return len(code) - 1


def flat(code):
    """`code` without the brackets in it and what they hold."""
    while code != (outer := re.sub(r"[(\[{][^()\[\]{}]*[)\]}]", "", code)):
        code = outer
    return code


class Swift:
    """A Swift file. `code` is its text at the same offsets, with comments and what strings say blanked out.
    The quotes stay, and so does code interpolated into a string."""

    def __init__(self, path):
        self.path = path.relative_to(ROOT)
        parts = self.path.parts
        depth = {"Packages": 4, "Extensions": 2}.get(parts[0], 1)
        self.folder = ROOT.joinpath(*parts[:depth])
        self.module = parts[3] if depth == 4 else "/".join(parts[:depth])
        self.name = "/".join((self.module,) + parts[depth:])
        self.text = path.read_text(encoding="utf-8")
        self.strings = []  # (offset, content), with each interpolation as a NUL
        self.blanked = list(self.text)
        self.read_code(0)
        self.code = "".join(self.blanked)

    def blank(self, start, end):
        self.blanked[start:end] = [character if character == "\n" else " " for character in self.text[start:end]]

    def read_code(self, i, interpolated=False):
        """Reads from `i` to the end of the file, or of the interpolation whose bracket is at `i`, and returns that end."""
        depth = 0
        token = re.compile(r'//|/\*|#*"|[()]')
        while match := token.search(self.text, i):
            start, i = match.span()
            if match[0] in "()":
                depth += 1 if match[0] == "(" else -1
                if interpolated and depth == 0:
                    return i
            elif match[0].endswith('"'):
                i = self.read_string(start)
            else:
                end = self.text.find("\n" if match[0] == "//" else "*/", i)
                i = len(self.text) if end < 0 else end + 2 * (match[0] == "/*")
                self.blank(start, i)
        return len(self.text)

    def read_string(self, start):
        """Reads the string literal at `start` and returns its end."""
        hashes, quote = re.compile(r'(#*)("""|")').match(self.text, start).groups()
        i = start + len(hashes + quote)
        content = []
        while i < len(self.text) and not self.text.startswith(quote + hashes, i):
            if quote == '"' and self.text[i] == "\n":
                quote = hashes = ""  # not a string after all: a quote inside a regex literal
                break
            begin = i
            if self.text.startswith("\\" + hashes, i):
                i += 1 + len(hashes)
                if self.text[i] == "(":
                    self.blank(begin, i)
                    i = self.read_code(i, interpolated=True)
                    content.append("\0")
                    continue
                escape = re.compile(r"u\{(\w+)\}|.", re.S).match(self.text, i)
                content.append(chr(int(escape[1], 16)) if escape[1] else {"n": "\n", "t": "\t"}.get(escape[0], escape[0]))
                i = escape.end()
            else:
                content.append(self.text[i])
                i += 1
            self.blank(begin, i)
        self.strings.append((start, "".join(content)))
        return i + len(quote + hashes)

    def line(self, offset):
        return self.text.count("\n", 0, offset) + 1

    def places(self, pattern):
        return [(self.path, self.line(match.start())) for match in re.finditer(pattern, self.code)]


def files(*folders):
    """The source files under `folders`, without generated, built and third-party ones."""
    skipped = {"Generated", "Frameworks", "WebAssets", "target", "build", ".build", ".swiftpm"}
    for folder in folders:
        for parent, children, names in os.walk(ROOT / folder):
            children[:] = sorted(set(children) - skipped)
            yield from (Path(parent) / name for name in sorted(names))


sources = [
    Swift(path) for path in files(*sorted(ROOT.glob("Packages/*/Sources")), "App", "Extensions") if path.suffix == ".swift"
]
shipped = [source for source in sources if not source.module.endswith("Testing")]


# Modules


def check_imports():
    local = {name for name in MAY_IMPORT if "/" not in name} | ENGINE
    # Also "@testable import X", "public import X" and "import struct X.Y".
    kinds = "struct|class|enum|protocol|func|var|let|typealias"
    statement = re.compile(rf"(?:^|;)[ \t]*(?:@\w+(?:\([^)]*\))?\s+)*(?:\w+\s+)?import\s+(?:(?:{kinds})\s+)?(\w+)", re.M)
    for source in sources:
        if source.module not in MAY_IMPORT:
            report(source.path, 1, f"{source.module} is a new module. Add what it may import to MAY_IMPORT.", "scripts/check.py")
            continue
        for match in statement.finditer(source.code):
            name, line = match[1], source.line(match.start(1))
            if name in {"SwiftUI", "UIKit", "AppKit"} and "Model" in source.path.stem:
                report(source.path, line, f"A model must not import {name}. Keep the state here and move what draws it to the screen.", PACKAGES_DOC)
            if name not in local or name == source.module or name in MAY_IMPORT[source.module].split():
                continue
            if source.module.startswith("Extensions/") and name in ENGINE:
                message = f"An extension must not import {name}: only the app opens the collection. Exchange files through ExtensionBridge."
            else:
                message = (f"{source.module} must not import {name}. Let AppShell connect the two, or pass a closure or an environment action. "
                           "If the dependency is intended, add it to MAY_IMPORT.")
            report(source.path, line, message, "MAY_IMPORT in scripts/check.py")


def check_project():
    text = (ROOT / "project.yml").read_text(encoding="utf-8")
    for manifest in sorted(ROOT.glob("Packages/*/Package.swift")):
        name = manifest.parent.name
        if not re.search(rf"^    path: Packages/{name}$", text, re.M):
            line = text.count("\n", 0, text.index("\npackages:")) + 2
            report("project.yml", line, f"Packages/{name} is missing. List it under packages:.", PACKAGES_DOC)
    versions = collections.defaultdict(dict)
    targets = text[text.index("\ntargets:"):text.index("\nschemes:")]
    for target in re.finditer(r"^  (\w+):\n((?:    .*\n|\n)+)", targets, re.M):
        if not re.search(r"^    type: (application|app-extension)$", target[2], re.M):
            continue
        line = text.count("\n", 0, text.index("\ntargets:") + target.start()) + 1
        for setting in ("MARKETING_VERSION", "CURRENT_PROJECT_VERSION"):
            value = re.search(rf'^ +{setting}: "?([\d.]+)', target[2], re.M)
            versions[setting][target[1]] = (value[1] if value else "none", line)
    for setting, values in versions.items():
        given = [value for value, _ in values.values()]
        if len(set(given)) > 1:
            listed = ", ".join(f"{target} {value}" for target, (value, _) in values.items())
            _, line = min(values.values(), key=lambda entry: given.count(entry[0]))  # the odd one out
            report("project.yml", line, f"{setting} differs: {listed}. Give the app and its extensions the same one.", PACKAGES_DOC)


# Collection


def check_collection():
    for source in shipped:
        if "Model" not in source.path.stem:
            continue
        for match in re.finditer(r"\bfunc run\(\) async[^{\n]*\{", source.code):
            body = source.code[match.end():closing_bracket(source.code, match.end() - 1)]
            subscribed = body.find("store.changes()")
            loaded = re.search(r"(?<!for )\bawait\b", body)
            if subscribed < 0 or (loaded and loaded.start() < subscribed):
                report(source.path, source.line(match.start()), "run() must call store.changes() before its first await, "
                       "or it misses a change made while it loads.", PACKAGES_DOC)

    verbs = ("add|after|answer|bury|change|check(?=Database|Media)|clear|custom|empty|extend|find|grade|import|insert|merge|"
             "rebuild|remove|rename|reparent|restore|save|schedule|set|sort|toggle|trash|unbury|update|upgrade")
    # Not edits of the open collection: a new media file, the sync certificate, an import into a closed one, two reads.
    others = r"addMedia\w+|setCustomCertificate|importCollectionPackage|customStudyDefaults|scheduleCardsAsNewDefaults"
    # runDbCommandProto is left out: it reads, and is how the app runs a SELECT.
    methods = rf"(?!(?:{others})\b)(?:(?:{verbs})[A-Z]\w*|undo|redo|runDbCommand(?:ForRowCount)?)\("

    def writes(source):
        # Also "let client = store.core" and "client: CoreClient".
        named = re.findall(r"\b(\w+)\s*=\s*[\w.]*\bcore\b(?!\s*[.(])|\b(\w+)\s*:\s*CoreClient\b", source.code)
        clients = "|".join({"core"}.union(*named) - {""})
        return source.places(rf"\b(?:{clients})\s*\.\s*(?:perform\(\s*(?:CoreCall\s*)?\.\s*)?{methods}")

    found = {
        source.name: writes(source) for source in shipped
        # Not the store itself, nor the UI tests' setup, which runs before the app opens its store.
        if source.module not in {"AnkiCore", "CollectionStore"} and source.path.name != "UITestLaunch.swift"
    }
    ratchet("direct write", found, "This changes the collection without telling other screens. Use store.modify(.call(request)). "
            "If the core returns no change summary, add a method to CollectionStore that signals, as checkMedia() does.", PACKAGES_DOC)


# Strings


def argument_at(code, offset):
    """The call that the literal at `offset` is an argument of: its name, the argument's label, whether it is the
    first, and where the call's bracket opens. The literal may be a branch of "a ? b : c", but no part of anything else."""
    opening = opening_bracket(code, offset)
    name = re.search(r"\w*\s*$", code[max(0, opening - 80):max(0, opening)])[0].strip()
    before, comma, argument = flat(code[opening + 1:offset]).rpartition(",")
    label, value = re.fullmatch(r"\s*(?:(\w+)\s*:)?(.*)", argument, re.S).groups()
    if value.strip() and not re.search(r"(?<!\?)\?(?!\?)(?:.*:)?\s*$", value, re.S):
        return "", None, False, opening
    return name, label, not comma, opening


def own_parameters():
    """The parameters of our own functions and views that take a key: {(module, "metric", None), (module, "Failure", "title")}."""
    found = set()
    for source in shipped:
        for match in re.finditer(r"(?:(\w+)\s+)?(\w+)\s*:\s*LocalizedString(?:Key|Resource)\b", source.code):
            opening = opening_bracket(source.code, match.start())
            if re.search(r"\binit\??\s*$", source.code[max(0, opening - 20):max(0, opening)]):
                opening = opening_bracket(source.code, opening)
            owner = re.search(r"\b(?:func|struct|class)\s+(\w+)[^(){}]*$", source.code[max(0, opening - 200):max(0, opening)])
            if owner:
                label = match[2] if match[1] in {None, "let", "var"} else match[1]
                found.add((source.module, owner[1], None if label == "_" else label))
    return found


def check_strings():
    views = set(("Text Label Button Toggle Section Picker Menu Link Tab TextField SecureField Stepper DatePicker LabeledContent "
                 "DisclosureGroup ContentUnavailableView ProgressView NavigationLink ShareLink GroupBox ControlGroup ColorPicker Gauge "
                 "LocalizedStringResource navigationTitle navigationSubtitle accessibilityLabel accessibilityHint accessibilityValue "
                 "alert confirmationDialog help badge configurationDisplayName description IntentDescription CommandMenu").split())
    labelled = {("searchable", "prompt"), ("TextField", "prompt"), ("SecureField", "prompt"), ("accessibilityAction", "named"),
                ("Parameter", "title"), ("AppShortcut", "shortTitle")}
    # A key whose bundle is given where it is shown.
    assigned = re.compile(r":\s*(?:LocalizedString(?:Key|Resource)|TypeDisplayRepresentation|IntentDescription)\??\s*="
                          r'\s*(?:[^;{}"(]*\?\s*(?:"[^"]*"\s*:\s*)?)?$')
    own = own_parameters()
    elsewhere = collections.defaultdict(list)
    for source in shipped:
        catalog = next(source.folder.rglob("Localizable.xcstrings"), None)
        keys = json.loads(catalog.read_text(encoding="utf-8"))["strings"] if catalog else {}
        for offset, content in source.strings:
            if not re.search(r"[^\W\d_]", content):
                continue
            name, label, first, opening = argument_at(source.code, offset)
            looked_up = label == "localized" or (name, label) in labelled or (name in views and first and not label)
            if not (looked_up or (source.module, name, label) in own or (name in {"LocalizedStringKey", "reviewerLocalized"} and first)
                    or assigned.search(source.code, max(0, offset - 200), offset)):
                continue
            line = source.line(offset)
            if looked_up and source.path.parts[0] == "Packages":
                if "bundle:" not in flat(source.code[opening + 1:closing_bracket(source.code, opening)]):
                    elsewhere[source.name].append((source.path, line))
                    continue
            # A """ literal is left out: its key depends on its indentation.
            if not content.startswith("\n") and not in_catalog(content, keys):
                shown = content.replace("\0", "…")
                report(source.path, line, f'"{shown}" is not in the string catalog of {source.module}. '
                       "Add it with its zh-Hans and ja translations.", PACKAGES_DOC)
    ratchet("bundle", elsewhere, "This string is looked up in the app, not in this package. Write "
            'Text("…", bundle: .module) or String(localized: "…", bundle: .module), or Text(verbatim:) for a name.', PACKAGES_DOC)


def in_catalog(content, keys):
    if "\0" not in content:
        return content in keys
    placeholder = r"%(?:\d+\$)?[-+0-9.]*(?:@|[a-z]+)"
    pattern = re.compile(placeholder.join(re.escape(part.replace("%", "%%")) for part in content.split("\0")))
    return any(pattern.fullmatch(key) for key in keys)


def units(node):
    """Every translated text inside a localization, with its plural and device variations."""
    if isinstance(node, dict):
        if "stringUnit" in node:
            yield node["stringUnit"]
        for name, child in node.items():
            if name != "stringUnit":
                yield from units(child)


def check_catalogs():
    # A number, at most two words, then a plural noun: "%lld cards", "%lld overdue review cards". Not "%lld ms", words that
    # end in -ss, -us or -is ("or less", "for this deck"), other words that are no nouns ("is always shown"), nor the
    # number of one thing ("Step %lld shows the answer").
    joins = ("a|an|the|this|that|these|those|its|each|every|all|and|or|nor|but|if|when|while|until|unless|because|whereas|of|in|on|at|"
             "to|for|from|by|per|with|without|within|as|than|after|before|during|since|over|under|across|through|between|into|plus|minus|"
             "less|is|are|was|were|be|has|have|had|does|do|can|will|must|not|always|sometimes|perhaps|besides|hers|ours|yours|theirs|"
             "[a-z]+wards")
    things = ("action|card|column|day|deck|field|heading|level|mask|month|note|preset|profile|row|simulation|stage|step|template|"
              "version|week|year")
    counted = re.compile(rf"(\b(?:{things}) )?%(?:\d+\$)?(?:lld|llu|ld|lu|d|u)(?: (?!(?:{joins})\b)[a-z]+){{0,2}}?"
                         rf" (?!(?:{joins})\b)[a-z]{{2,}}[^\Wsui\d_]s\b", re.I)
    unpluralized = {}
    for path in files("Packages", "App", "Extensions"):
        if path.suffix != ".xcstrings":
            continue
        text = path.read_text(encoding="utf-8")
        shown = path.relative_to(ROOT)
        module = shown.parts[1] if shown.parts[0] == "Packages" else str(shown.parent)
        for key, entry in json.loads(text)["strings"].items():
            if entry.get("shouldTranslate") is False:
                continue
            place = (shown, text.count("\n", 0, max(0, text.find(f"\n    {json.dumps(key, ensure_ascii=False)} : "))) + 2)
            localizations = entry.get("localizations", {})
            for language in ("zh-Hans", "ja"):
                found = list(units(localizations.get(language)))
                if not found or any(unit["state"] != "translated" or not unit["value"] for unit in found):
                    report(*place, f'"{key}" has no finished {language} translation. All three languages ship together.', f"{DESIGN_DOC} 7.2")
            if any(not match[1] for match in counted.finditer(key)) and '"plural"' not in json.dumps(localizations.get("en", {})):
                unpluralized[f"{module}: {key}"] = [place]
    ratchet("plural", unpluralized, 'This counts a noun, so 1 reads wrong ("1 cards"). '
            'Vary it by plural in English: "one" and "other".', f"{DESIGN_DOC} 7.2")


# Appearance


def missing_scroll_backgrounds(source):
    """Every Form or List in `source` that does not set the Theme's grouped canvas."""
    has_theme_canvas = bool(re.search(r"\bHayakiBackground\b|\.hayakiBackground\(", source.code))
    missing = []
    for match in re.finditer(r"(?<![.\w])(?:Form|List)\s*[({]", source.code):
        opening = match.end() - 1
        if source.code[opening] == "(":
            closing = closing_bracket(source.code, opening)
            body = re.match(r"\s*\{", source.code[closing + 1:])
            end = closing_bracket(source.code, closing + 1 + body.end() - 1) if body else closing
        else:
            end = closing_bracket(source.code, opening)
        after = source.code[end + 1:]
        depth, limit = 0, len(after)
        for index, character in enumerate(after):
            depth += (character in "([{") - (character in ")]}")
            if depth < 0:
                limit = index
                break
        modifiers = after[:limit]
        covered = ".hayakiScrollBackground()" in modifiers or (
            has_theme_canvas and re.search(r"\.scrollContentBackground\(\s*\.hidden\s*\)", modifiers)
        )
        if not covered:
            missing.append((source.path, source.line(match.start())))
    return missing


def check_appearance():
    style = (r"\.rounded\b(?!\()|\.italic\(|\.italicSystemFont\(|\.tracking\(|\.kerning\(|\.textCase\([^)]*\.uppercase|"
             r"\bFont\.custom\(|\.font\(\s*\.custom\(|\.custom\(\s*(?:#*\"|[^()]*\b(?:size|fixedSize):)|\bUIFont(?:\.init)?\(\s*name:")
    # Color(red:…), Color(.sRGB, red:…), CGColor(gray:…), and the same with .init, whose type is not in sight.
    components = r"\.sRGB|\.displayP3|(?:red|white|hue|gray|srgbRed|displayP3Red|genericGray\w*|genericCMYK\w*)\s*:"
    colour = (rf"\b(?:UI|CG)?Color(?:\.Resolved)?(?:\s*\.init)?\(\s*(?:{components}|(?:hex\w*|colorSpace)\s*:)|"
              rf"(?<![\w)])\.init\(\s*(?:{components})")
    fonts, motion, colours, scroll_backgrounds = {}, {}, {}, {}
    for source in shipped:
        for place in source.places(style):
            report(*place, "No SF Rounded, italics, letter-spacing, capitals or custom fonts. "
                   "Use a text style, and set hierarchy by size and weight.", f"{DESIGN_DOC} 4.6")
        scaled = re.findall(r"@ScaledMetric(?:\([^)]*\))?[\w\s]*\bvar (\w+)", source.code)
        follows = "|".join(scaled) or r"\b\B"
        fixed = r"\.system\(\s*size:|(?<!scaledFont\(for: )(?<!scaledFont\(for: UIFont)\.\w*[sS]ystemFont\(\s*ofSize:"
        fonts[source.name] = source.places(rf"(?:{fixed})(?![^,)]*\b(?:{follows})\b)")
        if not re.search(r"reduceMotion", source.code, re.I):
            motion[source.name] = source.places(r"\bwithAnimation\b|\.animation\(|\.symbolEffect\(")
        if source.module != "HayakiAppearance":
            colours[source.name] = source.places(colour)
        scroll_backgrounds[source.name] = missing_scroll_backgrounds(source)
    ratchet("fixed font", fonts, "This size ignores the learner's text size. Use a text style such as .body, "
            "or a size from @ScaledMetric.", f"{DESIGN_DOC} 4.6 and 7.1")
    ratchet("motion", motion, "This file animates and never reads accessibilityReduceMotion. "
            "When it is on, pass nil or a 150 ms fade.", f"{DESIGN_DOC} 4.7")
    ratchet("colour", colours, "Take colours from HayakiAppearance (SemanticColor or the theme), "
            "which has them for light, dark and black.", f"docs/adr/0006-ios-native-visual-design.md and {DESIGN_DOC} 4.1")
    ratchet("scroll background", scroll_backgrounds, "This Form or List uses the system grey instead of the Theme's canvas. "
            "Add .hayakiScrollBackground().", f"{DESIGN_DOC} 4.2")


# Code


def check_code():
    for source in shipped:
        for place in source.places(r"\btry!|\bas!|\bfatalError\(|(?<![.\w])(?:Swift\.)?(?:debugP|p)rint\("):
            report(*place, "No try!, as!, fatalError or print in the app. Throw or handle the failure, and log with Logger.",
                   PACKAGES_DOC)
        lines, code = source.text.split("\n"), source.code.split("\n")
        for match in re.finditer(r"(?:\b(?:class|struct|enum|extension)\b[^{}]*?)?@unchecked\s+Sendable", source.code):
            above = declared = source.line(match.start()) - 1
            # Up over attributes and comments; `code` has a comment as an empty line.
            while above and lines[above - 1].strip() and code[above - 1].strip()[:1] in {"", "@"}:
                above -= 1
            if "@unchecked Sendable" not in "\n".join(lines[above:declared]):
                report(source.path, declared + 1, "Say in the comment above why `@unchecked Sendable` is safe here, by that name, "
                       "or let the compiler check it.", PACKAGES_DOC)
    for path in files("Packages", "App", "Extensions", "UITests", "core", "scripts"):
        if path.suffix in {".swift", ".rs", ".sh", ".html"}:
            for number, text in enumerate(path.read_text(encoding="utf-8").split("\n"), 1):
                if re.search(r'(?<!")\b(?:TODO|FIXME|HACK)\b', text):
                    report(path.relative_to(ROOT), number, "No work markers. Finish it, or open an issue and describe the limit here.",
                           PACKAGES_DOC)


def main():
    for check in (check_imports, check_project, check_collection, check_strings, check_catalogs, check_appearance, check_code):
        check()
    for path, line, message in sorted(set(problems)):
        print(f"{path}:{line}: {message}")
    if problems:
        sys.exit(f"\n{len(set(problems))} problems. The rules are listed in {PACKAGES_DOC}, under Checked conventions.")
    print(f"Conventions hold in {len(sources)} Swift files.")


if __name__ == "__main__":
    main()
