/**
 * @file src/video.cpp
 * @brief Definitions for video.
 */
// standard includes
#include <algorithm>
#include <array>
#include <atomic>
#include <bitset>
#include <cerrno>
#include <charconv>
#include <cmath>
#include <cstring>
#include <thread>
#include <utility>

// local includes
#include "capture_image_pool.h"
#include "cbs.h"
#include "config.h"
#include "frame_timing.h"
#include "globals.h"
#include "input.h"
#include "logging.h"
#include "nvenc/idr_scheduler.h"
#include "nvenc/nvenc_encoder.h"
#include "plank_bitrate.h"
#include "platform/common.h"
#include "sync.h"
#include "video.h"
#ifdef __linux__
  #include "session/session_context.h"
#endif

using namespace std::literals;

namespace video {

  namespace {
    /**
     * @brief Collect bounded display-to-packet timing for NVENC.
     */
    struct integrated_timing_samples_t {
      /**
       * @brief Emit the completed stream's aggregate timing distributions.
       */
      explicit integrated_timing_samples_t(std::string_view conversion_name):
          conversion_name(conversion_name) {}

      ~integrated_timing_samples_t() {
        log_frame_timing("display_to_convert_start", display_to_convert_start_us);
        log_frame_timing(
          conversion_name,
          conversion_us
        );
        log_frame_timing("encode_and_packetize", encode_and_packetize_us);
        log_frame_timing("display_to_packet_ready", display_to_packet_ready_us);
        log_frame_timing("packet_ready_cadence", packet_ready_cadence_us);
      }

      timing_samples_t display_to_convert_start_us;
      timing_samples_t conversion_us;
      timing_samples_t encode_and_packetize_us;
      timing_samples_t display_to_packet_ready_us;
      timing_samples_t packet_ready_cadence_us;
      std::optional<std::chrono::steady_clock::time_point> last_packet_ready;
      std::string_view conversion_name;
    };
  }  // namespace

  void log_frame_timing(std::string_view name, const timing_samples_t &samples) {
    if (samples.size() < 60) {
      return;
    }
    const auto summary = samples.summary();
    BOOST_LOG(info) << "PLANK timing " << name
                    << ": samples=" << summary.count
                    << " percentile_window_samples=" << summary.window_samples
                    << " mean_ms=" << summary.mean / 1000.0
                    << " p50_ms=" << summary.p50 / 1000.0
                    << " p95_ms=" << summary.p95 / 1000.0
                    << " p99_ms=" << summary.p99 / 1000.0
                    << " max_ms=" << summary.maximum / 1000.0
                    << " over_16_67ms=" << summary.over_budget;
  }

  /**
   * @brief Enumerates supported flag options.
   */
  enum flag_e : uint32_t {
    DEFAULT = 0,  ///< Default flags
    REF_FRAMES_INVALIDATION = 1 << 8,  ///< Support reference frames invalidation
    YUV444_SUPPORT = 1 << 10,  ///< Encoder may support 4:4:4 chroma sampling depending on hardware
  };

  /**
   * @brief NVENC encode session and device state for hardware encoding.
   */
  class nvenc_encode_session_t {
  public:
    /**
     * @brief Initialize an NVENC encode session and take ownership of its device.
     *
     * @param encode_device Encode device.
     */
    nvenc_encode_session_t(std::unique_ptr<platf::nvenc_encode_device_t> encode_device):
        device(std::move(encode_device)) {
    }

    /**
     * @brief Encode one frame with NVENC and return the packet payload.
     *
     * @param img Image or frame object to read from or populate.
     * @return Conversion status.
     */
    int convert(platf::img_t &img) {
      if (!device) {
        return -1;
      }
      return device->convert(img);
    }

    /**
     * @brief Mark the frame as a request for an IDR frame.
     */
    void request_idr_frame() {
      refresh.request();
    }

    /**
     * @brief Mark the frame as a request for a normal inter frame.
     */
    void request_normal_frame() {
      // A normal frame must not cancel a refresh waiting for its deadline.
    }

    /**
     * @brief Mark the frame range whose references must be invalidated.
     *
     * @param first_frame First frame.
     * @param last_frame Last frame.
     */
    void invalidate_ref_frames(int64_t first_frame, int64_t last_frame) {
      if (!device || !device->nvenc) {
        return;
      }

      if (!device->nvenc->invalidate_ref_frames(first_frame, last_frame)) {
        request_idr_frame();
      }
    }

    /** @brief Change the target on the same NVENC device between frame submissions. */
    bool reconfigure_bitrate(int kbps) {
      return device->nvenc->reconfigure_bitrate(kbps);
    }

    /** @brief Return the settings currently applied to this encoder. */
    const nvenc::nvenc_encoder::applied_tuning_t &applied_tuning() const {
      return device->nvenc->tuning;
    }

    /**
     * @brief Submit the next frame to NVENC and return the encoded payload.
     *
     * @param frame_index Monotonic frame index assigned by the video pipeline.
     * @return Encoded NVENC frame payload and frame metadata.
     */
    nvenc::nvenc_encoded_frame encode_frame(uint64_t frame_index) {
      if (!device || !device->nvenc) {
        return {};
      }

      const bool force_idr = refresh.take_request(std::chrono::steady_clock::now());
      return device->nvenc->encode_frame(frame_index, force_idr);
    }

  private:
    std::unique_ptr<platf::nvenc_encode_device_t> device;
    nvenc::idr_scheduler refresh;
  };

  /**
   * @brief Capture thread context shared with the encoder session.
   */
  struct capture_ctx_t {
    img_event_t images;  ///< Queue of captured images waiting for encode.
    config_t config;  ///< Stream or encoder configuration captured for the worker.
  };

  /**
   * @brief Asynchronous capture thread state.
   */
  struct capture_thread_async_ctx_t {
    std::shared_ptr<safe::queue_t<capture_ctx_t>> capture_ctx_queue;  ///< Capture ctx queue.
    std::jthread capture_thread;  ///< Capture thread.

    safe::signal_t reinit_event;  ///< Reinit event.
    const encoder_t *encoder_p;  ///< Encoder p.
    sync_util::sync_t<std::weak_ptr<platf::display_t>> display_wp;  ///< Display wp.
  };

  /**
   * @brief Start the asynchronous capture thread.
   *
   * @param ctx Native context object used by the operation or callback.
   * @return 0 when the capture thread is started; nonzero on setup failure.
   */
  int start_capture_async(capture_thread_async_ctx_t &ctx);
  /**
   * @brief Stop capture async processing.
   *
   * @param ctx Native context object used by the operation or callback.
   */
  void end_capture_async(capture_thread_async_ctx_t &ctx);

  // Keep a reference counter to ensure the capture thread only runs when other threads have a reference to the capture thread
  auto capture_thread_async = safe::make_shared<capture_thread_async_ctx_t>(start_capture_async, end_capture_async);  ///< Capture thread async.

#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
  /**
   * @brief Direct CUDA NVENC backend qualified for each PLANK hardware profile.
   */
  encoder_t nvenc_direct {
    "nvenc-direct"sv,
    {
      platf::mem_type_e::cuda,
      platf::pix_fmt_e::nv12,
      platf::pix_fmt_e::p010,
      platf::pix_fmt_e::yuv444p,
      platf::pix_fmt_e::yuv444p16
    },
    {"hevc_nvenc"s},
    {"h264_nvenc"s},
    REF_FRAMES_INVALIDATION | YUV444_SUPPORT
  };
#endif


  static encoder_t *chosen_encoder;
  bool last_encoder_probe_supported_ref_frames_invalidation = false;  ///< Whether the last probe found reference-frame invalidation support.
#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
  static bool nvfbc_qualified = false;  ///< The NvFBC path produced a supported NVENC profile during startup.
#endif

  bool nvenc_direct_supports_h264_444_8bit() {
#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
    return nvenc_direct.h264[encoder_t::PASSED] &&
           nvenc_direct.h264[encoder_t::YUV444];
#else
    return false;
#endif
  }

  bool nvenc_direct_supports_hevc_444_8bit() {
#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
    return nvenc_direct.hevc[encoder_t::PASSED] &&
           nvenc_direct.hevc[encoder_t::YUV444];
#else
    return false;
#endif
  }

  bool nvenc_direct_supports_hevc_444_10bit() {
#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
    return nvenc_direct.hevc[encoder_t::PASSED] &&
           nvenc_direct.hevc[encoder_t::TEN_BIT_YUV444];
#else
    return false;
#endif
  }

  bool encoder_backend_available(std::string_view backend) {
#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
    if (backend == "nvenc-direct"sv) {
      return nvenc_direct_supports_h264_444_8bit() ||
             nvenc_direct_supports_hevc_444_8bit() ||
             nvenc_direct_supports_hevc_444_10bit();
    }

#endif
    return false;
  }

  bool encoding_mode_available(std::string_view mode) {
#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
    if (mode == "h264-8-444-nvenc"sv) {
      return nvenc_direct_supports_h264_444_8bit();
    }
    if (mode == "hevc-8-444-nvenc"sv) {
      return nvenc_direct_supports_hevc_444_8bit();
    }
    if (mode == "hevc-10-444-nvenc"sv) {
      return nvenc_direct_supports_hevc_444_10bit();
    }
#else
    (void) mode;
#endif
    return false;
  }

  bool capture_source_available(std::string_view source) {
#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
    if (source == "nvfbc"sv) {
      return nvfbc_qualified;
    }
    return source == "x11-native10"sv && nvenc_direct_supports_hevc_444_10bit() &&
           platf::plank_capture_source_available(source);
#else
    return false;
#endif
  }

  bool select_encoder_backend_for_session(std::string_view backend) {
    if (!encoder_backend_available(backend)) {
      return false;
    }
#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
    BOOST_LOG(info) << "PLANK selected per-session encoder backend ["sv
                    << nvenc_direct.name << ']';
    return true;
#else
    return false;
#endif
  }

  /**
   * @brief Recreate a display capture object after a capture failure.
   *
   * @param disp Display connection or display handle.
   * @param type Protocol, message, or resource type selector.
   * @param display_name Display name.
   * @param config Configuration values to apply.
   */
  void reset_display(std::shared_ptr<platf::display_t> &disp, const platf::mem_type_e &type, const std::string &display_name, const config_t &config) {
    // We try this twice, in case we still get an error on reinitialization
    for (int x = 0; x < 2; ++x) {
      disp.reset();
      disp = platf::display(type, display_name, config);
      if (disp) {
        break;
      }

      // The capture code depends on us to sleep between failures
      std::this_thread::sleep_for(200ms);
    }
  }

  /**
   * @brief Update the list of display names before or during a stream.
   * @details This will attempt to keep `current_display_index` pointing at the same display.
   * @param dev_type The encoder device type used for display lookup.
   * @param display_names The list of display names to repopulate.
   * @param current_display_index The current display index or -1 if not yet known.
   */
  void refresh_displays(platf::mem_type_e dev_type, const std::string &preferred_output_name, bool span_desktop, std::vector<std::string> &display_names, int &current_display_index) {
    if (span_desktop) {
      display_names.assign(1, std::string {});
      current_display_index = 0;
      return;
    }

    // It is possible that the output name may be empty even if it wasn't before (device disconnected) or vice-versa
    const auto output_name {preferred_output_name};
    std::string current_display_name;

    // If we have a current display index, let's start with that
    if (current_display_index >= 0 && current_display_index < display_names.size()) {
      current_display_name = display_names.at(current_display_index);
    }

    // Refresh the display names
    auto old_display_names = std::move(display_names);
    display_names = platf::display_names(dev_type);

    // If we now have no displays, let's put the old display array back and fail
    if (display_names.empty() && !old_display_names.empty()) {
      BOOST_LOG(error) << "No displays were found after reenumeration!"sv;
      display_names = std::move(old_display_names);
      return;
    } else if (display_names.empty()) {
      display_names.emplace_back(output_name);
    }

    // We now have a new display name list, so reset the index back to 0
    current_display_index = 0;

    // If we had a name previously, let's try to find it in the new list
    if (!current_display_name.empty()) {
      for (int x = 0; x < display_names.size(); ++x) {
        if (display_names[x] == current_display_name) {
          current_display_index = x;
          return;
        }
      }

      // The old display was removed, so we'll start back at the first display again
      BOOST_LOG(warning) << "Previous active display ["sv << current_display_name << "] is no longer present"sv;
    } else {
      for (int x = 0; x < display_names.size(); ++x) {
        if (display_names[x] == output_name) {
          current_display_index = x;
          return;
        }
      }

      int legacy_index = -1;
      const auto [end, error] = std::from_chars(
        output_name.data(),
        output_name.data() + output_name.size(),
        legacy_index
      );
      if (error == std::errc {} && end == output_name.data() + output_name.size() &&
          legacy_index >= 0 && legacy_index < display_names.size()) {
        BOOST_LOG(info) << "Resolved legacy numeric output ["sv << output_name
                        << "] to stable display ["sv << display_names[legacy_index] << ']';
        current_display_index = legacy_index;
      }
    }
  }

  /**
   * @brief Run the shared display capture thread for asynchronous encoding.
   *
   * @param capture_ctx_queue Capture context queue.
   * @param display_wp Weak pointer holder for the active display.
   * @param reinit_event Signal raised while the display is being reinitialized.
   * @param encoder Selected encoder.
   */
  void captureThread(
    std::shared_ptr<safe::queue_t<capture_ctx_t>> capture_ctx_queue,
    sync_util::sync_t<std::weak_ptr<platf::display_t>> &display_wp,
    safe::signal_t &reinit_event,
    const encoder_t &encoder
  ) {
    std::vector<capture_ctx_t> capture_ctxs;

    auto fg = util::fail_guard([&]() {
      capture_ctx_queue->stop();

      // Stop all sessions listening to this thread
      for (auto &capture_ctx : capture_ctxs) {
        capture_ctx.images->stop();
      }
      for (auto &capture_ctx : capture_ctx_queue->unsafe()) {
        capture_ctx.images->stop();
      }
    });

    auto switch_display_event = mail::man->event<int>(mail::switch_display);
    auto desktop_reattach_event =
      mail::man->event<std::uint64_t>(mail::desktop_reattach);
#ifdef __linux__
    auto attached_generation = plank::session::desktop_generation();
#endif

    // Wait for the initial capture context or a request to stop the queue
    auto initial_capture_ctx = capture_ctx_queue->pop();
    if (!initial_capture_ctx) {
      return;
    }
    capture_ctxs.emplace_back(std::move(*initial_capture_ctx));

    // Get all the monitor names now, rather than at boot, to
    // get the most up-to-date list available monitors
    std::vector<std::string> display_names;
    int display_p = -1;
    refresh_displays(encoder.platform_formats.dev_type, capture_ctxs.front().config.output_name, capture_ctxs.front().config.span_desktop, display_names, display_p);
    auto disp = platf::display(encoder.platform_formats.dev_type, display_names[display_p], capture_ctxs.front().config);
    if (!disp) {
      return;
    }
    display_wp = disp;

    capture_image_pool_t<platf::img_t> images {disp->capture_pool_retention_count()};
    auto pull_free_image_callback = [&](std::shared_ptr<platf::img_t> &img_out) -> bool {
      img_out.reset();
      while (capture_ctx_queue->running()) {
        img_out = images.acquire([&]() { return disp->alloc_img(); });
        if (img_out) {
          img_out->frame_timestamp.reset();
          return true;
        }
        // Existing bounded backpressure and cancellation behavior are unchanged.
        std::this_thread::sleep_for(1ms);
      }
      return false;
    };

    // Capture takes place on this thread
    platf::set_thread_name("video::capture");
    platf::adjust_thread_priority(platf::thread_priority_e::critical);
    while (capture_ctx_queue->running()) {
      bool artificial_reinit = false;

      auto push_captured_image_callback = [&](std::shared_ptr<platf::img_t> &&img, bool frame_captured) -> bool {
        KITTY_WHILE_LOOP(auto capture_ctx = std::begin(capture_ctxs), capture_ctx != std::end(capture_ctxs), {
          if (!capture_ctx->images->running()) {
            capture_ctx = capture_ctxs.erase(capture_ctx);

            continue;
          }

          if (frame_captured) {
            capture_ctx->images->raise(img);
          }

          ++capture_ctx;
        })

        if (capture_ctxs.empty()) {
          return false;
        }

        if (!capture_ctx_queue->running()) {
          return false;
        }

        while (capture_ctx_queue->peek()) {
          capture_ctxs.emplace_back(std::move(*capture_ctx_queue->pop()));
        }

        if (switch_display_event->peek() || desktop_reattach_event->peek()) {
          artificial_reinit = true;
          return false;
        }

        return true;
      };

      // PLANK always transports cursor shape separately. It is never
      // composited into the captured video frame.
      bool capture_cursor = false;
      auto status = disp->capture(push_captured_image_callback, pull_free_image_callback, &capture_cursor);
      if (images.retention() != 0) {
        BOOST_LOG(info) << "Native X11 capture pool: allocations="sv << images.allocation_count
                        << " retired="sv << images.retired_count
                        << " peak_buffers="sv << images.peak_allocated
                        << " retained_limit="sv << images.retention()
                        << " unavailable_polls="sv << images.unavailable_count
                        << " allocation_failures="sv << images.allocation_failures;
      }

#ifdef __linux__
      if ((status == platf::capture_e::error || status == platf::capture_e::reinit) &&
          disp->actual_source == PLANK_VIDEO_NVFBC && disp->desktop_stage == PLANK_STAGE_GREETER &&
          !capture_ctxs.empty() && capture_ctxs.front().config.capture_source == capture_source_e::x11_native10) {
        capture_ctxs.front().config.greeter_nvfbc_failed = true;
        status = platf::capture_e::reinit;
      }
      if (status == platf::capture_e::error &&
          getenv("PLANK_SESSION_CONTROL_FD") != nullptr) {
        const auto deadline = std::chrono::steady_clock::now() + 10s;
        while (capture_ctx_queue->running() &&
               plank::session::desktop_generation() == attached_generation &&
               std::chrono::steady_clock::now() < deadline) {
          std::this_thread::sleep_for(50ms);
        }
        if (plank::session::desktop_generation() != attached_generation) {
          status = platf::capture_e::reinit;
        }
      }
#endif

      if (artificial_reinit && status != platf::capture_e::error) {
        status = platf::capture_e::reinit;

      }

      switch (status) {
        case platf::capture_e::reinit:
          {
            const bool switch_requested = switch_display_event->peek() || desktop_reattach_event->peek();
            while (desktop_reattach_event->peek()) {
              const auto generation = desktop_reattach_event->pop();
              if (generation) {
                BOOST_LOG(info) << "Reinitializing video for desktop generation "sv
                                << *generation;
              }
            }
#ifdef __linux__
            const auto new_generation = plank::session::desktop_generation();
            if (new_generation != attached_generation && !capture_ctxs.empty()) {
              capture_ctxs.front().config.greeter_nvfbc_failed = false;
            }
            attached_generation = new_generation;
#endif
            reinit_event.raise(true);

            // Some classes of images contain references to the display --> display won't delete unless img is deleted
            images.clear();

            // Withdraw the display before waiting. An encoder that already passed
            // the reinit check must not acquire it while its backend is changing.
            display_wp = std::weak_ptr<platf::display_t> {};
            while (disp.use_count() != 1) {
              // Free images that weren't consumed by the encoders. These can reference the display and prevent
              // the ref count from reaching 1. We do this here rather than on the encoder thread to avoid race
              // conditions where the encoding loop might free a good frame after reinitializing if we capture
              // a new frame here before the encoder has finished reinitializing.
              KITTY_WHILE_LOOP(auto capture_ctx = std::begin(capture_ctxs), capture_ctx != std::end(capture_ctxs), {
                if (!capture_ctx->images->running()) {
                  capture_ctx = capture_ctxs.erase(capture_ctx);
                  continue;
                }

                while (capture_ctx->images->try_pop()) {
                }

                ++capture_ctx;
              });

              std::this_thread::sleep_for(20ms);
            }

            if (!artificial_reinit && !switch_requested && !switch_display_event->peek() &&
                !desktop_reattach_event->peek() && disp->activate_prepared_capture()) {
              display_wp = disp;
              images.set_retention(disp->capture_pool_retention_count());
              reinit_event.reset();
              continue;
            }

            while (capture_ctx_queue->running()) {
              if (capture_ctxs.empty()) return;
              // Release the display before reenumerating displays, since some capture backends
              // only support a single display session per device/application.
              disp.reset();

              // Refresh display names since a display removal might have caused the reinitialization
              refresh_displays(encoder.platform_formats.dev_type, capture_ctxs.front().config.output_name, capture_ctxs.front().config.span_desktop, display_names, display_p);

              // Process any pending display switch with the new list of displays
              if (switch_display_event->peek()) {
                display_p = std::clamp(*switch_display_event->pop(), 0, static_cast<int>(display_names.size()) - 1);
              }

              // reset_display() will sleep between retries
              reset_display(disp, encoder.platform_formats.dev_type, display_names[display_p], capture_ctxs.front().config);
              if (disp) {
                break;
              }
            }
            if (!disp) {
              return;
            }

            display_wp = disp;
            images.set_retention(disp->capture_pool_retention_count());

            reinit_event.reset();
            continue;
          }
        case platf::capture_e::error:
        case platf::capture_e::ok:
        case platf::capture_e::timeout:
        case platf::capture_e::interrupted:
          return;
        default:
          BOOST_LOG(error) << "Unrecognized capture status ["sv << std::to_underlying(status) << ']';
          return;
      }
    }
  }

  /**
   * @brief Encode one frame through NVENC and queue the resulting packet.
   *
   * @param frame_nr Monotonic frame index assigned by the video pipeline.
   * @param session Active NVENC encoder session.
   * @param packets Output queue that receives the encoded packet.
   * @param channel_data Platform or protocol state attached to the packet.
   * @param frame_timestamp Capture timestamp associated with the encoded frame.
   * @return 0 when packets are queued; nonzero when NVENC encoding fails.
   */
  int encode_nvenc(int64_t frame_nr, nvenc_encode_session_t &session, safe::mail_raw_t::queue_t<packet_t> &packets, void *channel_data, std::optional<std::chrono::steady_clock::time_point> frame_timestamp) {
    auto encoded_frame = session.encode_frame(frame_nr);
    if (encoded_frame.data.empty()) {
      BOOST_LOG(error) << "NvENC returned empty packet";
      return -1;
    }

    if (frame_nr != encoded_frame.frame_index) {
      BOOST_LOG(error) << "NvENC frame index mismatch " << frame_nr << " " << encoded_frame.frame_index;
    }

    auto packet = std::make_unique<encoded_packet_t>(
      std::move(encoded_frame.data), encoded_frame.frame_index, encoded_frame.idr,
      channel_data, encoded_frame.after_ref_frame_invalidation, frame_timestamp
    );
    packets->raise(std::move(packet));

    return 0;
  }

  /**
   * @brief Create NVENC encode session.
   *
   * @param client_config Client stream configuration negotiated for this session.
   * @param encode_device Encode device.
   * @return Constructed NVENC encode session object.
   */
  std::unique_ptr<nvenc_encode_session_t> make_nvenc_encode_session(const config_t &client_config, std::unique_ptr<platf::nvenc_encode_device_t> encode_device) {
    if (!encode_device->init_encoder(client_config, encode_device->colorspace)) {
      return nullptr;
    }

    return std::make_unique<nvenc_encode_session_t>(std::move(encode_device));
  }

  /**
   * @brief Run one encode loop for a display capture stream.
   *
   * @param frame_nr Frame counter updated as frames are encoded.
   * @param mail Session mail bus.
   * @param images Captured image event source.
   * @param config Video configuration.
   * @param disp Display being encoded.
   * @param encode_device Platform encode device.
   * @param reinit_event Signal raised while the encoder/display is reinitializing.
   * @param channel_data Opaque channel data passed to packets.
   */
  void encode_run(
    int &frame_nr,  // Store progress of the frame number
    safe::mail_t mail,
    img_event_t images,
    config_t &config,
    std::shared_ptr<platf::display_t> disp,
    std::unique_ptr<platf::nvenc_encode_device_t> encode_device,
    safe::signal_t &reinit_event,
    void *channel_data
  ) {
    // CUDA context push/pop are thread-local. Release this session on its owning thread.
    auto session = make_nvenc_encode_session(config, std::move(encode_device));
    if (!session) {
      return;
    }
    integrated_timing_samples_t timing {"nvenc_upload_and_conversion"sv};

    // set max frame time based on client-requested target framerate.
    double minimum_fps_target = (config::video.minimum_fps_target > 0.0) ? config::video.minimum_fps_target : (config.framerate / 2);
    std::chrono::duration<double, std::milli> max_frametime {1000.0 / minimum_fps_target};
    BOOST_LOG(info) << "Minimum FPS target set to ~"sv << minimum_fps_target << "fps ("sv << max_frametime.count() << "ms)"sv;

    auto shutdown_event = mail->event<bool>(mail::shutdown);
    auto packets = mail::man->queue<packet_t>(mail::video_packets);
    auto idr_events = mail->event<bool>(mail::idr);
    auto invalidate_ref_frames_events = mail->event<std::pair<int64_t, int64_t>>(mail::invalidate_ref_frames);
    auto bitrate_events = mail->event<int>(mail::video_bitrate);
    auto applied_events = mail->event<plank::bitrate::applied_target>(mail::video_bitrate_applied);

    {
      // Load a dummy image into the AVFrame to ensure we have something to encode
      // even if we timeout waiting on the first frame. This is a relatively large
      // allocation which can be freed immediately after convert(), so we do this
      // in a separate scope.
      auto dummy_img = disp->alloc_img();
      if (!dummy_img || disp->dummy_img(dummy_img.get()) || session->convert(*dummy_img)) {
        return;
      }
    }

    const auto publish_details = [&] {
      if (config.details_profile < 0) return;
      PlankVideoDetails d {};
      d.source = disp->actual_source;
      d.stage = disp->desktop_stage;
      d.fallback = disp->fallback_reason;
      d.profile = config.details_profile;
      d.width = config.width;
      d.height = config.height;
      d.fps_x100 = config.framerateX100 > 0 ? config.framerateX100 : config.framerate * 100;
      d.full_range = (config.encoderCscMode & 1) != 0;
      d.target_kbps = config.bitrate;
      const auto &tuning = session->applied_tuning();
      d.preset = tuning.preset;
      d.pass = tuning.pass;
      d.lookahead = tuning.lookahead;
      d.b_frames = tuning.b_frames;
      d.vbv_bits = tuning.vbv_bits;
      mail->event<PlankVideoDetails>(mail::video_details)->raise(d);
    };
    publish_details();

    while (true) {
      bool requested_idr_frame = false;

      if (auto requested = bitrate_events->try_pop()) {
        if (*requested != config.bitrate && session->reconfigure_bitrate(*requested)) {
          BOOST_LOG(info) << "NVENC live bitrate "sv << config.bitrate << " -> "sv << *requested
                          << " Kbps at frame "sv << frame_nr;
          config.bitrate = *requested;
          publish_details();
        }
        applied_events->raise(plank::bitrate::applied_target {*requested, config.bitrate});
      }

      while (invalidate_ref_frames_events->peek()) {
        if (auto frames = invalidate_ref_frames_events->pop(0ms)) {
          session->invalidate_ref_frames(frames->first, frames->second);
        }
      }

      if (idr_events->peek()) {
        requested_idr_frame = true;
        idr_events->pop();
      }

      if (requested_idr_frame) {
        session->request_idr_frame();
      }

      std::optional<std::chrono::steady_clock::time_point> frame_timestamp;

      // Encode at a minimum FPS to avoid image quality issues with static content
      if (!requested_idr_frame || images->peek()) {
        if (auto img = images->pop(max_frametime)) {
          frame_timestamp = img->frame_timestamp;
          const auto conversion_start = std::chrono::steady_clock::now();
          if (frame_timestamp) {
            timing.display_to_convert_start_us.push_back(
              std::chrono::duration<double, std::micro>(conversion_start - *frame_timestamp).count()
            );
          }
          if (session->convert(*img)) {
            BOOST_LOG(error) << "Could not convert image"sv;
            return;
          }
          if (frame_timestamp) {
            timing.conversion_us.push_back(
              std::chrono::duration<double, std::micro>(std::chrono::steady_clock::now() - conversion_start).count()
            );
          }
        } else if (!images->running()) {
          break;
        }
      }

      // Break out of the encoding loop if any of the following are true:
      // a) The stream is ending
      // b) Sunshine is quitting
      // c) The capture side is waiting to reinit and we've encoded at least one frame
      //
      // If we have to reinit before we have received any captured frames, we will encode
      // the blank dummy frame just to let Moonlight know that we're alive.
      //
      // Ensure that this check occurs as close as possible to the encode call to prevent packets
      // in flight after encoder teardown.
      if (shutdown_event->peek() || !images->running() || (reinit_event.peek() && frame_nr > 1)) {
        break;
      }

      const auto encode_start = std::chrono::steady_clock::now();
      if (encode_nvenc(frame_nr++, *session, packets, channel_data, frame_timestamp)) {
        BOOST_LOG(error) << "Could not encode video packet"sv;
        return;
      }
      const auto packet_ready = std::chrono::steady_clock::now();
      if (frame_timestamp) {
        timing.encode_and_packetize_us.push_back(
          std::chrono::duration<double, std::micro>(packet_ready - encode_start).count()
        );
        timing.display_to_packet_ready_us.push_back(
          std::chrono::duration<double, std::micro>(packet_ready - *frame_timestamp).count()
        );
        if (timing.last_packet_ready) {
          timing.packet_ready_cadence_us.push_back(
            std::chrono::duration<double, std::micro>(packet_ready - *timing.last_packet_ready).count()
          );
        }
        timing.last_packet_ready = packet_ready;
      }

      session->request_normal_frame();

      // While streaming check to see if the mouse is present and enable Mouse Keys to force the cursor to appear
      // This is useful for KVM switch scenarios where mouse may disappear during streaming
      platf::enable_mouse_keys();
    }
  }

  /**
   * @brief Create a port object or message.
   *
   * @param display Display object or identifier associated with the operation.
   * @param config Configuration values to apply.
   * @return Constructed port object.
   */
  input::touch_port_t make_port(platf::display_t *display, const config_t &config) {
    float wd = display->width;
    float hd = display->height;

    float wt = config.width;
    float ht = config.height;

    auto scalar = std::fminf(wt / wd, ht / hd);

    // we initialize scalar_tpcoords and logical dimensions to default values in case they are not set (non-KMS)
    float scalar_tpcoords = 1.0f;
    int display_env_logical_width = 0;
    int display_env_logical_height = 0;
    if (display->logical_width > 0 && display->logical_height > 0 && display->env_logical_width > 0 && display->env_logical_height > 0) {
      float lwd = display->logical_width;
      float lhd = display->logical_height;
      scalar_tpcoords = std::fminf(wd / lwd, hd / lhd);
      display_env_logical_width = display->env_logical_width;
      display_env_logical_height = display->env_logical_height;
    }

    auto w2 = scalar * wd;
    auto h2 = scalar * hd;

    auto offsetX = (config.width - w2) * 0.5f;
    auto offsetY = (config.height - h2) * 0.5f;

    return input::touch_port_t {
      {
        display->offset_x,
        display->offset_y,
        config.width,
        config.height,
      },
      display->env_width,
      display->env_height,
      offsetX,
      offsetY,
      1.0f / scalar,
      scalar_tpcoords,
      display_env_logical_width,
      display_env_logical_height
    };
  }

  /**
   * @brief Create encode device.
   *
   * @param disp Display connection or display handle.
   * @param encoder Encoder configuration or encoder instance.
   * @param config Configuration values to apply.
   * @return Constructed encode device object.
   */
  std::unique_ptr<platf::nvenc_encode_device_t> make_encode_device(platf::display_t &disp, const encoder_t &encoder, const config_t &config) {
    std::unique_ptr<platf::nvenc_encode_device_t> result;

    auto colorspace = colorspace_from_client_config(config);

    platf::pix_fmt_e pix_fmt;
    if (config.chromaSamplingType == 1) {
      // YUV 4:4:4
      if (!(encoder.flags & YUV444_SUPPORT)) {
        // Encoder can't support YUV 4:4:4 regardless of hardware capabilities
        return {};
      }
      pix_fmt = (colorspace.bit_depth == 10) ?
                  encoder.platform_formats.pix_fmt_yuv444_10bit :
                  encoder.platform_formats.pix_fmt_yuv444_8bit;
    } else if (config.chromaSamplingType == 2) {
      return {};
    } else {
      // YUV 4:2:0
      pix_fmt = (colorspace.bit_depth == 10) ?
                  encoder.platform_formats.pix_fmt_10bit :
                  encoder.platform_formats.pix_fmt_8bit;
    }

    {
      auto encoder_name = encoder.codec_from_config(config).name;

      BOOST_LOG(info) << "Creating encoder " << logging::bracket(encoder_name);

      const bool native_x11_10bit =
        disp.actual_source == PLANK_VIDEO_MUTTER || disp.actual_source == PLANK_VIDEO_XSHM;
      auto color_coding = colorspace.colorspace == colorspace_e::rec601                                    ? "SDR (Rec. 601)" :
                          colorspace.colorspace == colorspace_e::rec709                                    ? "SDR (Rec. 709)" :
                          colorspace.colorspace == colorspace_e::bt2020sdr                                 ? "SDR (Rec. 2020)" :
                          colorspace.colorspace == colorspace_e::identity_gbr && colorspace.bit_depth == 8 ? "SDR (identity GBR, 8-bit source)" :
                          colorspace.colorspace == colorspace_e::identity_gbr && native_x11_10bit          ? "SDR (identity GBR, native 10-bit source)" :
                          colorspace.colorspace == colorspace_e::identity_gbr                              ? "SDR (identity GBR, 8-bit source/up-converted)" :
                                                                                                             "unknown";

      BOOST_LOG(info) << "Color coding: " << color_coding;
      BOOST_LOG(info) << "Color depth: " << colorspace.bit_depth << "-bit";
      BOOST_LOG(info) << "Color range: " << (colorspace.full_range ? "PC" : "TV");
    }

    result = disp.make_nvenc_encode_device(pix_fmt);
    if (result) {
      result->colorspace = colorspace;
    }

    return result;
  }

  /**
   * @brief Capture and encode video using the asynchronous capture thread.
   *
   * @param mail Session mail bus.
   * @param config Video configuration.
   * @param channel_data Opaque channel data passed to packets.
   */
  void capture_async(
    safe::mail_t mail,
    config_t &config,
    void *channel_data
  ) {
    auto shutdown_event = mail->event<bool>(mail::shutdown);

    auto images = std::make_shared<img_event_t::element_type>();
    auto lg = util::fail_guard([&]() {
      images->stop();
      shutdown_event->raise(true);
    });

    auto ref = capture_thread_async.ref();
    if (!ref) {
      return;
    }

    ref->capture_ctx_queue->raise(capture_ctx_t {images, config});

    if (!ref->capture_ctx_queue->running()) {
      return;
    }

    int frame_nr = 1;

    auto touch_port_event = mail->event<input::touch_port_t>(mail::touch_port);

    // Encoding takes place on this thread
    platf::adjust_thread_priority(platf::thread_priority_e::high);

    while (!shutdown_event->peek() && images->running()) {
      // Wait for the main capture event when the display is being reinitialized
      if (ref->reinit_event.peek()) {
        std::this_thread::sleep_for(20ms);
        continue;
      }
      // Wait for the display to be ready
      std::shared_ptr<platf::display_t> display;
      {
        auto lg = ref->display_wp.lock();
        if (ref->display_wp->expired()) {
          continue;
        }

        display = ref->display_wp->lock();
      }

      auto &encoder = *ref->encoder_p;

      auto encode_device = make_encode_device(*display, encoder, config);
      if (!encode_device) {
        return;
      }

      // absolute mouse coordinates require that the dimensions of the screen are known
      touch_port_event->raise(make_port(display.get(), config));

      encode_run(
        frame_nr,
        mail,
        images,
        config,
        display,
        std::move(encode_device),
        ref->reinit_event,
        channel_data
      );
    }
  }

  /**
   * @brief Capture and encode video for a streaming session.
   *
   * @param mail Session mail bus.
   * @param config Video configuration.
   * @param channel_data Opaque channel data passed to packets.
   */
  void capture(
    safe::mail_t mail,
    config_t config,
    void *channel_data
  ) {
    auto idr_events = mail->event<bool>(mail::idr);

    idr_events->raise(true);
    if (!select_encoder_backend_for_session(config.encoder_backend)) {
      BOOST_LOG(error) << "Unable to activate requested PLANK encoder backend ["sv
                       << config.encoder_backend << ']';
      mail->event<bool>(mail::shutdown)->raise(true);
      return;
    }
    capture_async(std::move(mail), config, channel_data);
  }

  std::vector<platf::display_info_t> output_topology() {
    if (!chosen_encoder) {
      return {};
    }
    return platf::display_infos(chosen_encoder->platform_formats.dev_type);
  }

  std::string output_topology_generation(const std::vector<platf::display_info_t> &outputs) {
    auto canonical = outputs;
    std::ranges::sort(canonical, {}, &platf::display_info_t::id);
    std::string fingerprint;
    for (const auto &output : canonical) {
      fingerprint += std::format("{}:{}:{}:{}:{}:{}:{}:{};", output.id, output.x, output.y, output.width, output.height, output.rotation, output.refresh_millihz, output.primary);
    }
    // std::hash is not required to be stable across implementations or builds.
    // Use a fixed FNV-1a fingerprint so a generation remains reproducible.
    std::uint64_t hash = 14695981039346656037ULL;
    for (const auto byte : fingerprint) {
      hash ^= static_cast<unsigned char>(byte);
      hash *= 1099511628211ULL;
    }
    return std::format("x11:{:016x}", hash);
  }

  std::optional<std::string> resolve_output_capture_name(
    const std::vector<platf::display_info_t> &outputs,
    std::string_view output_id
  ) {
    const auto output = std::find_if(outputs.begin(), outputs.end(), [output_id](const auto &candidate) {
      return candidate.id == output_id;
    });
    if (output == outputs.end()) {
      return std::nullopt;
    }
    return output->capture_name;
  }

  /**
   * @brief Enumerates supported validate flag options.
   */
  enum validate_flag_e {
    VUI_PARAMS = 0x01,  ///< VUI parameters
  };

  /**
   * @brief Validate config before it is used.
   *
   * @param disp Display connection or display handle.
   * @param encoder Encoder configuration or encoder instance.
   * @param config Configuration values to apply.
   * @return 0 when the selected encoder/device accepts the configuration; nonzero otherwise.
   */
  int validate_config(std::shared_ptr<platf::display_t> disp, const encoder_t &encoder, const config_t &config) {
    auto encode_device = make_encode_device(*disp, encoder, config);
    if (!encode_device) {
      return -1;
    }

    auto session = make_nvenc_encode_session(config, std::move(encode_device));
    if (!session) {
      return -1;
    }

    {
      // Image buffers are large, so we use a separate scope to free it immediately after convert()
      auto img = disp->alloc_img();
      if (!img || disp->dummy_img(img.get()) || session->convert(*img)) {
        return -1;
      }
    }

    session->request_idr_frame();

    auto packets = mail::man->queue<packet_t>(mail::video_packets);
    while (!packets->peek()) {
      if (encode_nvenc(1, *session, packets, nullptr, {})) {
        return -1;
      }
    }

    auto packet = packets->pop();
    if (!packet->idr) {
      BOOST_LOG(error) << "First packet type is not an IDR frame"sv;

      return -1;
    }

    return cbs::validate_sps(packet->data.data(), packet->data.size(),
                             config.videoFormat ? AV_CODEC_ID_HEVC : AV_CODEC_ID_H264) ? VUI_PARAMS : 0;
  }

  /**
   * @brief Validate encoder before it is used.
   */
  bool validate_encoder(encoder_t &encoder, bool expect_failure, bool test_hevc) {
    const std::string output_name;
    std::shared_ptr<platf::display_t> disp;

    BOOST_LOG(info) << "Trying encoder ["sv << encoder.name << ']';
    auto fg = util::fail_guard([&]() {
      encoder.h264.capabilities.reset();
      encoder.hevc.capabilities.reset();
      BOOST_LOG(info) << "Encoder ["sv << encoder.name << "] failed"sv;
    });

    encoder.h264.capabilities.reset();
    encoder.hevc.capabilities.reset();

    // First, test encoder viability
    config_t config_max_ref_frames {"", 1920, 1080, 60, 6000, 1000, 1, 1, 1, 0, 0, 0};
    config_t config_autoselect {"", 1920, 1080, 60, 6000, 1000, 1, 0, 1, 0, 0, 0};
#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
    if (encoder.platform_formats.dev_type == platf::mem_type_e::cuda) {
      config_max_ref_frames.capture_source = capture_source_e::nvfbc_8bit;
      config_autoselect.capture_source = capture_source_e::nvfbc_8bit;
    }

#endif

    // If the encoder isn't supported at all (not even H.264), bail early
    reset_display(disp, encoder.platform_formats.dev_type, output_name, config_autoselect);
    if (!disp) {
      return false;
    }
    if (!disp->is_codec_supported(encoder.h264.name, config_autoselect)) {
      BOOST_LOG(info) << "Encoder ["sv << encoder.name << "] is not supported on this GPU"sv;
      return false;
    }

    // If we're expecting failure, use the autoselect ref config first since that will always succeed
    // if the encoder is available.
    auto max_ref_frames_h264 = expect_failure ? -1 : validate_config(disp, encoder, config_max_ref_frames);
    auto autoselect_h264 = max_ref_frames_h264 >= 0 ? max_ref_frames_h264 : validate_config(disp, encoder, config_autoselect);
    if (autoselect_h264 < 0) {
      return false;
    } else if (expect_failure) {
      // We expected failure, but actually succeeded. Do the max_ref_frames probe we skipped.
      max_ref_frames_h264 = validate_config(disp, encoder, config_max_ref_frames);
    }

    std::vector<std::pair<validate_flag_e, encoder_t::flag_e>> packet_deficiencies {
      {VUI_PARAMS, encoder_t::VUI_PARAMETERS},
    };

    for (auto [validate_flag, encoder_flag] : packet_deficiencies) {
      encoder.h264[encoder_flag] = (max_ref_frames_h264 & validate_flag && autoselect_h264 & validate_flag);
    }

    encoder.h264[encoder_t::REF_FRAMES_RESTRICT] = max_ref_frames_h264 >= 0;
    encoder.h264[encoder_t::PASSED] = true;

    if (test_hevc) {
      config_max_ref_frames.videoFormat = 1;
      config_autoselect.videoFormat = 1;

      if (disp->is_codec_supported(encoder.hevc.name, config_autoselect)) {
        auto max_ref_frames_hevc = validate_config(disp, encoder, config_max_ref_frames);

        // If H.264 succeeded with max ref frames specified, assume that we can count on
        // HEVC to also succeed with max ref frames specified if HEVC is supported.
        auto autoselect_hevc = (max_ref_frames_hevc >= 0 || max_ref_frames_h264 >= 0) ?
                                 max_ref_frames_hevc :
                                 validate_config(disp, encoder, config_autoselect);

        for (auto [validate_flag, encoder_flag] : packet_deficiencies) {
          encoder.hevc[encoder_flag] = (max_ref_frames_hevc & validate_flag && autoselect_hevc & validate_flag);
        }

        encoder.hevc[encoder_t::REF_FRAMES_RESTRICT] = max_ref_frames_hevc >= 0;
        encoder.hevc[encoder_t::PASSED] = max_ref_frames_hevc >= 0 || autoselect_hevc >= 0;
      } else {
        BOOST_LOG(info) << "Encoder ["sv << encoder.hevc.name << "] is not supported on this GPU"sv;
        encoder.hevc.capabilities.reset();
      }
    } else {
      // Clear all cap bits for HEVC if we didn't probe it
      encoder.hevc.capabilities.reset();
    }

    // Test ten-bit and YUV444 support
    {
      auto test_yuv444 = [&](auto &flag_map, auto video_format) {
        // Reject ineligible probes before opening another capture context.
        // Supported profiles still require their real test encode below.
        if (!flag_map[encoder_t::PASSED]) {
          return;
        }
        if (!(encoder.flags & YUV444_SUPPORT)) {
          flag_map[encoder_t::YUV444] = false;
          return;
        }
        config_t config = {"", 1920, 1080, 60, 6000, 1000, 1, 0, 1, video_format, 0, 1};
        if (video_format == 0) {
          config.encoderCscMode = (COLORSPACE_IDENTITY_GBR << 1) | 1;
        }

        reset_display(disp, encoder.platform_formats.dev_type, output_name, config);
        if (!disp) {
          return;
        }

        auto encoder_codec_name = encoder.codec_from_config(config).name;

        if (disp->is_codec_supported(encoder_codec_name, config) && validate_config(disp, encoder, config) >= 0) {
          flag_map[encoder_t::YUV444] = true;
        } else {
          flag_map[encoder_t::YUV444] = false;
        }
      };

      auto test_yuv420_10bit = [&](auto &flag_map, auto video_format) {
        if (!flag_map[encoder_t::PASSED]) {
          return;
        }
        const config_t config = {"", 1920, 1080, 60, 6000, 1000, 1, 0, 3, video_format, 1, 0};

        reset_display(disp, encoder.platform_formats.dev_type, output_name, config);
        if (!disp) {
          return;
        }

        auto encoder_codec_name = encoder.codec_from_config(config).name;

        if (disp->is_codec_supported(encoder_codec_name, config) && validate_config(disp, encoder, config) >= 0) {
          flag_map[encoder_t::TEN_BIT] = true;
        } else {
          flag_map[encoder_t::TEN_BIT] = false;
        }
      };

      auto test_yuv444_10bit = [&](auto &flag_map, auto video_format) {
        if (!flag_map[encoder_t::PASSED]) {
          return;
        }
        if (!(encoder.flags & YUV444_SUPPORT)) {
          flag_map[encoder_t::TEN_BIT_YUV444] = false;
          return;
        }
        config_t config = {"", 1920, 1080, 60, 6000, 1000, 1, 0, 3, video_format, 1, 1};
        if (video_format == 0) {
          config.encoderCscMode = (COLORSPACE_IDENTITY_GBR << 1) | 1;
        }

        reset_display(disp, encoder.platform_formats.dev_type, output_name, config);
        if (!disp) {
          return;
        }

        auto encoder_codec_name = encoder.codec_from_config(config).name;

        if (disp->is_codec_supported(encoder_codec_name, config) && validate_config(disp, encoder, config) >= 0) {
          flag_map[encoder_t::TEN_BIT_YUV444] = true;
        } else {
          flag_map[encoder_t::TEN_BIT_YUV444] = false;
        }
      };

      test_yuv444(encoder.h264, 0);
      test_yuv444(encoder.hevc, 1);
      test_yuv420_10bit(encoder.hevc, 1);
      test_yuv444_10bit(encoder.hevc, 1);
    }


    if (!encoder.h264[encoder_t::VUI_PARAMETERS]) {
      BOOST_LOG(warning) << encoder.name << ": h264 missing sps->vui parameters"sv;
    }
    if (encoder.hevc[encoder_t::PASSED] && !encoder.hevc[encoder_t::VUI_PARAMETERS]) {
      BOOST_LOG(warning) << encoder.name << ": hevc missing sps->vui parameters"sv;
    }

    fg.disable();
    return true;
  }

#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
  /** @brief Qualify Native X11's HEVC 10-bit identity path when NvFBC cannot supply a test frame. */
  static bool qualify_native10_encoder(encoder_t &encoder) {
    encoder.h264.capabilities.reset();
    encoder.hevc.capabilities.reset();
    if (!platf::plank_capture_source_available("x11-native10"sv)) {
      return false;
    }

    config_t config {"", 1920, 1080, 60, 6000, 1000, 1, 0, (COLORSPACE_IDENTITY_GBR << 1) | 1, 1, 1, 1};
    config.capture_source = capture_source_e::x11_native10;
    config.encoder_backend = "nvenc-direct";
    std::shared_ptr<platf::display_t> display;
    reset_display(display, encoder.platform_formats.dev_type, {}, config);
    if (!display || !display->is_codec_supported(encoder.hevc.name, config)) {
      return false;
    }
    const auto flags = validate_config(display, encoder, config);
    if (flags < 0 || !(flags & VUI_PARAMS)) {
      return false;
    }
    encoder.hevc[encoder_t::PASSED] = true;
    encoder.hevc[encoder_t::TEN_BIT_YUV444] = true;
    encoder.hevc[encoder_t::VUI_PARAMETERS] = true;
    return true;
  }
#endif

  int probe_encoders() {
    // Keep the successful probe until the platform requests re-enumeration.
    if (chosen_encoder && !platf::needs_encoder_reenumeration()) {
      return 0;
    }

    // Restart encoder selection
    chosen_encoder = nullptr;
    last_encoder_probe_supported_ref_frames_invalidation = false;

    BOOST_LOG(info) << "Probing NVIDIA NVENC capture and encoding modes"sv;

#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
    nvfbc_qualified = platf::plank_capture_source_available("nvfbc"sv) &&
                      validate_encoder(nvenc_direct, false, true) &&
                      encoder_backend_available("nvenc-direct"sv);
    if (!nvfbc_qualified && !qualify_native10_encoder(nvenc_direct)) {
      BOOST_LOG(error) << "No usable NVIDIA NVENC encoder or capture display was found"sv;
      return -1;
    }
    chosen_encoder = &nvenc_direct;
#else
    BOOST_LOG(fatal) << "The PLANK Linux Host requires its CUDA-enabled product backends."sv;
    return -1;
#endif

    auto &encoder = *chosen_encoder;

    last_encoder_probe_supported_ref_frames_invalidation = (encoder.flags & REF_FRAMES_INVALIDATION);
    BOOST_LOG(debug) << "------  h264 ------"sv;
    for (int x = 0; x < encoder_t::MAX_FLAGS; ++x) {
      auto flag = static_cast<encoder_t::flag_e>(x);
      BOOST_LOG(debug) << encoder_t::from_flag(flag) << (encoder.h264[flag] ? ": supported"sv : ": unsupported"sv);
    }
    BOOST_LOG(debug) << "-------------------"sv;
    if (encoder.h264[encoder_t::PASSED]) {
      BOOST_LOG(info) << "Found H.264 encoder: "sv << encoder.h264.name << " ["sv << encoder.name << ']';
    }

    if (encoder.hevc[encoder_t::PASSED]) {
      BOOST_LOG(debug) << "------  hevc ------"sv;
      for (int x = 0; x < encoder_t::MAX_FLAGS; ++x) {
        auto flag = static_cast<encoder_t::flag_e>(x);
        BOOST_LOG(debug) << encoder_t::from_flag(flag) << (encoder.hevc[flag] ? ": supported"sv : ": unsupported"sv);
      }
      BOOST_LOG(debug) << "-------------------"sv;

      BOOST_LOG(info) << "Found HEVC encoder: "sv << encoder.hevc.name << " ["sv << encoder.name << ']';
    }

#if defined(__linux__) && defined(SUNSHINE_BUILD_CUDA)
    BOOST_LOG(info) << "PLANK nvenc-direct modes: h264-444-8="sv
                    << nvenc_direct_supports_h264_444_8bit()
                    << " hevc-444-8="sv << nvenc_direct_supports_hevc_444_8bit()
                    << " hevc-444-10="sv << nvenc_direct_supports_hevc_444_10bit();
#endif

    return 0;
  }

  /**
   * @brief Start capture async.
   */
  int start_capture_async(capture_thread_async_ctx_t &capture_thread_ctx) {
    capture_thread_ctx.encoder_p = chosen_encoder;
    capture_thread_ctx.reinit_event.reset();

    capture_thread_ctx.capture_ctx_queue = std::make_shared<safe::queue_t<capture_ctx_t>>(30);

    capture_thread_ctx.capture_thread = std::jthread {
      captureThread,
      capture_thread_ctx.capture_ctx_queue,
      std::ref(capture_thread_ctx.display_wp),
      std::ref(capture_thread_ctx.reinit_event),
      std::ref(*capture_thread_ctx.encoder_p)
    };

    return 0;
  }

  /**
   * @brief Stop capture async processing.
   */
  void end_capture_async(capture_thread_async_ctx_t &capture_thread_ctx) {
    capture_thread_ctx.capture_ctx_queue->stop();

    capture_thread_ctx.capture_thread.join();
  }

}  // namespace video
