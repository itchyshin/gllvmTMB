#!/usr/bin/env python3
"""Select PR tests related to changed files. Standard library only."""
import json
import os
import re
import subprocess
import sys
from pathlib import Path, PurePosixPath

ROOT = Path.cwd()

def norm(s):
    return re.sub(r"[^a-z0-9]", "", s.lower())

def is_doc(p):
    q = PurePosixPath(p)
    suffix = q.suffix.lower()
    if suffix in {".md", ".markdown"}:
        return True
    if p.startswith(("man/", "news/")) and suffix in {".rd", ".txt", ".html", ""}:
        return True
    if p.startswith("docs/") and suffix not in {".jl", ".r", ".py", ".sh", ".toml"}:
        return True
    return p == "LICENSE"

def read(p):
    try:
        return (ROOT / p).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""

def julia_tests():
    run = read("test/runtests.jl")
    found = set()
    patterns = [
        r'(?m)^\s*_(?:shard_include)\("([^"]+\.jl)"\)',
        r'(?m)^\s*_shard_include_if\(true,\s*"([^"]+\.jl)"\)',
        r'(?m)^include\("([^"]+\.jl)"\)',
        r'(?m)^include\(joinpath\(@__DIR__,\s*"([^"]+\.jl)"\)\)',
    ]
    for pat in patterns:
        found.update(re.findall(pat, run))
    root = ROOT
    if (root / "test/shard_util.jl").exists():
        # DRModels discovers top-level tests; GLLVModels discovers test/auto.
        if "_discovered" in run:
            for p in (root / "test").glob("test_*.jl"):
                found.add(p.name)
            for p in (root / "test/test-fix-1303-skipped-category.jl",):
                if p.exists():
                    found.add(p.name)
        for p in (root / "test/auto").glob("test_*.jl"):
            found.add("auto/" + p.name)
    excluded = {"shard_util.jl", "runtests.jl", "test_qgate_jet.jl", "test_quality.jl", "test_readme_quickstart.jl"}
    if "_discovered" in run:
        m = re.search(r"const _TEST_EXCLUDE = \[(.*?)\n\]", run, re.S)
        if m:
            excluded.update(re.findall(r'"([^"]+)"', m.group(1)))
    return sorted("test/" + f for f in found
                  if f not in excluded and (root / "test" / f).is_file()
                  and re.fullmatch(r"[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*", f))

def r_tests():
    d = ROOT / "tests/testthat"
    return sorted(str(p.relative_to(ROOT)) for p in d.glob("test-*")
                  if p.is_file() and re.fullmatch(r"test-[A-Za-z0-9_.-]+\.[Rr]", p.name))

def select(changed, lang, pkg):
    changed = list(dict.fromkeys(changed))
    if not changed:
        return "full", [], "No changed files detected."
    relevant = [p for p in changed if not is_doc(p)]
    if not relevant:
        return "skip", [], "Only documentation or Markdown changed."

    tests = r_tests() if lang == "R" else julia_tests()
    testset = set(tests)
    selected = set()
    cache = {}

    def test_key(t):
        name = PurePosixPath(t).stem
        return norm(re.sub(r"^test[-_]", "", name))

    for p in relevant:
        q = PurePosixPath(p)
        name = q.name
        if not (ROOT / p).is_file():
            return "full", [], f"Deleted or renamed file: {p}"
        core = (
            p in {"DESCRIPTION", "NAMESPACE", "Project.toml", "Manifest.toml",
                  "test/Project.toml", "test/runtests.jl", "tests/testthat.R",
                  "configure", "configure.win"}
            or p.startswith(".github/")
            or (lang == "R" and p.startswith("src/"))
            or (lang == "Julia" and p in {f"src/{pkg}.jl", "test/shard_util.jl"})
            or name.startswith(("helper-", "helper_"))
            or name.startswith("setup")
            or q.stem.lower() in {"utils", "util", "zzz", "core", "common"}
            or p in {f"R/{pkg}.R", f"R/{pkg}-package.R"}
        )
        if core:
            return "full", [], f"Core or CI file changed: {p}"
        if p in testset:
            selected.add(p)
            continue

        is_source = (lang == "R" and p.startswith("R/") and q.suffix.lower() == ".r") or (
            lang == "Julia" and p.startswith(("src/", "ext/")) and q.suffix == ".jl")
        matches = []
        key = norm(q.stem)
        if is_source and key:
            for t in tests:
                tk = test_key(t)
                tn = re.sub(r"[-_]", "-", PurePosixPath(t).stem)
                tn = re.sub(r"^test-", "", tn.lower())
                kn = re.sub(r"[-_]", "-", q.stem.lower())
                if tk == key or tn.startswith(kn + "-"):
                    matches.append(t)

            # Improve coverage when test filenames differ from source filenames:
            # find tests that mention functions defined by the changed file.
            if not matches:
                src = read(p)
                if lang == "R":
                    funcs = re.findall(r"(?m)^\s*([A-Za-z.][A-Za-z0-9._]*)\s*(?:<-|=)\s*function\b", src)
                else:
                    funcs = re.findall(r"(?m)^\s*(?:function\s+)?([A-Za-z_][A-Za-z0-9_]*!?)\s*\([^\n]*\)\s*(?:where.*)?(?:=|\n)", src)
                    funcs += re.findall(r"(?m)^\s*function\s+([A-Za-z_][A-Za-z0-9_]*!?)\s*\(", src)
                funcs = sorted({f for f in funcs if len(f) >= 5})
                if not funcs:
                    funcs = [q.stem] if len(q.stem) >= 5 else []
                if funcs:
                    rx = re.compile(r"(?<![A-Za-z0-9_])(?:" + "|".join(re.escape(f) for f in funcs) + r")(?![A-Za-z0-9_])")
                    scored = []
                    for t in tests:
                        if t not in cache:
                            cache[t] = read(t)
                        hits = len(set(rx.findall(cache[t])))
                        if hits:
                            tp = ROOT / t
                            scored.append((-hits, tp.stat().st_size, t))
                    matches = [x[2] for x in sorted(scored)[:3]]
        if not matches:
            return "full", [], f"No related test found for: {p}"
        selected.update(matches)

    if not selected:
        return "full", [], "No related tests selected."
    if len(selected) > 30:
        return "full", [], f"{len(selected)} related test files selected; running the full suite."
    return "selected", sorted(selected), f"Selected {len(selected)} related test file(s)."

def main():
    lang, pkg = sys.argv[1:3]
    base = os.environ.get("BASE_SHA", "")
    try:
        if not base:
            raise RuntimeError("BASE_SHA is empty")
        raw = subprocess.check_output(
            ["git", "diff", "--name-only", "-z", "--no-renames", f"{base}...HEAD"],
            stderr=subprocess.PIPE)
        changed = [x.decode("utf-8", errors="replace") for x in raw.split(b"\0") if x]
        mode, tests, reason = select(changed, lang, pkg)
    except (subprocess.CalledProcessError, RuntimeError) as e:
        changed = []
        mode, tests, reason = "full", [], f"Could not determine changed files: {type(e).__name__}"

    print(reason)
    for p in changed:
        print("changed:", repr(p))
    for t in tests:
        print("test:", t)

    test_files = ",".join(t[len("test/"):] for t in tests) if lang == "Julia" else ",".join(tests)
    test_filter = ""
    if lang == "R" and tests:
        names = [PurePosixPath(t).stem[len("test-"):] for t in tests]
        esc = lambda s: re.sub(r"([^A-Za-z0-9_])", r"\\\1", s)
        test_filter = "^(" + "|".join(esc(n) for n in names) + ")$"

    out = os.environ.get("GITHUB_OUTPUT")
    if out:
        with open(out, "a", encoding="utf-8") as f:
            f.write(f"mode={mode}\n")
            f.write(f"test_files={test_files}\n")
            f.write(f"test_filter={test_filter}\n")

if __name__ == "__main__":
    main()
