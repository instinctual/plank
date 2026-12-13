#!/usr/bin/env python3
"""Summarize the last complete numeric PLANK sender trace (no payload data)."""
import argparse
import json
import statistics
from pathlib import Path


SOURCE_FIELDS = {"source_submit_ns", "source_datagrams", "source_quinn_ns"}


def read_trace(text):
    complete = None
    current = None
    for line in text.splitlines():
        if line.startswith("PLANK sender-timing begin "):
            header = dict(item.split("=", 1) for item in line.split()[3:])
            current = {"header": header, "columns": None, "rows": []}
        elif current is not None and line.startswith("PLANK sender-timing columns="):
            current["columns"] = line.split("=", 1)[1].split(",")
        elif current is not None and line == "PLANK sender-timing end":
            if current["columns"] is None or len(current["rows"]) != int(current["header"]["rows"]):
                raise ValueError("Incomplete or mismatched sender trace")
            complete = current
            current = None
        elif current is not None and line.startswith("PLANK sender-timing "):
            values = list(map(int, line[len("PLANK sender-timing "):].split(",")))
            if current["columns"] is None or len(values) != len(current["columns"]):
                raise ValueError("Sender trace column mismatch")
            current["rows"].append(dict(zip(current["columns"], values)))
    if complete is None:
        raise ValueError("No complete sender trace; disconnect to flush it")
    return complete


def distribution(values):
    values = sorted(values)
    if not values:
        return None
    return {"mean": round(statistics.mean(values), 4),
            "p95": round(values[(95 * (len(values) - 1)) // 100], 4),
            "max": round(values[-1], 4)}


def has_originals(r):
    if r["failed"] or not r["source_datagrams"]:
        return False
    if not (0 < r["source_datagrams"] <= r["datagrams"]
            and 0 <= r["source_quinn_ns"] <= r["source_submit_ns"] <= r["send_ns"]
            and 0 <= r["quinn_ns"] - r["source_quinn_ns"] <= r["send_ns"] - r["source_submit_ns"]):
        raise ValueError("Invalid original datagram timing")
    return True


def source_submission(completed):
    """Compare intervals between the same adjacent frames at three sender stages."""
    pairs = [(a, b) for a, b in zip(completed, completed[1:])
             if b["frame"] == a["frame"] + 1]
    result = {}
    for name, key in (("key", 1), ("delta", 0)):
        selected = [r for r in completed if r["key"] == key]
        adjacent = [(a, b) for a, b in pairs if b["key"] == key]
        result[name] = {
            "frames": len(selected),
            "post_source_ms": distribution(
                [(r["send_ns"] - r["source_submit_ns"]) / 1e6 for r in selected]),
            "adjacent_pairs": len(adjacent),
            "interval_ms": {
                stage: distribution([(stamp(b) - stamp(a)) / 1e6 for a, b in adjacent])
                for stage, stamp in (
                    ("enqueue", lambda r: r["dequeue_ns"] - r["queue_ns"]),
                    ("originals", lambda r: r["dequeue_ns"] + r["source_submit_ns"]),
                    ("finish", lambda r: r["dequeue_ns"] + r["send_ns"]),
                )
            },
        }
    return result


def summarize(trace):
    rows = trace["rows"]
    split = SOURCE_FIELDS.intersection(trace["columns"])
    if split and split != SOURCE_FIELDS:
        raise ValueError("Incomplete original datagram timing columns")
    completed = [r for r in rows if has_originals(r)] if split else []
    groups = {}
    for name, key_flag in (("all", None), ("key", 1), ("delta", 0)):
        selected = rows if key_flag is None else [r for r in rows if r["key"] == key_flag]
        groups[name] = {"frames": len(selected)}
        if not selected:
            continue
        originals = completed if key_flag is None else [
            r for r in completed if r["key"] == key_flag]
        groups[name]["bytes"] = distribution([r["bytes"] for r in selected])
        groups[name]["milliseconds"] = {
            key: distribution([r[key] / 1e6 for r in (originals if key in split else selected)])
            for key in trace["columns"] if key.endswith("_ns") and key != "dequeue_ns"
        }
        groups[name]["totals_ms"] = {
            key: round(sum(r[key] for r in selected) / 1e6, 4)
            for key in ("send_ns", "fec_copy_ns", "fec_encoder_ns", "fec_repair_ns",
                        "quinn_ns")
        }
    extra = {}
    if split:
        extra["source_submission"] = source_submission(completed)
    return {"header": trace["header"], "groups": groups, **extra,
            "wire_bps_values": sorted({r["wire_bps"] for r in rows}),
            "queue_drops_at_last_dequeue": rows[-1]["queue_drops"] if rows else 0,
            "failed_submissions": sum(r["failed"] for r in rows),
            "slowest_frames": sorted(rows, key=lambda r: r["send_ns"], reverse=True)[:12],
            "notes": ["Elapsed wall times, not CPU time or delivery/ACK time.",
                      "FEC total includes Quinn calls; do not sum nested totals.",
                      "Quinn call time includes its lock and submission work; not a pure mutex measurement.",
                      "Queue drops sampled at dequeue; terminal/cancelled frame can be absent."]}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    args = parser.parse_args()
    print(json.dumps(summarize(read_trace(args.log.read_text())), indent=2))
