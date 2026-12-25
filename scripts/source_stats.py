"""Report tracked source sizes for a Git revision, without inspecting local outputs."""
import argparse
import ast
from collections import defaultdict
from pathlib import Path
import subprocess

LANGUAGES = {".mbt": "MoonBit", ".pkg": "MoonBit", ".mod": "MoonBit",
             ".py": "Python", ".mjs": "JavaScript", ".cjs": "JavaScript",
             ".html": "HTML", ".glsl": "GLSL", ".sh": "Shell"}
# Additional checks without a test suffix. Benchmarks and working tools stay in non-test.
CHECKS = set("""
scripts/acceptance.py scripts/compare_legacy.py scripts/discovery.py scripts/focus.py
scripts/inspector/extension.py scripts/inspector/verify.py scripts/refinement.py
scripts/reuse_town.py scripts/review.py scripts/scenes.py scripts/verify.sh
studies/tide/check.py studies/transfer/check.py
""".split())


def is_test(path):
    p = Path(path)
    return (path in CHECKS or path.startswith("tests/") or p.stem.endswith(("_test", "_wbtest"))
            or p.stem.startswith("test_") or p.name.endswith("probe.cjs"))


def lines(raw, lang):
    rows = raw.decode().splitlines()
    comments = ("//", "/*", "<!--")
    docs = set()
    if lang in {"Python", "Shell"}:
        comments = ("#",)
    if lang == "Python":
        for stmt in ast.walk(ast.parse(raw)):
            if isinstance(stmt, ast.Expr) and isinstance(stmt.value, ast.Constant) and isinstance(stmt.value.value, str):
                docs.update(range(stmt.lineno, stmt.end_lineno + 1))
    code = sum(1 for i, line in enumerate(rows, 1)
               if i not in docs and line.strip() and not line.lstrip().startswith(comments))
    return len(rows), code


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("revision", nargs="?", default="HEAD")
    args = parser.parse_args()
    sha = subprocess.check_output(["git", "rev-parse", "--verify", "--end-of-options",
                                   args.revision + "^{commit}"], text=True).strip()
    print(sha)
    files = subprocess.check_output(["git", "ls-tree", "-rz", sha]).split(b"\0")
    groups = defaultdict(lambda: defaultdict(list))
    for entry in filter(None, files):
        meta, name = entry.decode().split("\t", 1)
        lang = LANGUAGES.get(Path(name).suffix)
        if not lang:
            continue
        raw = subprocess.check_output(["git", "cat-file", "blob", meta.split()[-1]])
        size = (*lines(raw, lang), len(raw))
        groups["all"][lang].append(size)
        if not is_test(name):
            groups["non-test"][lang].append(size)
            if name.split("/")[0] not in {"scripts", "studies"}:
                groups["core"][lang].append(size)
    print("scope language files lines code bytes share")
    for scope, languages in groups.items():
        total = sum(row[-1] for group in languages.values() for row in group)
        for lang, group in sorted(languages.items()):
            physical, code, size = map(sum, zip(*group))
            print(scope, lang, len(group), physical, code, size, f"{100 * size / total:.3f}%")


if __name__ == "__main__":
    main()
