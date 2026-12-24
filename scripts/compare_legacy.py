"""Rebuild the compatibility baseline from local Git, no worktree changes."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess

ROOT = Path(__file__).resolve().parents[1]
CLI = "_build/native/debug/build/cmd/forge/forge.exe"


def run(cwd, *args):
    return subprocess.run(args, cwd=cwd, check=True, stdout=subprocess.PIPE).stdout


def main():
    with TemporaryDirectory() as tmp:
        old = Path(tmp)
        archive = old / "baseline.tar"
        run(ROOT, "git", "archive", "e66ead0", "-o", archive)
        run(old, "tar", "-xf", archive)
        for cwd in (old, ROOT):
            run(cwd, "moon", "build", "--target", "native", "--debug")
        files = sorted((old / "examples").glob("*.json"))
        for f in files:
            op = "layout" if "external" in f.name else "build"
            for cwd, label in ((old,"before"), (ROOT,"after")):
                run(cwd, CLI, op, f.relative_to(old), old / label)
            names = ["layout.json"] + (["scene.obj"] if op == "build" else [])
            for name in names:
                assert (old/"before"/name).read_bytes() == (old/"after"/name).read_bytes(), (f.name,name)
            print("identical", f.name, *names)


if __name__ == "__main__":
    main()
