"""Rebuild the compatibility baseline from local Git, no worktree changes."""
import argparse
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def run(cwd, *args):
    return subprocess.run(args, cwd=cwd, check=True, stdout=subprocess.PIPE).stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--revision", default="e66ead0", help="trusted local Git revision to build")
    parser.add_argument("--release", action="store_true")
    args = parser.parse_args()
    revision = run(ROOT, "git", "rev-parse", "--verify", "--end-of-options",
                   args.revision + "^{commit}").decode().strip()
    mode = "release" if args.release else "debug"
    cli = f"_build/native/{mode}/build/cmd/forge/forge.exe"
    print("baseline", revision, mode)
    with TemporaryDirectory() as tmp:
        old = Path(tmp)
        archive = old / "baseline.tar"
        run(ROOT, "git", "archive", revision, "-o", archive)
        run(old, "tar", "-xf", archive)
        for cwd in (old, ROOT):
            run(cwd, "moon", "build", "--target", "native", "--" + mode)
        files = sorted((old / "examples").glob("*.json"))
        assert files, "no baseline examples"
        for f in files:
            op = "layout" if "external" in f.name else "build"
            for cwd, label in ((old,"before"), (ROOT,"after")):
                run(cwd, cli, op, f.relative_to(old), old / label)
            names = ["layout.json"] + (["scene.obj"] if op == "build" else [])
            for name in names:
                assert (old/"before"/name).read_bytes() == (old/"after"/name).read_bytes(), (f.name,name)
            print("identical", f.name, *names)


if __name__ == "__main__":
    main()
