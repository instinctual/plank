// SPDX-License-Identifier: GPL-3.0-or-later
// Test-only CG definitions: no real display modification or mode creation.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <assert.h>
#include <string.h>
#include <time.h>
#import "fixed-capture.h"

static CGDisplayReconfigurationCallBack observer;
static unsigned registered;
static BOOL changeDuringRead, failRegistration;
static unsigned copyCount, changeAtCopy;
static uint64_t now = 1000000000;
uint64_t clock_gettime_nsec_np(clockid_t clock) {
    assert(clock == CLOCK_MONOTONIC);
    return now;
}
typedef struct {
    CGSize pixels;
    CGRect bounds;
    int32_t modeID;
    BOOL active, asleep;
} TestDisplay;
static TestDisplay canvas = {{3840, 2160}, {{0, 0}, {1920, 1080}}, 17, YES, NO};
static TestDisplay monitor = {{3840, 2160}, {{0, 0}, {1920, 1080}}, 29, YES, NO};
static CGDirectDisplayID mainDisplay = 42;
static BOOL notifyDuringMonitorRead, missingMonitorMode;
static TestDisplay *screen(CGDirectDisplayID display) {
    // The two possible physical primaries deliberately have identical geometry.
    if (display == 43 || display == 44) return &monitor;
    return display == 42 ? &canvas : NULL;
}
CGError CGDisplayRegisterReconfigurationCallback(CGDisplayReconfigurationCallBack callback, void *context) {
    assert(context == NULL);
    ++registered;
    if (failRegistration) return kCGErrorFailure;
    observer = callback;
    return kCGErrorSuccess;
}
CGDirectDisplayID CGMainDisplayID(void) { return mainDisplay; }
boolean_t CGDisplayIsActive(CGDirectDisplayID display) { return screen(display) && screen(display)->active; }
boolean_t CGDisplayIsAsleep(CGDirectDisplayID display) { return screen(display) && screen(display)->asleep; }
CGDisplayModeRef CGDisplayCopyDisplayMode(CGDirectDisplayID display) {
    TestDisplay *target = screen(display);
    assert(target);
    ++copyCount;
    if (changeDuringRead && copyCount == changeAtCopy) observer(display, kCGDisplaySetModeFlag, NULL);
    if (target == &monitor) {
        if (missingMonitorMode) return NULL;
        if (notifyDuringMonitorRead) {
            notifyDuringMonitorRead = NO;
            observer(display, kCGDisplaySetModeFlag, NULL);
        }
    }
    return (CGDisplayModeRef)target;
}
void CGDisplayModeRelease(CGDisplayModeRef mode) {
    assert(mode == (CGDisplayModeRef)&canvas || mode == (CGDisplayModeRef)&monitor);
}
size_t CGDisplayModeGetPixelWidth(CGDisplayModeRef mode) { return ((TestDisplay *)mode)->pixels.width; }
size_t CGDisplayModeGetPixelHeight(CGDisplayModeRef mode) { return ((TestDisplay *)mode)->pixels.height; }
int32_t CGDisplayModeGetIODisplayModeID(CGDisplayModeRef mode) { return ((TestDisplay *)mode)->modeID; }
CGRect CGDisplayBounds(CGDirectDisplayID display) { assert(screen(display)); return screen(display)->bounds; }

static NSDictionary *checkSignInSource(PLANKMacFixedCapture *capture, NSDictionary *previous, CGRect content) {
    NSDictionary *topology = [capture snapshot];
    assert(topology && capture.selectedDisplay == 42);
    // Only the generation may change on the wire when the main display changes.
    NSDictionary *expected = PLANKMacFixedCaptureDescription(topology[@"generation"], @"cgdisplay:42",
        5120, 2160, canvas.bounds, capture.encodingMode);
    assert([topology isEqual:expected]);
    PLANKMacSignInSource source = {0};
    if (previous) {
        assert(![previous[@"generation"] isEqual:topology[@"generation"]]);
        assert(![capture getSignInSource:&source forTopology:previous]);
    }
    assert([capture getSignInSource:&source forTopology:topology]);
    assert(source.displayID == mainDisplay);
    assert(CGSizeEqualToSize(source.pixels, screen(mainDisplay)->pixels));
    assert(CGRectEqualToRect(source.bounds, screen(mainDisplay)->bounds));
    assert(CGRectEqualToRect(source.contentRect, content));
    return topology;
}

static void checkUnavailable(PLANKMacFixedCapture *capture, NSDictionary *previous) {
    PLANKMacSignInSource source = {0};
    now += 20000000;
    assert(![capture snapshot]);
    assert(![capture getSignInSource:&source forTopology:previous]);
}

static void checkSignInLifecycle(void) {
    canvas.pixels = CGSizeMake(5120, 2160);
    canvas.bounds = CGRectMake(1920, 0, 2560, 1080);
    mainDisplay = 43;
    PLANKMacFixedCapture *desktop = [PLANKMacFixedCapture new];
    desktop.selectedDisplay = 42;
    NSDictionary *ordinary = [desktop snapshot];
    PLANKMacSignInSource source = {0};
    assert([ordinary[@"capture"][@"id"] isEqual:@"cgdisplay:42"]);
    assert(![desktop getSignInSource:&source forTopology:ordinary]);

    PLANKMacFixedCapture *login = [[PLANKMacFixedCapture alloc] initForSignIn];
    assert(login && registered == 1 && ![login snapshot]);
    assert(![login getSignInSource:&source forTopology:ordinary]);
    login.selectedDisplay = 42;
    CGRect pillarboxed = CGRectMake(640, 0, 3840, 2160);
    NSDictionary *current = checkSignInSource(login, nil, pillarboxed);
    NSDictionary *wrongID = PLANKMacFixedCaptureDescription(current[@"generation"], @"cgdisplay:43",
        5120, 2160, canvas.bounds, login.encodingMode);
    assert(wrongID && ![login getSignInSource:&source forTopology:wrongID]);
    now += 20000000;
    assert([current isEqual:[login snapshot]]);

    // Missed notifications must not hide a different source, even when both
    // monitors report the same pixel dimensions, mode and logical bounds.
    mainDisplay = 44;
    now += 20000000;
    current = checkSignInSource(login, current, pillarboxed);
    assert([ordinary isEqual:[desktop snapshot]]);
    monitor.bounds = CGRectMake(0, 0, 3840, 2160);
    now += 20000000;
    current = checkSignInSource(login, current, pillarboxed);
    ++monitor.modeID;
    now += 20000000;
    current = checkSignInSource(login, current, pillarboxed);
    // A portrait source fits at 1215 pixels wide before chroma alignment.
    monitor.pixels = CGSizeMake(2160, 3840);
    now += 20000000;
    current = checkSignInSource(login, current, CGRectMake(1952, 0, 1216, 2160));
    monitor.pixels = CGSizeMake(3840, 1440);
    now += 20000000;
    CGRect letterboxed = CGRectMake(0, 120, 5120, 1920);
    current = checkSignInSource(login, current, letterboxed);

    // A missing primary or incomplete mode cannot expose the secondary canvas.
    mainDisplay = 0;
    checkUnavailable(login, current);
    mainDisplay = 44;
    current = checkSignInSource(login, current, letterboxed);
    monitor.active = NO;
    checkUnavailable(login, current);
    monitor.active = YES;
    current = checkSignInSource(login, current, letterboxed);
    monitor.asleep = YES;
    checkUnavailable(login, current);
    assert([ordinary isEqual:[desktop snapshot]]);
    monitor.asleep = NO;
    current = checkSignInSource(login, current, letterboxed);
    missingMonitorMode = YES;
    checkUnavailable(login, current);
    missingMonitorMode = NO;
    current = checkSignInSource(login, current, letterboxed);

    observer(44, kCGDisplayBeginConfigurationFlag, NULL);
    assert(![login getSignInSource:&source forTopology:current]);
    assert(![login snapshot]);
    observer(44, kCGDisplaySetModeFlag, NULL);
    current = checkSignInSource(login, current, letterboxed);
    notifyDuringMonitorRead = YES;
    checkUnavailable(login, current);
    assert(!notifyDuringMonitorRead);
    current = checkSignInSource(login, current, letterboxed);

    // Unplug and reattach the same monitor. The owned display becomes the
    // main source while headless and keeps its own dimensions in every reply.
    NSDictionary *beforeUnplug = current;
    mainDisplay = 42;
    monitor.active = NO;
    observer(44, kCGDisplayRemoveFlag, NULL);
    current = checkSignInSource(login, current, CGRectMake(0, 0, 5120, 2160));
    mainDisplay = 44;
    monitor.active = YES;
    observer(44, kCGDisplayAddFlag, NULL);
    current = checkSignInSource(login, current, letterboxed);
    assert(![login getSignInSource:&source forTopology:beforeUnplug]);
    canvas.active = NO;
    checkUnavailable(login, current);
    canvas.active = YES;
    current = checkSignInSource(login, current, letterboxed);
    login.selectedDisplay = 0;
    assert(![login snapshot] && ![login getSignInSource:&source forTopology:current]);
    puts("macos_sign_in_source=pass synthetic_cg=1 primary_changes=1 stale_rejected=1 headless=1");
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        failRegistration = argc == 2 && !strcmp(argv[1], "--registration-failure");
        PLANKMacFixedCapture *capture = [PLANKMacFixedCapture new];
        if (failRegistration) {
            assert(!capture && registered == 1);
            assert(![PLANKMacFixedCapture new] && registered == 1);
            assert(![[PLANKMacFixedCapture alloc] initForSignIn] && registered == 1);
            puts("macos_capture_observer=pass registration_failure_closed=1");
            return 0;
        }
        assert(capture && observer && registered == 1);
        NSDictionary *first = [capture snapshot];
        assert(first && [first isEqual:[capture snapshot]]);
        assert(copyCount == 2);
        for (unsigned i = 0; i < 1000; ++i) assert([capture snapshot] == first);
        assert(copyCount == 2); // no WindowServer query for unchanged fast reads
        now += 19000000;
        assert([capture snapshot] == first && copyCount == 2);
        now += 1000000;
        assert([first isEqual:[capture snapshot]] && copyCount == 4); // no sliding expiry
        observer(42, kCGDisplayBeginConfigurationFlag, NULL);
        assert(![capture snapshot]);
        observer(42, kCGDisplaySetModeFlag, NULL);
        NSDictionary *second = [capture snapshot];
        assert(second && ![second[@"generation"] isEqual:first[@"generation"]]);
        assert([second isEqual:[capture snapshot]]);
        // Geometry can return to its original state without an intervening query.
        observer(42, kCGDisplaySetModeFlag, NULL);
        observer(42, kCGDisplaySetModeFlag, NULL);
        NSDictionary *third = [capture snapshot];
        assert(third && ![third[@"generation"] isEqual:second[@"generation"]]);
        changeDuringRead = YES;
        changeAtCopy = copyCount + 2;
        now += 20000000;
        assert(![capture snapshot]);
        changeDuringRead = NO;
        NSDictionary *fourth = [capture snapshot];
        assert(fourth && ![fourth[@"generation"] isEqual:third[@"generation"]]);
        canvas.active = NO;
        now += 20000000; // unnotified inactive display is caught at bounded refresh
        assert(![capture snapshot]);
        canvas.active = YES;
        assert(![[capture snapshot][@"generation"] isEqual:fourth[@"generation"]]);
        // A missing notification cannot leave stale geometry cached indefinitely.
        NSDictionary *beforeWidth = [capture snapshot];
        canvas.pixels.width = 1920;
        assert([capture snapshot] == beforeWidth);
        now += 20000000;
        assert(![[capture snapshot][@"generation"] isEqual:beforeWidth[@"generation"]]);
        assert([PLANKMacFixedCapture new] && registered == 1);
        capture.selectedDisplay = 99;
        assert(![capture snapshot]); // never fall back from an inactive selection
        capture.selectedDisplay = 42;
        assert([capture snapshot]);
        NSDictionary *beforeProfile = [capture snapshot];
        capture.encodingMode = @"hevc-10-444-videotoolbox";
        NSDictionary *fullChroma = [capture snapshot];
        assert(fullChroma && ![fullChroma[@"generation"] isEqual:beforeProfile[@"generation"]]);
        assert([fullChroma[@"capture"][@"encoding_profile"][@"chroma"] isEqual:@"4:4:4"]);
        assert([fullChroma isEqual:[capture snapshot]]);
        capture.encodingMode = @"hevc-10-420-videotoolbox";
        assert(![[capture snapshot][@"generation"] isEqual:fullChroma[@"generation"]]);
        NSDictionary *beforeChangeBack = [capture snapshot];
        capture.encodingMode = @"hevc-10-444-videotoolbox";
        capture.encodingMode = @"hevc-10-420-videotoolbox";
        assert(![[capture snapshot][@"generation"] isEqual:beforeChangeBack[@"generation"]]);
        capture.encodingMode = @"invalid";
        assert(![capture snapshot]);
        capture = nil;
        observer(42, kCGDisplaySetModeFlag, NULL); // no dangling object context
        checkSignInLifecycle();
        puts("macos_capture_observer=pass synthetic_cg=1 change_back_invalidated=1 mid_read_rejected=1 process_lifetime=1 cached_reads=1000 cached_mode_queries=0 missed_event_refresh_ms=20");
    }
}
