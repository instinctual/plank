#!/usr/bin/env python3
"""Check that the tested NVENC catalog and private IDR probe are wired into startup."""
import pathlib
import sys
import unittest


SOURCE = pathlib.Path(sys.argv.pop(1)) if len(sys.argv) > 1 else (
    pathlib.Path(__file__).resolve().parents[2]
    / "apps/host/linux/src/video.cpp"
)


class EncoderProbeOrder(unittest.TestCase):
    def test_eligibility_precedes_one_capture_per_backend(self):
        source = SOURCE.read_text()
        probe = source.split("bool validate_encoder(", 1)[1].split("\n  }", 1)[0]
        self.assertEqual(probe.count("reset_display("), 1)
        before, after = probe.split("reset_display(", 1)
        self.assertIn("encoder.supported.reset();", before)
        self.assertIn("plank_capture_source_available(", before)
        self.assertIn("return false;", before.split("plank_capture_source_available(", 1)[1])
        self.assertIn("if (!display)", after)
        self.assertIn("encoder.supported = nvenc::probe_profiles(", after)
        self.assertIn("validate_config(*display, encoder, config)", after)
        self.assertIn("encoder.supported.any()", after)

    def test_only_real_identity_pictures_qualify(self):
        source = SOURCE.read_text()
        probe = source.split("static bool validate_config(", 1)[1].split("int probe_encoders()", 1)[0]
        for check in ("COLORSPACE_IDENTITY_GBR << 1", "profile.bit_depth == 10",
                      "profile.video_format == VIDEO_FORMAT_H264_HIGH8_444",
                      "session->convert(", "session->request_idr_frame()", "session->encode_frame(",
                      "frame.data.empty()", "!frame.idr", "frame.frame_index != 1",
                      "cbs::validate_sps(", "config.capture_source != capture_source_e::x11_native10"):
            self.assertIn(check, probe)
        for retired in ("mail::", "packets->", "test_yuv420", "software_cuda"):
            self.assertNotIn(retired, probe)

    def test_native_retry_only_after_nvfbc_failure(self):
        source = SOURCE.read_text()
        body = source.split("int probe_encoders()", 1)[1].split("\n  }", 1)[0]
        self.assertIn("nvfbc_qualified = validate_encoder(nvenc_direct, capture_source_e::nvfbc_8bit)", body)
        self.assertIn("!nvfbc_qualified && !validate_encoder(nvenc_direct, capture_source_e::x11_native10)", body)
        self.assertLess(body.index("return -1;"), body.index("chosen_encoder = &nvenc_direct"))


if __name__ == "__main__":
    unittest.main()
