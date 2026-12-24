"""An ordinary project function. Its output is editable focus-options JSON."""
import json
import sys
from pathlib import Path


def propose(measured):
    warm, cool, plan = measured
    red, blue = [ref["palette"][0]["rgb"] for ref in (warm, cool)]
    court = plan["grid"]
    row = [[255] * len(court[0]), [0] * len(court[0])]
    def trial(key, label, color, grid, stripes):
        return {"id": key, "label": label, "edit": {".": {
            "color": color, "stripes": stripes, "rules": {"row": {"grid": grid}}}}}
    return [
        trial("line", "蓝绿长街", blue, row, 7),
        trial("court", "朱红门廊", red, court, 5),
        trial("air", "疏排双翼", blue, [[0, 255, 0, 255, 0], court[1]], 3),
    ]


if __name__ == "__main__":
    data = json.loads(Path(sys.argv[1]).read_bytes())
    print(json.dumps(propose(data), ensure_ascii=False, indent=2))
