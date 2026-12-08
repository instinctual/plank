/* Exercise the shared C/Objective-C catalog, also compiled as C++. */
#include "plank_encoding_profiles.h"
#include <assert.h>
#include <limits.h>
#include <stdio.h>

int main(void) {
    assert(PLANK_ENCODING_COUNT == 9);
    assert(!plank_encoding_profile(-1) && !plank_encoding_profile(INT_MAX));
    assert(!plank_encoding_profile_named(NULL, 0) && !plank_encoding_profile_named("hevc-8-420", 10));
    const char embeddedNul[] = "hevc-10-444-videotoolbox\0extra";
    assert(!plank_encoding_profile_named(embeddedNul, sizeof(embeddedNul) - 1));
    assert(!plank_capture_name(-1) && !plank_capture_name(PLANK_SOURCE_COUNT));
    const char *retired_modes[] = {
        "h264-10-444-software", "h264-8-422-software", "h264-8-444-software", "h264-10-422-software"
    };
    for (size_t i = 0; i < sizeof(retired_modes) / sizeof(retired_modes[0]); ++i)
        assert(!plank_encoding_profile_named(retired_modes[i], strlen(retired_modes[i])));
    const int formats[] = {0x8, 0x2, 0x4, 0x10, 0x4, 0x400, 0x800, 0x200, 0x800};
    const int captures[] = {3, 1, 1, 1, 1, 1, 3, 4, 4};
    for (int id = 0; id < PLANK_ENCODING_COUNT; ++id) {
        const PlankEncodingProfile* p = plank_encoding_profile(id);
        if (id < 4) {
            assert(!p && plank_encoding_profile_retired(id));
            continue;
        }
        assert(p && !plank_encoding_profile_retired(id));
        size_t length = strlen(p->mode);
        assert(p->id == id && plank_encoding_profile_named(p->mode, length) == p);
        assert(!plank_encoding_profile_named(p->mode, length - 1));
        assert(!plank_encoding_profile_named(p->mode, length + 1));
        char unterminated[64];
        assert(length < sizeof(unterminated));
        memcpy(unterminated, p->mode, length);
        memset(unterminated + length, 'x', sizeof(unterminated) - length);
        assert(plank_encoding_profile_named(unterminated, length) == p);
        assert(!plank_encoding_profile_named(unterminated, length + 1));
        assert(p->video_format == formats[id]);
        for (int source = -1; source <= PLANK_SOURCE_COUNT; ++source)
            assert(!!plank_encoding_supports_capture(p, source) ==
                (source >= 0 && source < PLANK_SOURCE_COUNT && (captures[id] & (1 << source)) != 0));
        assert(!plank_encoding_explicit_dimensions(p, 0, 2160));
        assert(plank_encoding_explicit_dimensions(p, 3840, 2160));
        assert(plank_encoding_explicit_dimensions(p, 5120, 2160) == (id != 4));
        if (p->encoder == PLANK_ENCODER_APPLE) {
            assert(!p->rgb_identity && p->bit_depth == 10 && !strcmp(p->matrix, "bt709"));
            assert(!plank_encoding_explicit_dimensions(p, 1919, 1080));
        } else if (!strcmp(p->chroma, "4:4:4")) {
            assert(p->rgb_identity && !strcmp(p->matrix, "identity"));
        }
    }
    puts("encoding catalog: stable IDs/tuples, exact format, capture masks, dimensions and color policy pass");
}
