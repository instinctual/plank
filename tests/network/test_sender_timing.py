# SPDX-License-Identifier: AGPL-3.0-or-later
import importlib.util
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

    def test_current_trace_without_application_pacer_fields(self):
        source = (Path(__file__).resolve().parents[2] /
                  "protocol/plank-transport/src/sender_trace.rs").read_text()
        exported = re.search(r'PLANK sender-timing columns=([^"\n]+)', source)
        self.assertIsNotNone(exported)
        self.assertEqual(exported.group(1), self.columns)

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
