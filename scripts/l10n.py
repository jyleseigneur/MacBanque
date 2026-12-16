#!/usr/bin/env python3
"""Rebuilds BankManager/Localizable.xcstrings from the keys the compiler extracted and
Localization/en.json (French key -> English text). The French source text is the key, so French
needs no translation file. Usage: scripts/l10n.py <derived-data-dir>   (after an xcodebuild build)
Prints the keys that still lack an English translation, and the translations no longer used."""
import glob, json, os, re, sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
dd = sys.argv[1]
keys = {}
for f in glob.glob(os.path.join(dd, "**", "Objects-normal", "arm64", "*.stringsdata"), recursive=True):
    data = json.load(open(f))
    for entry in data.get("tables", {}).get("Localizable", []):
        keys.setdefault(entry["key"], entry.get("comment", ""))
en = json.load(open(os.path.join(root, "Localization", "en.json")))

def specs(s):
    return sorted(re.findall(r"%(?:\d+\$)?(?:lld|ld|d|@|f|\.\d+f|lf|s)", s.replace("%%", "")))

strings, missing, bad = {}, [], []
for key in sorted(keys):
    entry = {"extractionState": "extracted_with_value"} if False else {}
    loc = {"fr": {"stringUnit": {"state": "translated", "value": key}}}
    if key in en:
        value = en[key]
        if [re.sub(r"\d+\$", "", x) for x in specs(value)] != [re.sub(r"\d+\$", "", x) for x in specs(key)]:
            bad.append(key)
        loc["en"] = {"stringUnit": {"state": "translated", "value": value}}
    elif re.search(r"[A-Za-zÀ-ÿ]", key):
        missing.append(key)
    strings[key] = {"localizations": loc}
out = {"sourceLanguage": "en", "strings": strings, "version": "1.0"}
with open(os.path.join(root, "BankManager", "Localizable.xcstrings"), "w") as f:
    json.dump(out, f, ensure_ascii=False, indent=2, sort_keys=True)
    f.write("\n")
unused = sorted(set(en) - set(keys))
print(f"{len(keys)} clés, {len(missing)} sans anglais, {len(bad)} formats incohérents, {len(unused)} traductions inutilisées")
for k in missing: print("MANQUE", json.dumps(k, ensure_ascii=False))
for k in bad: print("FORMAT", json.dumps(k, ensure_ascii=False))
for k in unused: print("INUTILE", json.dumps(k, ensure_ascii=False))
