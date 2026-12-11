/** @file Capture selection for an exact Native X11 bookmark at sign-in. */
#pragma once

namespace platf::native10 {
  /** @brief An older Client expects a 10-bit source at every stage. */
  constexpr bool prefer_greeter_nvfbc(bool native_bookmark, bool reports_source, bool confirmed_greeter, bool cuda) {
    return native_bookmark && reports_source && confirmed_greeter && cuda;
  }
}
