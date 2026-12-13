#!/usr/bin/env python3
"""Summarize the last complete numeric PLANK sender trace (no payload data)."""
import argparse
from bisect import bisect_left, bisect_right
import csv
import json
import statistics
from pathlib import Path


SOURCE_FIELDS = {"source_submit_ns", "source_datagrams", "source_quinn_ns"}


RELEASE_FIELDS = {"video_seq", "first_release_ns", "source_release_ns", "quinn_queued",
                  "quinn_evictions", "quinn_mtu_drops", "idr_requests", "idr_age_ns"}
AGES = ("first_age_ns", "assembled_age_ns", "released_age_ns", "native_age_ns")
COUNTERS = ("skipped_total", "unrecovered_total", "retired_total", "router_drops", "native_drops")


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


def presentation_gaps(rows, host, has_requests):
    """Compare successive presentations even across missing or filtered frames."""
    submitted = sorted(i for i, s in host.items() if not s["failed"])
    last = None
    for index, current in enumerate(rows):
        if "present_ns" not in current:
            continue
        if last is not None:
            start = rows[last]
            gap = current["present_ns"] - start["present_ns"]
            if gap > 40_000_000:
                a, b = start["frame"], current["frame"]
                between = rows[last + 1:index]
                seen = {r["frame"] for r in between}
                sent = submitted[bisect_right(submitted, a):bisect_left(submitted, b)]
                yield {
                    "from_frame": a, "to_frame": b, "gap_ms": round(gap / 1e6, 5),
                    "receive_gap_ms": round((current["receive_ns"] - start["receive_ns"]) / 1e6, 5),
                    "submitted_without_receipt": [i for i in sent if i not in seen],
                    "unpresented_receipts": len(between),
                    "damaged_frames": [r["frame"] for r in between if r.get("decode_result") == 3],
                    "recovery_filtered": sum(r.get("decode_result") == 5 for r in between),
                    "picture_requests": sum(r["idr_requests"] for r in rows[last:index])
                                        if has_requests else None,
                    "counter_changes": {k: current[k] - start[k] for k in COUNTERS}
                                       if "video_seq" in current and "video_seq" in start else None,
                }
        last = index


def paired_timing(trace, reader):
    """Match one stream by identity. Compare intervals only within a clock."""
    host = {r["frame"]: r for r in trace["rows"]}
    if len(host) != len(trace["rows"]):
        raise ValueError("Duplicate Host frame")
    samples, intervals, requests = [], [], []
    stages = {"reassembly": [], "ordering": [], "handoff": [], "native": []}
    previous = None
    last_id = None
    matched = []
    receiver = csv.DictReader(reader)
    columns = set(receiver.fieldnames or [])
    required = {"frame", "key", "bytes", "receive_ns"}
    transport = {"video_seq", "fec_sources", "fec_missing", *AGES, *COUNTERS}
    picture = {"idr_requests", "idr_request_ns"}
    if (not (required | {"present_ns"}) <= columns or len(columns) != len(receiver.fieldnames or [])
            or any(group & columns and not group <= columns for group in (transport, picture))):
        raise ValueError("Invalid or incomplete receiver header")
    has_requests = "idr_requests" in columns
    for fields in receiver:
        if None in fields or None in fields.values():
            raise ValueError("Invalid receiver column count")
        row = {k: int(v) for k, v in fields.items() if v}
        if (not required <= row.keys()
                or transport & row.keys() and not (transport - {"first_age_ns"}) <= row.keys()
                or has_requests and ("idr_requests" not in row
                                     or bool(row["idr_requests"]) != ("idr_request_ns" in row))):
            raise ValueError("Incomplete receiver sample")
        # A successful native read can return a zeroed timing record. Keep
        # the receipt and presentation even when transport timing was off.
        if row.get("fec_sources") == 0 and not any(row.get(k) for k in transport):
            for key in transport:
                row.pop(key, None)
        elif row.get("first_age_ns") == 0:
            del row["first_age_ns"]
        frame = row["frame"]
        if last_id is not None and frame <= last_id:
            raise ValueError("Receiver frames must increase within a single stream")
        last_id = frame
        if not host or frame < trace["rows"][0]["frame"] or frame > trace["rows"][-1]["frame"]:
            continue
        s = host.get(frame)
        if not s or (s["key"], s["bytes"]) != (row["key"], row["bytes"]):
            raise ValueError(f"Frame {frame} does not match this Host trace")
        if s["failed"]:
            previous = None
            continue
        matched.append(row)
        stamps = {"enqueue": s["dequeue_ns"] - s["queue_ns"],
                  "finish": s["dequeue_ns"] + s["send_ns"], "receive": row["receive_ns"]}
        if s.get("source_datagrams"):
            stamps["originals"] = s["dequeue_ns"] + s["source_submit_ns"]
            for key in ("first_release", "source_release"):
                if s.get(key + "_ns"):
                    stamps[key] = s["dequeue_ns"] + s[key + "_ns"]
        if "present_ns" in row:
            stamps["present"] = row["present_ns"]
        if "video_seq" in row:
            if ("video_seq" in s and s["video_seq"] != row["video_seq"] % (1 << 32)
                    or "source_datagrams" in s and s["source_datagrams"] != row["fec_sources"]):
                raise ValueError(f"Frame {frame} has a different video object or symbol count")
            if not row["fec_sources"] or not 0 <= row["fec_missing"] <= row["fec_sources"]:
                raise ValueError(f"Invalid FEC counts at frame {frame}")
            samples.append(row)
            for stage, key, later in zip(stages, AGES, (*AGES[1:], None)):
                if key == "first_age_ns" and key not in row:
                    continue
                duration = row[key] - (row[later] if later else 0)
                if duration < 0 or row[key] < 0:
                    raise ValueError(f"Invalid receiver ages at frame {frame}")
                stages[stage].append(duration / 1e6)
                # The app samples receive just after the native copy returns.
                stamps[key.removesuffix("_age_ns")] = row["receive_ns"] - row[key]
        if row.get("idr_requests"):
            requests.append({"after_frame": frame, "count": row["idr_requests"],
                             "request_ns": row["idr_request_ns"]})
        if previous and frame == previous[0] + 1:
            delta = {k: round((v - previous[1][k]) / 1e6, 5)
                     for k, v in stamps.items() if k in previous[1]}
            intervals.append({"frame": frame, "key": row["key"], **delta})
        previous = (frame, stamps)
    if not matched:
        raise ValueError("No matching receiver frames")
    stalls = [r for r in intervals if r.get("present", 0) > 40]
    gaps = list(presentation_gaps(matched, host, has_requests))
    coverage = {k: sum(k in r for r in stalls)
                for k in ("enqueue", "originals", "first_release", "source_release", "finish",
                          "first", "assembled", "released", "native", "receive")}
    return {
        "matched_frames": len(matched), "transport_samples": len(samples),
        "all_presentation_gaps_over_40ms": len(gaps),
        "longest_presentation_gaps": sorted(gaps, key=lambda r: -r["gap_ms"])[:12],
        "adjacent_pairs": len(intervals), "presentation_gaps_over_40ms": len(stalls),
        "compared_stalls": coverage,
        "also_over_40ms": {k: sum(r[k] > 40 for r in stalls if k in r) if count else None
                           for k, count in coverage.items()},
        "longest_adjacent_gaps_ms": sorted(stalls, key=lambda r: -r["present"])[:12],
        "stage_ms": {k: distribution(v) for k, v in stages.items()},
        "repaired_frames": sum(r["fec_missing"] > 0 for r in samples) if samples else None,
        "counter_changes": {k: samples[-1][k] - samples[0][k] for k in COUNTERS}
                           if len(samples) > 1 else None,
        "picture_requests": requests if has_requests else None,
    }


def summarize(trace):
    rows = trace["rows"]
    split = SOURCE_FIELDS.intersection(trace["columns"])
    if split and split != SOURCE_FIELDS:
        raise ValueError("Incomplete original datagram timing columns")
    release = RELEASE_FIELDS.intersection(trace["columns"])
    if release and (release != RELEASE_FIELDS or not split):
        raise ValueError("Incomplete Quinn release timing columns")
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
            key: distribution([r[key] / 1e6 for r in (originals if key in split or key in release else selected)
                               if (not key.endswith("_release_ns") or r[key] > 0)
                               and (key != "idr_age_ns" or r["idr_requests"])])
            for key in trace["columns"] if key.endswith("_ns") and key != "dequeue_ns"
        }
        groups[name]["totals_ms"] = {
            key: round(sum(r[key] for r in selected) / 1e6, 4)
            for key in ("send_ns", "fec_copy_ns", "fec_encoder_ns", "fec_repair_ns",
                        "quinn_ns")
        }
    extra = {}
    if release:
        marked = [r for r in completed if r["source_release_ns"]]
        extra["quinn_release"] = {
            "marked_frames": len(marked),
            "unmarked_frames": len(completed) - len(marked),
            "last_original_minus_submit_ms": distribution([
                (r["source_release_ns"] - r["source_submit_ns"]) / 1e6 for r in marked]),
            "queue_depth": distribution([r["quinn_queued"] for r in completed]),
            "evictions_at_last_sample": completed[-1]["quinn_evictions"] if completed else None,
            "mtu_drops_at_last_sample": completed[-1]["quinn_mtu_drops"] if completed else None,
            "picture_requests": [{"before_frame": r["frame"], "count": r["idr_requests"],
                                  "request_ns": r["dequeue_ns"] - r["idr_age_ns"]}
                                 for r in rows if r["idr_requests"]],
        }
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
                      "Quinn release can precede the submit sample. Packing or discard cannot prove UDP egress.",
                      "Adjacent stalls require consecutive frame IDs. All presentation gaps include skipped IDs.",
                      "Receiver stage intervals use app receipt minus native ages and include callback jitter.",
                      "Queue drops sampled at dequeue; terminal/cancelled frame can be absent."]}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    parser.add_argument("--receiver", type=Path, help="Matching playback timing CSV")
    args = parser.parse_args()
    trace = read_trace(args.log.read_text())
    summary = summarize(trace)
    if args.receiver:
        with args.receiver.open(encoding="utf-8-sig", newline="") as reader:
            summary["paired"] = paired_timing(trace, reader)
    print(json.dumps(summary, indent=2))
