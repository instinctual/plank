/**
 * @file src/video.h
 * @brief Declarations for video.
 */
#pragma once

// standard includes
#include <chrono>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

// local includes
#include "input.h"
#include "nvenc/profile_probe.h"
#include "platform/common.h"
#include "thread_safe.h"
#include "video_colorspace.h"

extern "C" {
#include <libavcodec/avcodec.h>
}


namespace video {

  enum class capture_source_e {
    nvfbc_8bit,
    x11_native10,
  };

  /**
   * @brief Encoding configuration requested by a remote client.
   */
  struct config_t {
    std::string output_name;  ///< Capture backend name selected for this session.
    int width;  ///< Video width in pixels.
    int height;  ///< Video height in pixels.
    int framerate;  ///< Requested framerate used in the per-frame bitrate budget.
    int framerateX100;  ///< Optional NTSC-style framerate value, e.g. 59.94 as 5994.
    int bitrate;  ///< Video bitrate in kilobits for the requested framerate.
    int slicesPerFrame;  ///< Number of slices per frame.
    int numRefFrames;  ///< Maximum number of reference frames.
    int encoderCscMode;  ///< Requested color range and SDR colorspace; HDR always uses BT.2020 and ST2084.
    int videoFormat;  ///< Video codec format: 0 = H.264, 1 = HEVC.
    int dynamicRange;  ///< Encoding color depth: 0 = 8-bit, 1 = 10-bit.
    int chromaSamplingType;  ///< Chroma sampling type: 0 = 4:2:0, 1 = 4:4:4, 2 = 4:2:2.
    int enableIntraRefresh;  ///< Intra refresh setting: 0 = disabled, 1 = enabled.
    bool span_desktop {};  ///< Capture and scale the complete virtual desktop rather than one output.
    capture_source_e capture_source {capture_source_e::nvfbc_8bit};  ///< Exact capture path negotiated for this session, or configured during probes.
    std::string encoder_backend;  ///< Exact PLANK encoder backend selected for this session.
    bool greeter_nvfbc_failed {};  ///< Retry the same greeter through XShm after NvFBC startup or grab failure.
    int details_profile {-1};  ///< Negotiated video details profile; negative for probes and older Clients.
  };

  /**
   * @brief Shared event that transports captured images between capture and encode threads.
   */
  using img_event_t = std::shared_ptr<safe::event_t<std::shared_ptr<platf::img_t>>>;

  /**
   * @brief Pixel formats supported by one encoder backend.
   */
  struct encoder_platform_formats_t {
    platf::mem_type_e dev_type;  ///< Platform memory type required by this encoder.
    platf::pix_fmt_e pix_fmt_yuv444_8bit;  ///< 8-bit 4:4:4 input format accepted by this encoder.
    platf::pix_fmt_e pix_fmt_yuv444_10bit;  ///< 10-bit 4:4:4 input format accepted by this encoder.
  };


  /** @brief CUDA encoder formats and independently qualified bookmark profiles. */
  struct encoder_t {
    std::string_view name;  ///< Backend identifier.
    const encoder_platform_formats_t platform_formats;  ///< CUDA surfaces used for the selected bit depth.
    nvenc::supported_profiles supported {};  ///< Exact profiles that passed a test encode.
  };

  // Product encoder descriptors exposed for hardware qualification.
#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
  extern encoder_t nvenc_direct;
#endif

  /** @brief One movable video queue entry, owning its compressed payload. */
  struct packet_t {
    std::vector<uint8_t> data;  ///< Compressed access unit.
    uint64_t frame_index;  ///< Transport sequence number.
    bool idr;  ///< Independent refresh picture.
    void *channel_data;  ///< Session that owns the transport.
    std::optional<std::chrono::steady_clock::time_point> frame_timestamp;  ///< Original capture time.
  };

  extern bool last_encoder_probe_supported_ref_frames_invalidation;

  void capture(
    safe::mail_t mail,
    config_t config,
    void *channel_data
  );

  /**
   * @brief Enumerate outputs visible to the active capture backend.
   * @return Stable output identities and desktop geometry.
   */
  std::vector<platf::display_info_t> output_topology();

  /**
   * @brief Build a stable generation identifier for an output topology.
   * @param outputs Output metadata to fingerprint independent of enumeration order.
   * @return Opaque generation identifier sent to PLANK clients.
   */
  std::string output_topology_generation(const std::vector<platf::display_info_t> &outputs);

  /**
   * @brief Resolve one opaque output ID against a topology snapshot.
   * @return Capture backend name, or no value when the output is absent.
   */
  std::optional<std::string> resolve_output_capture_name(
    const std::vector<platf::display_info_t> &outputs,
    std::string_view output_id
  );

  /**
   * @brief Verify negotiated profiles against an actual display and NVENC.
   * @param encoder Destination for the verified capabilities.
   * @param source Capture backend to test.
   * @return True if at least one eligible profile produced a valid frame.
   */
  bool validate_encoder(encoder_t &encoder, capture_source_e source);

  /**
   * @brief Probe encoders and select the preferred encoder.
   * The startup thread retries failed qualification before admitting sessions.
   * @warning Published capabilities must never be modified by a subsequent probe.
   * @return 0 when a usable encoder is selected; nonzero when probing fails.
   */
  int probe_encoders();

  /** Return whether a named PLANK per-session encoder was qualified at startup. */
  bool encoder_backend_available(std::string_view backend);

  /** Return whether one exact PLANK encoding mode passed its real encoder probe. */
  bool encoding_mode_available(std::string_view mode);

  /**
   * @brief Report whether a negotiated PLANK capture source is available.
   *
   * @param source PLANK protocol capture-source name.
   * @return `true` when the platform discovered that exact source.
   */
  bool capture_source_available(std::string_view source);

  /** Select a previously qualified encoder for the next single-client session. */
  bool select_encoder_backend_for_session(std::string_view backend);

  /** Return exact direct-NVENC capability bits used by server-info advertisement. */
  bool nvenc_direct_supports_h264_444_8bit();
  bool nvenc_direct_supports_hevc_444_8bit();
  bool nvenc_direct_supports_hevc_444_10bit();

  // Several NTSC standard refresh rates are hardcoded here, because their
  // true rate requires a denominator of 1001. ffmpeg's av_d2q() would assume it could
  // reduce 29.97 to 2997/100 but this would be slightly wrong. We also include
  // support for 23.976 film in case someone wants to stream a film at the perfect
  // framerate.
  /**
   * @brief Convert a framerate stored as hundredths of Hz to an FFmpeg rational.
   *
   * @param framerateX100 Framerate multiplied by 100, such as 5994 for 59.94 Hz.
   * @return Rational frame rate preserving NTSC fractional rates when applicable.
   */
  inline AVRational framerateX100_to_rational(const int framerateX100) {
    if (framerateX100 % 2997 == 0) {
      // Multiples of NTSC 29.97 e.g. 59.94, 119.88
      return AVRational {(framerateX100 / 2997) * 30000, 1001};
    }
    switch (framerateX100) {
      case 2397:  // the other weird NTSC framerate, assume these want 23.976 film
      case 2398:
        return AVRational {24000, 1001};
      default:
        // any other fractional rate can be reduced by ffmpeg. Max is set to 1 << 26 based on docs:
        // "rational numbers with |num| <= 1<<26 && |den| <= 1<<26 can be recovered exactly from their double representation"
        return av_d2q((double) framerateX100 / 100.0f, 1 << 26);
    }
  }

  /**
   * @brief Requested framerate as an exact rational.
   * Uses the exact fractional rate when the client provided an X100 value,
   * otherwise the integer framerate over 1.
   *
   * @param config Stream configuration carrying the requested framerate.
   * @return Requested frame rate as a rational.
   */
  inline AVRational framerate_to_rational(const config_t &config) {
    if (config.framerateX100 > 0) {
      return framerateX100_to_rational(config.framerateX100);
    }
    return AVRational {config.framerate, 1};
  }

  /**
   * @brief Capture frame interval for the requested framerate.
   * Uses the exact fractional rate when the client provided an X100 value.
   *
   * @param config Stream configuration carrying the requested framerate.
   * @return Duration of a single frame interval in nanoseconds.
   */
  inline std::chrono::nanoseconds capture_frame_interval(const config_t &config) {
    const AVRational fps = framerate_to_rational(config);
    return std::chrono::nanoseconds {(static_cast<int64_t>(fps.den) * 1'000'000'000LL) / fps.num};
  }
}  // namespace video
