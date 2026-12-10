#!/usr/bin/env python3
"""Source gate: ineligible encoder probes must not acquire capture resources.

This checks the production lambdas, not a second implementation of their policy.
It supplements (does not replace) real encoder/profile tests on an NVIDIA Host.
"""
import pathlib
import sys
import unittest


SOURCE = pathlib.Path(sys.argv.pop(1)) if len(sys.argv) > 1 else (
    pathlib.Path(__file__).resolve().parents[2]
    / "apps/host/linux/src/video.cpp"
)


class EncoderProbeOrder(unittest.TestCase):
    def test_failed_encoder_does_not_publish_optimistic_flags(self):
        source = SOURCE.read_text()
        body = source.split("bool validate_encoder(", 1)[1].split("\n  }", 1)[0]
        cleanup = body.split("util::fail_guard([&]() {", 1)[1].split("});", 1)[0]
        for codec in ("h264", "hevc"):
            self.assertIn(f"encoder.{codec}.capabilities.reset();", cleanup)
        self.assertNotIn("capabilities.set();", body)
        self.assertEqual(body.count("fg.disable();"), 1)
        self.assertRegex(body, r"fg\.disable\(\);\s*return true;\s*$")

    def test_native_only_probe_proves_the_identity_profile(self):
        source = SOURCE.read_text()
        setup = source.split("bool qualify_native10_encoder(", 1)[1].split("\n  }", 1)[0]
        probe, publish = setup.split("const auto flags = validate_config(display, encoder, config);", 1)
        self.assertIn('plank_capture_source_available("x11-native10"sv)', probe)
        self.assertIn("capture_source_e::x11_native10", probe)
        self.assertIn("COLORSPACE_IDENTITY_GBR", probe)
        self.assertIn("flags < 0 || !(flags & VUI_PARAMS)", publish)
        self.assertIn("encoder.hevc[encoder_t::TEN_BIT_YUV444] = true", publish)
        self.assertNotIn("encoder.h264[", publish)

    def test_eligibility_precedes_capture(self):
        source = SOURCE.read_text()
        probes = {
            "test_yuv444": ("flag_map[encoder_t::PASSED]", "YUV444_SUPPORT"),
            "test_yuv420_10bit": ("flag_map[encoder_t::PASSED]",),
            "test_yuv444_10bit": ("flag_map[encoder_t::PASSED]", "YUV444_SUPPORT"),
        }
        for name, guards in probes.items():
            with self.subTest(probe=name):
                start = source.index("auto " + name + " =")
                body = source[start:source.index("\n      };", start)]
                before, after = body.split("reset_display(", 1)
                for guard in guards:
                    self.assertIn(guard, before)
                    self.assertIn("return", before[before.index(guard):])
                self.assertIn("is_codec_supported(", after)
                self.assertIn("validate_config(disp, encoder, config)", after)
                self.assertIn("!disp", after)

    def test_product_profile_probes_remain(self):
        source = SOURCE.read_text()
        for call in (
            "test_yuv444(encoder.h264, 0)",
            "test_yuv444(encoder.hevc, 1)",
            "test_yuv444_10bit(encoder.hevc, 1)",
        ):
            self.assertTrue(call in source, f"Missing active profile probe: {call}")
        self.assertIn("cbs::validate_sps(", source)
        for retired in ("test_h264_yuv422", "test_yuv444_10bit(encoder.h264", "software_cuda"):
            self.assertNotIn(retired, source)


if __name__ == "__main__":
    unittest.main()
