import json, re, sys, pathlib, xml.etree.ElementTree as ET
root = pathlib.Path(sys.argv[1])
problems = []
BS = chr(92)

# --- Mac agent ---
catalog = json.loads((root / "agent/Localization/Localizable.xcstrings").read_text())["strings"]
for key, entry in catalog.items():
    unit = entry.get("localizations", {}).get("fr", {}).get("stringUnit", {})
    if unit.get("state") != "translated" or not unit.get("value"):
        problems.append(f"agent: no French for {key!r}")

def literal_to_pattern(text):
    """A Swift literal with interpolations -> a regex over catalog keys."""
    out, i = "", 0
    while i < len(text):
        if text.startswith(BS + "(", i):
            depth, i = 1, i + 2
            while depth:
                depth += {"(": 1, ")": -1}.get(text[i], 0)
                i += 1
            out += "%(?:@|lld|d)"
        elif text.startswith(BS + '"', i):
            out += re.escape('"'); i += 2
        else:
            out += re.escape(text[i]); i += 1
    return re.compile(out + "$")

shown = re.compile(r'(?:\b(?:Text|Button|Toggle|Picker|Label)|\.help|String)\((?:localized:\s*)?"((?:[^"\\]|\\.)*)"')
keys = list(catalog)
for swift in sorted((root / "agent/Sources").rglob("*.swift")):
    for n, line in enumerate(swift.read_text().splitlines(), 1):
        for literal in shown.findall(line):
            if not re.search("[A-Za-z]{2}", literal):
                continue
            pattern = literal_to_pattern(literal)
            if not any(pattern.match(k) for k in keys):
                problems.append(f"agent: {swift.relative_to(root)}:{n} {literal!r} isn't in the catalog")

# --- Android panel ---
res = root / "panel/app/src/main/res"
def names(path):
    return {s.get("name") for s in ET.parse(path).getroot().iter("string")}
en, fr = names(res / "values/strings.xml"), names(res / "values-fr/strings.xml")
problems += [f"panel: no French for {n}" for n in sorted(en - fr)]
problems += [f"panel: French {n} has no English" for n in sorted(fr - en)]
literal_ui = re.compile(r'\b(?:Text|Tile|Placeholder|tryEmit)\(\s*"([^"]*)"')
for kt in sorted((root / "panel/app/src/main/java").rglob("*.kt")):
    for n, line in enumerate(kt.read_text().splitlines(), 1):
        hit = literal_ui.search(line)
        # ${…} templates show data (a host, a number), not words.
        if hit and re.search("[A-Za-z]{2}", re.sub(r"\$\{[^}]*\}", "", hit.group(1))):
            problems.append(f"panel: {kt.relative_to(root)}:{n} shows English text: {line.strip()[:80]}")

if problems:
    print("\n".join(problems)); print(f"L10N FAIL ({len(problems)})"); sys.exit(1)
print(f"L10N PASS (agent {len(catalog)} strings, panel {len(en)} strings)")
