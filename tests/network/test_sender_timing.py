# SPDX-License-Identifier: AGPL-3.0-or-later
import importlib.util
import io
from pathlib import Path
import re
import unittest

spec = importlib.util.spec_from_file_location(
    "sender_timing", Path(__file__).resolve().parents[2] / "scripts/test/analyze-sender-timing.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class SenderTimingTests(unittest.TestCase):
    legacy = ("frame,key,bytes,dequeue_ns,queue_ns,depth,wire_bps,queue_drops,"
              "send_ns,fec_total_ns,fec_copy_ns,fec_encoder_ns,fec_repair_ns,"
              "quinn_ns,quinn_max_ns,datagrams,datagram_bytes,failed")
    columns = legacy + ",source_submit_ns,source_datagrams,source_quinn_ns"

    packet_columns = (columns + ",video_seq,first_release_ns,source_release_ns,quinn_queued,"
                      "quinn_evictions,quinn_mtu_drops,idr_requests,idr_age_ns")

    def test_current_trace_without_application_pacer_fields(self):
        source = (Path(__file__).resolve().parents[2] /
                  "protocol/plank-transport/src/sender_trace.rs").read_text()
        exported = re.search(r'PLANK sender-timing columns=([^"\n]+)', source)
        self.assertIsNotNone(exported)
        self.assertEqual(exported.group(1), self.packet_columns)

    def test_legacy_trace_has_no_inferred_split(self):
        text = ("PLANK sender-timing begin rows=1\n"
                f"PLANK sender-timing columns={self.legacy}\n"
                "PLANK sender-timing 7,1,1000,0,10,1,1000000000,0,4000000,"
                "3000000,100000,200000,1000000,500000,5000,2,1300,0\n"
                "PLANK sender-timing end\n")
        summary = module.summarize(module.read_trace(text))
        self.assertNotIn("source_submission", summary)
        self.assertEqual(summary["groups"]["all"]["frames"], 1)
        self.assertEqual(summary["groups"]["key"]["frames"], 1)
        self.assertEqual(summary["groups"]["delta"]["frames"], 0)
        self.assertEqual(summary["groups"]["all"]["totals_ms"], {
            "send_ns": 4.0, "fec_copy_ns": 0.1, "fec_encoder_ns": 0.2,
            "fec_repair_ns": 1.0, "quinn_ns": 0.5})
        self.assertEqual(summary["wire_bps_values"], [1000000000])
        self.assertEqual(summary["failed_submissions"], 0)

    def test_originals_compare_same_adjacent_ids_and_exclude_partial_rows(self):
        def row(i, key, dequeue, queue, original, count=6, failed=0):
            return (f"PLANK sender-timing {i},{key},1000,{dequeue},{queue},0,1000000000,"
                    f"0,4000000,3000000,10,20,30,500000,5000,8,1300,{failed},"
                    f"{original},{count},{count * 1000}\n")

        text = ("PLANK sender-timing begin rows=6\n"
                f"PLANK sender-timing columns={self.columns}\n"
                + row(1, 0, 1000000, 100000, 1000000)
                + row(2, 1, 18000000, 600000, 3000000)
                + row(3, 0, 34000000, 0, 1500000, failed=1)
                + row(4, 0, 50000000, 0, 2000000)
                + row(6, 1, 80000000, 0, 3000000)
                + row(7, 0, 98000000, 0, 0, count=0)
                + "PLANK sender-timing end\n")
        summary = module.summarize(module.read_trace(text))
        split = summary["source_submission"]
        self.assertEqual(split["delta"]["frames"], 2)
        self.assertEqual(split["delta"]["adjacent_pairs"], 0)
        self.assertIsNone(split["delta"]["interval_ms"]["originals"])
        self.assertEqual(split["key"]["adjacent_pairs"], 1)
        self.assertEqual(split["key"]["post_source_ms"]["mean"], 1)
        self.assertEqual({k: v["mean"] for k, v in split["key"]["interval_ms"].items()},
                         {"enqueue": 16.5, "originals": 19, "finish": 17})
        times = summary["groups"]["delta"]["milliseconds"]
        self.assertEqual(times["source_submit_ns"]["mean"], 1.5)
        with self.assertRaises(ValueError):
            module.summarize(module.read_trace(text.replace(",3000000,6,", ",5000000,6,")))
        with self.assertRaises(ValueError):
            module.summarize(module.read_trace(text.replace("source_quinn_ns", "other_ns")))
        with self.assertRaises(ValueError):
            module.summarize(module.read_trace(text.replace(",3000000,6,", ",3999999,6,")))

    def test_paired_trace_keeps_clocks_separate_and_excludes_unavailable_marks(self):
        text = ("PLANK sender-timing begin rows=2\n"
                f"PLANK sender-timing columns={self.packet_columns}\n"
                "PLANK sender-timing 1,0,900,1000000,0,1,1000000000,0,4000000,0,0,0,0,0,0,4,1200,0,"
                "2000000,2,0,1,50000,2250000,1,0,0,0,0\n"
                "PLANK sender-timing 2,1,1100,18000000,0,1,1000000000,0,4000000,0,0,0,0,0,0,4,1500,0,"
                "3000000,2,0,3,60000,0,2,1,0,1,4000000\n"
                "PLANK sender-timing end\n")
        trace = module.read_trace(text)
        summary = module.summarize(trace)
        self.assertEqual(summary["quinn_release"]["marked_frames"], 1)
        self.assertEqual(summary["quinn_release"]["picture_requests"][0]["request_ns"], 14_000_000)
        self.assertIsNone(summary["groups"]["key"]["milliseconds"]["source_release_ns"])
        receiver = ("frame,key,bytes,receive_ns,present_ns,video_seq,first_age_ns,assembled_age_ns,"
                    "released_age_ns,native_age_ns,fec_sources,fec_missing,skipped_total,unrecovered_total,"
                    "retired_total,router_drops,native_drops,idr_requests,idr_request_ns\n"
                    "1,0,900,200000000,0,1,,2000000,1500000,1000000,2,0,1,0,0,1,0,1,203000000\n"
                    "2,1,1100,270000000,75000000,3,55000000,52000000,2000000,1000000,2,1,2,0,0,3,0,0,\n")
        paired = module.paired_timing(trace, io.StringIO(receiver))
        self.assertEqual(paired["stage_ms"]["ordering"]["max"], 50)
        self.assertEqual(paired["stage_ms"]["reassembly"]["mean"], 3)
        self.assertEqual(paired["counter_changes"]["router_drops"], 2)
        self.assertEqual(paired["repaired_frames"], 1)
        self.assertEqual(paired["also_over_40ms"]["assembled"], 0)
        self.assertEqual(paired["also_over_40ms"]["released"], 1)
        self.assertIsNone(paired["also_over_40ms"]["first"])
        self.assertIsNone(paired["also_over_40ms"]["source_release"])
        self.assertEqual(paired["longest_adjacent_gaps_ms"][0]["originals"], 18)
        self.assertEqual(paired["compared_stalls"]["first"], 0)
        self.assertEqual(paired["compared_stalls"]["released"], 1)
        self.assertEqual(paired["longest_presentation_gaps"][0]["picture_requests"], 1)
        # The C API reports an unavailable first timestamp as zero. CSV
        # exporters may also leave the field empty.
        zero_first = receiver.replace("1,,2000000", "1,0,2000000")
        self.assertEqual(module.paired_timing(trace, io.StringIO(zero_first)), paired)
        for bad in (receiver.replace("fec_sources", "unknown"), receiver.replace(",2,1,2,", ",2,,2,"),
                    receiver.replace(",1,203000000", ",1,"), receiver.replace("1100", "1500"), receiver.replace(",3,550", ",4,550"),
                    receiver.replace("52000000", "62000000"), receiver.replace("2,1,1100", "1,1,1100")):
            with self.assertRaises(ValueError):
                module.paired_timing(trace, io.StringIO(bad))
        with self.assertRaises(ValueError):
            module.summarize(module.read_trace(text.replace("quinn_queued", "missing")))

    def test_untimed_frame_preserves_presentation_and_excludes_transport(self):
        trace = {"rows": [{"frame": i, "key": 0, "bytes": 900, "failed": 0,
                           "dequeue_ns": i * 10**7, "queue_ns": 0, "send_ns": 100,
                           "video_seq": i, "source_datagrams": 2, "source_submit_ns": 50}
                          for i in (1, 2)]}
        header = ("frame,key,bytes,receive_ns,present_ns,video_seq,first_age_ns,assembled_age_ns,"
                  "released_age_ns,native_age_ns,fec_sources,fec_missing,skipped_total,unrecovered_total,"
                  "retired_total,router_drops,native_drops\n")

        def analyze(fields):
            return module.paired_timing(trace, io.StringIO(
                header + f"1,0,900,10000000,15000000,{fields}\n"
                "2,0,900,65000000,70000000,2,5000000,4000000,3000000,1000000,2,0,0,0,0,0,0\n"))

        paired = analyze(",".join(["0"] * 12))
        self.assertEqual(paired, analyze(",".join([""] * 12)))
        self.assertEqual(paired["matched_frames"], 2)
        self.assertEqual(paired["transport_samples"], 1)
        self.assertEqual(paired["presentation_gaps_over_40ms"], 1)
        self.assertEqual(paired["compared_stalls"]["first"], 0)
        self.assertEqual(paired["stage_ms"]["reassembly"]["mean"], 1)
        with self.assertRaises(ValueError):
            analyze("1,0,0,0,0,0,0,0,0,0,0,0")

    def test_freeze_includes_gaps_in_receipt_and_filtered_frames(self):
        trace = {"rows": [{"frame": i, "key": 0, "bytes": 500, "failed": 0,
                           "dequeue_ns": i * 10**7, "queue_ns": 0, "send_ns": 100}
                          for i in (1, 2, 3, 4, 6)]}
        receiver = ("frame,key,bytes,receive_ns,present_ns,decode_result\n"
                    "1,0,500,300000000,0,2\n3,0,500,380000000,,3\n"
                    "4,0,500,390000000,,5\n6,0,500,420000000,140000000,2\n")
        paired = module.paired_timing(trace, io.StringIO(receiver))
        self.assertEqual(paired["presentation_gaps_over_40ms"], 0)
        self.assertEqual(paired["all_presentation_gaps_over_40ms"], 1)
        gap, = paired["longest_presentation_gaps"]
        self.assertEqual(gap["gap_ms"], 140)
        self.assertEqual(gap["receive_gap_ms"], 120)
        self.assertEqual(gap["submitted_without_receipt"], [2])
        self.assertEqual(gap["damaged_frames"], [3])
        self.assertEqual(gap["recovery_filtered"], 1)
        self.assertIsNone(gap["picture_requests"])
        self.assertIsNone(gap["counter_changes"])

    def test_only_last_complete_trace(self):
        text = ("PLANK sender-timing begin rows=1\n"
                "PLANK sender-timing columns=frame,send_ns\n"
                "PLANK sender-timing 7,100\nPLANK sender-timing end\n"
                "PLANK sender-timing begin rows=2\n")
        self.assertEqual(module.read_trace(text)["rows"], [{"frame": 7, "send_ns": 100}])

    def test_reject_malformed(self):
        for text in ("", "PLANK sender-timing begin rows=1\nPLANK sender-timing end",
                     "PLANK sender-timing begin rows=1\nPLANK sender-timing columns=frame\n"
                     "PLANK sender-timing 1,2\nPLANK sender-timing end"):
            with self.assertRaises(ValueError):
                module.read_trace(text)


if __name__ == "__main__":
    unittest.main()
