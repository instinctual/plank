/**
 * @file src/session/video_request_status.h
 * @brief PLANK session status envelopes shared by the Linux Host's video endpoints.
 */
#pragma once

#include <boost/property_tree/ptree.hpp>
#include <boost/property_tree/xml_parser.hpp>
#include <sstream>
#include <string>

namespace nvhttp {
  /** @brief A result that existing Clients can read from JSON or XML session endpoints. */
  struct session_error_t {
    unsigned int code;  ///< Application status carried in the session envelope.
    const char *message;  ///< Text displayed by the Client.

    /** @brief Serialize the application's status in the standard session response envelope. */
    std::string xml(const std::string &path) const {
      boost::property_tree::ptree tree;
      tree.put("root.<xmlattr>.status_code", code);
      tree.put("root.<xmlattr>.query", path);
      tree.put("root.<xmlattr>.status_message", message);
      std::ostringstream data;
      boost::property_tree::write_xml(data, tree);
      return data.str();
    }
  };

  inline constexpr session_error_t authentication_required {401, "Operating-system authentication required."};
  inline constexpr session_error_t video_initializing {503, "Host video is initializing. Please try again shortly."};
  inline constexpr session_error_t display_unavailable {503, "The Host display is unavailable. Please try again shortly."};

  /** @brief Return an error to send before dispatch, or nullptr to admit the authenticated request. */
  inline const session_error_t *video_request_error(bool authenticated, bool video_ready) {
    if (!authenticated) {
      return &authentication_required;
    }
    return video_ready ? nullptr : &video_initializing;
  }
}  // namespace nvhttp
