#!/usr/bin/env python3
"""Checks that every interface text has a Spanish translation.

The compiler lists the texts the app looks up (LocalizedStringKey and tr("…")); this compares them with
Resources/es.lproj/Localizable.strings, and also looks for Spanish text left in the code.
  scripts/check-localization.py          exits with 1 if something is missing or left over
  scripts/check-localization.py --list   prints the keys found
"""
import glob, json, os, re, subprocess, sys, tempfile

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sources = sorted(glob.glob("Sources/Hypercoder/*.swift"))
modules = next((d for d in (".build/debug/Modules", ".build/release/Modules") if os.path.isdir(d)), None)
if not modules:
    sys.exit("Build first: swift build")

keys = {}
with tempfile.TemporaryDirectory() as tmp:
    r = subprocess.run(["swiftc", "-parse-as-library", "-module-name", "Hypercoder", "-swift-version", "5", "-Onone", "-wmo",
                        "-I", modules, "-emit-module", "-emit-module-path", f"{tmp}/Hypercoder.swiftmodule",
                        "-c", *[os.path.abspath(s) for s in sources], "-o", f"{tmp}/out.o",
                        "-emit-localized-strings", "-emit-localized-strings-path", tmp],
                       capture_output=True, text=True)
    if r.returncode:
        sys.exit(r.stderr[-3000:])
    for f in glob.glob(f"{tmp}/**/*.stringsdata", recursive=True):
        d = json.load(open(f))
        for items in d["tables"].values():
            for i in items:
                keys.setdefault(i["key"], f"{os.path.basename(d['source'])}:{i['location']['startingLine']}")
if not keys:
    sys.exit("The compiler listed no texts")

specifier = re.compile(r"%(?:\d+\$)?(?:lld|ld|d|@|lf|f|%)")
# Texts made only of placeholders and symbols, or the same in both languages, need no entry.
wanted = {k: w for k, w in keys.items() if re.search(r"[^\W\d_]", specifier.sub("", k))}
if "--list" in sys.argv:
    print("\n".join(f"{w}\t{k!r}" for k, w in sorted(wanted.items(), key=lambda x: x[1])))
    sys.exit()

table = json.loads(subprocess.run(["plutil", "-convert", "json", "-o", "-", "Resources/es.lproj/Localizable.strings"],
                                  capture_output=True, text=True, check=True).stdout)
errors = [f"no translation: {k!r} ({w})" for k, w in wanted.items() if k not in table]
errors += [f"translation not used: {k!r}" for k in table if k not in keys]
for k, v in table.items():
    if sorted(specifier.findall(k)) != sorted(re.sub(r"\d+\$", "", s) for s in specifier.findall(v)):
        errors.append(f"different placeholders: {k!r} → {v!r}")

# Literals with Spanish letters: the code is written in English.
def literals(line, i=0, out=None):
    """Text of each string literal in a line, as the fragments around its \\(…) interpolations."""
    out = [] if out is None else out
    def string(i):
        parts, cur = [], ""
        while i < len(line) and line[i] != '"':
            if line.startswith("\\(", i):
                parts.append(cur); cur = ""; depth = 1; i += 2
                while i < len(line) and depth:
                    if line[i] == '"': i = string(i + 1); continue
                    depth += {"(": 1, ")": -1}.get(line[i], 0)
                    i += 1
            elif line[i] == "\\": cur += "\n" if line[i + 1] == "n" else line[i + 1]; i += 2
            else: cur += line[i]; i += 1
        out.append(parts + [cur])
        return i + 1
    while i < len(line):
        if line.startswith("//", i): break
        i = string(i + 1) if line[i] == '"' else i + 1
    return out

allowed = {"Español"}   # the language's own name
for s in sources:
    own = False # the program for servers has its Spanish in a table of its own
    for n, line in enumerate(open(s), 1):
        own = line.rstrip() == "ES = {" or own and line.rstrip() != "}"
        for parts in [] if own else literals(line):
            for text in parts:
                if re.search("[áéíóúñ¿¡«]", text) and re.search(r"\w", text) and text not in allowed:
                    errors.append(f"Spanish text in the code: {text!r} ({os.path.basename(s)}:{n})")

print("\n".join(errors) if errors else f"{len(wanted)} texts, all translated")
sys.exit(1 if errors else 0)
