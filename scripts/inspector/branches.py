"""Opt into branch geometry only for matching, already resolved tree instances."""
import hashlib
import json
from pathlib import Path
import subprocess

GENERATOR = Path(__file__).resolve().parents[1] / "trees/realize.mjs"
# The offline viewer embeds all prototypes as JSON. At most 192,000 new
# triangles per page, and at most 3,000 per unique prototype.
LIMIT = 64


def branch_rows(data):
    names = {item["id"] for item in data["assets"] if item.get("source") == "forge/tree@1.0.0"}
    return [row for row in data["instances"] if row["asset"] in names and row.get("mesh")]


def apply_branches(targets, sources, card):
    if not isinstance(card, dict) or card.get("format") != "forge-branches@1" or not isinstance(card.get("settings"), dict):
        raise ValueError("expected forge-branches@1 with settings")
    if not targets:
        raise ValueError("未找到 forge/tree@1.0.0 树实例。保留其他版本和外部资产。")
    if len(targets) > LIMIT:
        raise ValueError(f"分枝预览上限 {LIMIT} 棵，请只传需要近看的区包")
    requests = {}
    keys = []
    for row in targets:
        tree = {"params": row["params"], "seed": row["seed"]}
        blob = json.dumps([card["settings"], tree], allow_nan=False, sort_keys=True)
        key = "branches-" + hashlib.sha256(blob.encode()).hexdigest()
        if key in sources:
            raise ValueError("branch prototype conflicts with input meshes")
        requests[key] = tree
        keys.append(key)
    request = {"rule": card["settings"], "trees": list(requests.values())}
    try:
        result = subprocess.run(["node", str(GENERATOR)], input=json.dumps(request).encode(),
                                capture_output=True, timeout=90)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise ValueError(f"无法运行分枝生成器，检查本地 Node 环境。{exc}") from exc
    if result.returncode:
        raise ValueError(result.stderr.decode(errors="replace")[:400])
    outputs = result.stdout.splitlines()
    if len(outputs) != len(requests):
        raise ValueError("incomplete branch generation")
    generated = {k: json.loads(v) for k, v in zip(requests, outputs)}
    # Commit to the in-memory viewer copy only after the complete pass.
    sources.update(generated)
    for row, key in zip(targets, keys):
        row["mesh"] = key
