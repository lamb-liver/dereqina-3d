"""Summarize JSONL from memory.py without retaining paths or boot times."""
import csv
import json
import statistics as st
import sys

runs = {}
samples = set()
for line in sys.stdin:
    row = json.loads(line)
    if "revision" in row:
        key = row["revision"][:7], row["mode"]
        assert key not in runs
        runs[key] = []
        samples.add(row["sample"])
    else:
        runs[key].append(row)
assert len(samples) == 1 and len(runs) >= 2

writer = csv.writer(sys.stdout, lineterminator="\n")
writer.writerow(["sha", "mode", "stage", "n", "elapsedSec", "cpuSec", "medianMs", "maxMs",
                 "cache", "witnesses", "retained", "rssLow", "rssMedian", "rssHigh", "footprint",
                 "vmCompressed", "reusable", "inUse", "inUseHigh", "allocated", "blocks", "reliefBytes"])


def emit(stage, data, times=None):
    # Replacements are counted once. Repeated measurements of the same witnesses are not.
    def mib(key, reducer=st.median):
        return round(reducer(item[key] for item in data) / 2**20, 4)
    writer.writerow([sha, mode, stage, len(data), round(data[-1]["time"]-start["time"], 3),
                     round(data[-1]["cpu"]-start["cpu"], 3),
                     round(1000*st.median(times), 3) if times else "",
                     round(1000*max(times), 3) if times else "",
                     data[0].get("pack", {}).get("cache", 0),
                     sum(x["watches"] for x in data) if times or stage == "empty-end" else "",
                     sum(x["retained"] for x in data) if times or stage == "empty-end" else "",
                     mib("rss", min), mib("rss"), mib("rss", max), mib("footprint"),
                     mib("compressed"), mib("reusable"), mib("inUse"), mib("inUse", max), mib("allocated"),
                     st.median(x["blocks"] for x in data), sum(x["relief"] for x in data)])


for (sha, mode), rows in runs.items():
    assert rows[0]["phase"] == "empty" and rows[1]["phase"] == "warm"
    assert rows[-1]["phase"] == "final", "incomplete diagnostic run"
    start = rows[0]
    series = [r for r in rows if r["phase"] in ("base", "fio")]
    assert len(series) % 2 == 0
    for i, item in enumerate(series, 1):
        assert item["n"] == i and item["phase"] == ("base" if i % 2 else "fio")
        assert item["pack"]["cache"] == (6 if mode == "exercise" else 1)
        assert item["watches"] == (484 if mode == "exercise" else 92)
    emit("warm", [rows[1]])
    width = 50 if mode == "idle" else 20
    for begin in range(0, len(series), width):
        block = series[begin:begin+width]
        for target in ["fio", "base"]:
            pack = [r for r in block if r["phase"] == target]
            times = [r["time"] - rows[r["n"]]["time"] for r in pack]
            emit(f"{begin+1}-{begin+len(block)}-{target}", pack, times)
    for row in rows[len(series)+2:]:
        emit(row["phase"], [row])
