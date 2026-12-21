// SPDX-License-Identifier: GPL-3.0-or-later
#import "fixed-capture.h"
#include "../../../../protocol/plank-transport/include/plank_encoding_profiles.h"
#include <math.h>
#include <stdatomic.h>
#include <time.h>

// One process-lifetime observer; no object pointer can outlive its owner and
// no object-specific callback or polling thread is needed. The low bit denotes
// reconfiguration in progress; other bits identify each event.
static atomic_uint_fast64_t displayRevision = 0;
static BOOL displayObservationAvailable;
// Notifications invalidate immediately. A bounded refresh also catches a
// missing notification; reads never extend the lifetime of cached geometry.
static const uint64_t snapshotLifetimeNs = 20 * NSEC_PER_MSEC;
static void displayChanged(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *context) {
    (void)display; (void)context;
    uint64_t previous = atomic_load(&displayRevision);
    uint64_t next;
    do {
        next = ((previous + 2) & ~UINT64_C(1)) |
            ((flags & kCGDisplayBeginConfigurationFlag) ? 1 : 0);
    } while (!atomic_compare_exchange_weak(&displayRevision, &previous, next));
}

typedef struct {
    int32_t mode;
    CGSize pixels;
    CGRect bounds;
} DisplayGeometry;

static BOOL readGeometry(CGDirectDisplayID display, DisplayGeometry *geometry) {
    if (!display || !CGDisplayIsActive(display)) return NO;
    CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display);
    if (!mode) return NO;
    geometry->mode = CGDisplayModeGetIODisplayModeID(mode);
    geometry->pixels = CGSizeMake(CGDisplayModeGetPixelWidth(mode), CGDisplayModeGetPixelHeight(mode));
    CGDisplayModeRelease(mode);
    geometry->bounds = CGDisplayBounds(display);
    return YES;
}

static BOOL matchesGeometry(CGDirectDisplayID display, DisplayGeometry original) {
    DisplayGeometry current;
    return readGeometry(display, &current) && current.mode == original.mode &&
        CGSizeEqualToSize(current.pixels, original.pixels) && CGRectEqualToRect(current.bounds, original.bounds);
}

// Fit the entire login display. Use an even size for both 4:2:0 and 4:4:4
// and give the input mapper exactly the same integer pixel rectangle.
static CGRect loginContentRect(CGSize pixels, CGSize canvas) {
    double scale = fmin(canvas.width / pixels.width, canvas.height / pixels.height);
    double width = fmax(2, 2 * round(pixels.width * scale / 2));
    double height = fmax(2, 2 * round(pixels.height * scale / 2));
    return CGRectMake((canvas.width - width) / 2, (canvas.height - height) / 2, width, height);
}

NSDictionary *PLANKMacEncodingProfile(NSString *mode) {
    if (![mode isKindOfClass:NSString.class]) return nil;
    const PlankEncodingProfile *profile = plank_encoding_profile_named(mode.UTF8String,
        [mode lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
    if (!profile || profile->encoder != PLANK_ENCODER_APPLE) return nil;
    return @{@"capture_source": @"screencapturekit", @"encoder_backend": @(profile->backend),
        @"encoding_mode": @(profile->mode), @"codec": @(profile->codec), @"profile": @(profile->profile),
        @"bit_depth": @(profile->bit_depth), @"chroma": @(profile->chroma), @"range": @"full",
        @"matrix": @(profile->matrix), @"primaries": @"bt709", @"transfer": @"srgb", @"rgb_identity": @((BOOL)profile->rgb_identity)};
}

NSDictionary *PLANKMacFixedCaptureDescription(NSString *generation, NSString *identifier,
        size_t width, size_t height, CGRect bounds, NSString *encodingMode) {
    NSDictionary *profile = PLANKMacEncodingProfile(encodingMode);
    NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:generation];
    if (!profile || !uuid || ![uuid.UUIDString.lowercaseString isEqual:generation] ||
        [generation isEqual:@"00000000-0000-0000-0000-000000000000"] ||
        !identifier.length || identifier.length > 128 || width < 2 || height < 2 ||
        width > 8192 || height > 8192 || width % 2 || height % 2 ||
        !isfinite(bounds.origin.x) || !isfinite(bounds.origin.y) ||
        !isfinite(bounds.size.width) || !isfinite(bounds.size.height) ||
        fabs(bounds.origin.x) > 65536 || fabs(bounds.origin.y) > 65536 ||
        bounds.size.width <= 0 || bounds.size.height <= 0 ||
        bounds.size.width > 65536 || bounds.size.height > 65536) return nil;
    return @{@"schema_version": @13, @"feature_flags": @7897201, @"generation": generation,
        @"capture": @{@"id": identifier, @"width": @(width), @"height": @(height),
            @"logical_bounds": @{@"x": @(bounds.origin.x), @"y": @(bounds.origin.y),
                @"width": @(bounds.size.width), @"height": @(bounds.size.height)},
            @"encoding_profile": profile}};
}

@implementation PLANKMacFixedCapture {
    NSDictionary *_previous;
    NSDictionary *_cached;
    uint64_t _cachedRevision, _cachedAt;
    CGDirectDisplayID _selectedDisplay;
    NSString *_encodingMode;
    NSString *_generation;
    NSString *_unavailableReason;
    BOOL _signIn;
    PLANKMacSignInSource _signInSource;
}
- (NSDictionary *)unavailable:(NSString *)reason {
    if (![_unavailableReason isEqual:reason]) NSLog(@"PLANK capture geometry unavailable: %@", reason);
    _unavailableReason = reason; _previous = nil; _generation = nil; _cached = nil;
    return nil;
}
- (instancetype)init {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        displayObservationAvailable = CGDisplayRegisterReconfigurationCallback(displayChanged, NULL) == kCGErrorSuccess;
    });
    if (!displayObservationAvailable) return nil;
    self = [super init];
    if (self) _encodingMode = @"hevc-10-420-videotoolbox";
    return self;
}
- (instancetype)initForSignIn {
    self = [self init];
    if (self) _signIn = YES;
    return self;
}
- (BOOL)getSignInSource:(PLANKMacSignInSource *)source forTopology:(NSDictionary *)topology {
    @synchronized(self) {
        if (!_signIn || !source || !topology || ![[self snapshot] isEqual:topology]) return NO;
        *source = _signInSource;
        return YES;
    }
}
- (CGDirectDisplayID)selectedDisplay { @synchronized(self) { return _selectedDisplay; } }
- (void)setSelectedDisplay:(CGDirectDisplayID)display {
    @synchronized(self) {
        if (_selectedDisplay == display) return;
        _selectedDisplay = display; _cached = nil; _previous = nil; _generation = nil;
    }
}
- (NSString *)encodingMode { @synchronized(self) { return _encodingMode; } }
- (void)setEncodingMode:(NSString *)mode {
    @synchronized(self) {
        if ([_encodingMode isEqual:mode]) return;
        _encodingMode = [mode copy]; _cached = nil; _previous = nil; _generation = nil;
    }
}
- (NSDictionary *)snapshot {
    @synchronized(self) {
        uint64_t revision = atomic_load(&displayRevision);
        if (revision & 1) return [self unavailable:@"display reconfiguration in progress"];
        uint64_t now = clock_gettime_nsec_np(CLOCK_MONOTONIC);
        if (_cached && revision == _cachedRevision && now >= _cachedAt &&
            now - _cachedAt < snapshotLifetimeNs) {
            // The observer is independent of this lock. Reject a change that
            // arrived while checking the cache, just as after a full read.
            if (revision != atomic_load(&displayRevision))
                return [self unavailable:@"display changed during snapshot"];
            return _cached;
        }
        CGDirectDisplayID selection = _selectedDisplay;
        NSString *encodingMode = _encodingMode;
        if (!PLANKMacEncodingProfile(encodingMode)) return [self unavailable:@"unsupported encoding mode"];
        if (_signIn && !selection) return [self unavailable:@"login canvas unavailable"];
        CGDirectDisplayID display = selection ?: CGMainDisplayID();
        DisplayGeometry canvas;
        if (!readGeometry(display, &canvas)) return [self unavailable:@"selected display is inactive"];
        // Decide after creating the virtual display. A headless Mac can have a
        // temporary system display before PLANK's output becomes the main one.
        CGDirectDisplayID sourceID = _signIn ? CGMainDisplayID() : display;
        DisplayGeometry source = canvas;
        if (sourceID != display && !readGeometry(sourceID, &source))
            return [self unavailable:@"login display is inactive"];
        if (_signIn && (CGDisplayIsAsleep(sourceID) || source.pixels.width < 2 || source.pixels.height < 2 ||
                        source.pixels.width > 65536 || source.pixels.height > 65536 ||
                        CGRectIsEmpty(source.bounds) || !isfinite(source.bounds.origin.x) ||
                        !isfinite(source.bounds.origin.y) || !isfinite(source.bounds.size.width) ||
                        !isfinite(source.bounds.size.height)))
            return [self unavailable:@"login display is asleep or invalid"];
        BOOL stable = matchesGeometry(display, canvas) &&
            (sourceID == display || matchesGeometry(sourceID, source)) &&
            selection == self.selectedDisplay && [encodingMode isEqual:self.encodingMode] &&
            display == (selection ?: CGMainDisplayID()) &&
            (!_signIn || (sourceID == CGMainDisplayID() && !CGDisplayIsAsleep(sourceID))) &&
            revision == atomic_load(&displayRevision);
        if (!stable) return [self unavailable:@"display changed during snapshot"];
        NSString *identifier = [NSString stringWithFormat:@"cgdisplay:%u", display];
        // Refresh/mode identity is part of the generation even if pixel size
        // is unchanged. No guessed point-to-pixel ratio or monitor provenance.
        NSDictionary *fingerprint = @{@"display": @(display), @"mode": @(canvas.mode), @"revision": @(revision),
            @"width": @(canvas.pixels.width), @"height": @(canvas.pixels.height), @"encoding_mode": encodingMode,
            @"bounds": [NSValue valueWithRect:NSRectFromCGRect(canvas.bounds)]};
        if (_signIn) {
            fingerprint = @{@"canvas":fingerprint, @"source":@(sourceID), @"mode":@(source.mode),
                @"pixels":[NSValue valueWithSize:NSSizeFromCGSize(source.pixels)],
                @"bounds":[NSValue valueWithRect:NSRectFromCGRect(source.bounds)]};
        }
        if (![_previous isEqual:fingerprint]) {
            _generation = NSUUID.UUID.UUIDString.lowercaseString;
            _previous = fingerprint;
            if (_signIn) {
                _signInSource = (PLANKMacSignInSource){sourceID, source.pixels, source.bounds,
                    loginContentRect(source.pixels, canvas.pixels)};
                NSLog(@"PLANK sign-in display: canvas=%u main=%u source=%.0fx%.0f output=%.0fx%.0f",
                    display, sourceID, source.pixels.width, source.pixels.height,
                    canvas.pixels.width, canvas.pixels.height);
            }
        }
        NSDictionary *description = PLANKMacFixedCaptureDescription(_generation, identifier,
            canvas.pixels.width, canvas.pixels.height, canvas.bounds, encodingMode);
        if (!description) return [self unavailable:@"unsupported pixel or desktop bounds"];
        _unavailableReason = nil;
        _cached = description; _cachedRevision = revision; _cachedAt = now;
        return description;
    }
}
@end
