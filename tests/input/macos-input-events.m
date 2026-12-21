// SPDX-License-Identifier: GPL-3.0-or-later
// Constructs/inspects Quartz events only. Never posts or records OS input.
#import "input-events.h"
#import "quartz-input.h"
#import <AppKit/AppKit.h>
#include "plank_transport_input.h"
#include <math.h>
#include <unistd.h>

static unsigned checks;
static uint64_t now = 1000000000;
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "failed line %d: %s\n", __LINE__, #x); exit(1); } ++checks; } while (0)
static NSData *packet(const uint8_t *p, size_t n) { return [NSData dataWithBytes:p length:n]; }
static int64_t sequence(CGEventRef event) {
    int64_t number = CGEventGetIntegerValueField(event, kCGMouseEventNumber);
    CHECK(number > 0);
    CHECK([NSEvent eventWithCGEvent:event].eventNumber == number);
    return number;
}
static CGEventRef sendInput(PLANKMacInputEvents *mapper, uint8_t type, NSData *data, PLANKMacInputResult expected) {
    __block CGEventRef event = NULL;
    CHECK([mapper consumeType:type payload:data time:now++ accept:^BOOL(CGEventRef value) {
        CHECK(!event);
        event = (CGEventRef)CFRetain(value); return YES;
    }] == expected);
    CHECK((event != NULL) == (expected == PLANKMacInputEvent));
    return event;
}
static NSData *motion(unsigned x, unsigned y, unsigned mx, unsigned my) {
    uint8_t data[8]; plank_transport_input_encode_absolute_mouse(data, x, y, mx, my);
    return packet(data, sizeof(data));
}
static NSData *pen(unsigned action, unsigned buttons, float x, float y) {
    uint8_t data[PLANK_TRANSPORT_INPUT_PEN_SIZE];
    plank_transport_input_encode_pen(data, action, 1, buttons, 255, 65535, x, y, .5, 0, 0);
    return packet(data, sizeof(data));
}
static NSData *key(unsigned code, BOOL down, unsigned mods, unsigned flags) {
    uint8_t data[5] = {0, 0, down, mods, flags}; plank_transport_input_write_u16(data, code);
    return packet(data, sizeof(data));
}
static PLANKMacInputEvents *make(CGEventSourceRef source, CGRect bounds, CGSize pixels) {
    PLANKMacInputEvents *mapper = [[PLANKMacInputEvents alloc] initWithSource:source
        bounds:bounds pixels:pixels initialPosition:bounds.origin doubleClickInterval:0.5];
    CHECK(mapper != nil); return mapper;
}
static void checkDelta(CGEventRef event, double x, double y) {
    CHECK(CGEventGetIntegerValueField(event, kCGMouseEventDeltaX) == x);
    CHECK(CGEventGetIntegerValueField(event, kCGMouseEventDeltaY) == y);
    // Check the application-facing values too: a moving absolute cursor alone
    // does not prove that an AppKit selection/resize consumer sees motion.
    NSEvent *native = [NSEvent eventWithCGEvent:event]; CHECK(native != nil);
    CHECK(native.deltaX == x && native.deltaY == y);
}
static void checkPosition(CGEventRef event, double x, double y) {
    CGPoint point = CGEventGetLocation(event);
    CHECK(fabs(point.x - x) < .001 && fabs(point.y - y) < .001);
}
static void checkContentRect(CGEventSourceRef source) {
    // A Retina main display with a nonzero origin, fitted into a wider frame.
    CGRect bounds = CGRectMake(-1920, 90, 1920, 1080);
    CGSize pixels = CGSizeMake(3840, 2160), frame = CGSizeMake(2560, 1080);
    CGRect content = CGRectMake(320, 0, 1920, 1080);
    PLANKMacInputEvents *mapper = make(source, bounds, pixels);
    CHECK(![mapper setContentRect:CGRectZero inFrame:frame]);
    CHECK(![mapper setContentRect:CGRectMake(NAN, 0, 100, 100) inFrame:frame]);
    CHECK(![mapper setContentRect:CGRectMake(0, -1, 100, 100) inFrame:frame]);
    CHECK(![mapper setContentRect:CGRectMake(.5, 0, 100, 100) inFrame:frame]);
    CHECK(![mapper setContentRect:CGRectMake(0, 0, 100, 1) inFrame:frame]);
    CHECK(![mapper setContentRect:CGRectMake(641, 0, 1920, 1080) inFrame:frame]);
    CHECK(![mapper setContentRect:content inFrame:CGSizeMake(2560, INFINITY)]);
    CHECK(![mapper setContentRect:content inFrame:CGSizeMake(2560, 1079)]);
    CHECK([mapper setContentRect:content inFrame:frame]);
    CHECK(![mapper setContentRect:CGRectMake(0, 0, 2560, 1080) inFrame:frame]);
    NSData *down = packet((uint8_t[]){1, 1}, 2), *up = packet((uint8_t[]){1, 0}, 2);
    CGEventRef event = sendInput(mapper, 1, motion(319, 0, 2559, 1079), PLANKMacInputEvent);
    checkPosition(event, -1920, 90); CFRelease(event);
    sendInput(mapper, 2, down, PLANKMacInputNoEvent);
    sendInput(mapper, 2, up, PLANKMacInputNoEvent);
    event = sendInput(mapper, 1, motion(320, 0, 2559, 1079), PLANKMacInputEvent);
    checkPosition(event, -1920, 90); CFRelease(event);
    // A denied move into padding cannot block the next legitimate press.
    CHECK([mapper consumeType:1 payload:motion(0, 0, 2559, 1079) time:now++ accept:^BOOL(CGEventRef value) {
        (void)value; return NO;
    }] == PLANKMacInputDenied);
    event = sendInput(mapper, 2, down, PLANKMacInputEvent);
    int64_t number = sequence(event); CFRelease(event);
    // A different reference size still maps one quarter across the actual image.
    event = sendInput(mapper, 1, motion(4 * 320 + 1919, 3 * 1079, 4 * 2559, 4 * 1079), PLANKMacInputEvent);
    checkPosition(event, -1440.125, 899.625); CFRelease(event);
    event = sendInput(mapper, 1, motion(2239, 1079, 2559, 1079), PLANKMacInputEvent);
    checkPosition(event, -.5, 1169.5); CFRelease(event);
    event = sendInput(mapper, 1, motion(2559, 1079, 2559, 1079), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventLeftMouseDragged && sequence(event) == number);
    checkPosition(event, -.5, 1169.5); CFRelease(event);
    event = sendInput(mapper, 2, up, PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventLeftMouseUp && sequence(event) == number); CFRelease(event);
    sendInput(mapper, 2, down, PLANKMacInputNoEvent);
    event = sendInput(mapper, 3, packet((uint8_t[]){0, 120}, 2), PLANKMacInputEvent);
    checkPosition(event, -.5, 1169.5); CFRelease(event);
    event = sendInput(mapper, 5, key(0x0d, YES, 0, 0), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventKeyDown); CFRelease(event);
    event = sendInput(mapper, 5, key(0x0d, NO, 0, 0), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventKeyUp); CFRelease(event);
    CHECK([mapper stopAndCopyReleaseEvents].count == 0);

    // Letterboxing. Point samples use normalized floats, including the two
    // boundary pixels. Padding suppresses new tip and barrel button presses.
    mapper = make(source, bounds, pixels);
    CHECK([mapper setContentRect:CGRectMake(0, 180, 1280, 720) inFrame:CGSizeMake(1280, 1080)]);
    __block unsigned count = 0;
    CHECK([mapper consumeType:7 payload:pen(0, 0, 0, 180.f / 1079) time:now++ accept:^BOOL(CGEventRef value) {
        CHECK(CGEventGetType(value) == (count++ ? kCGEventMouseMoved : kCGEventTabletProximity));
        if (CGEventGetType(value) == kCGEventMouseMoved) checkPosition(value, -1920, 90);
        return YES;
    }] == PLANKMacInputEvent && count == 2);
    event = sendInput(mapper, 7, pen(1, 1, .5, 0), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventMouseMoved);
    CHECK(CGEventGetDoubleValueField(event, kCGTabletEventPointPressure) == 0);
    checkPosition(event, -960.25, 90); CFRelease(event);
    // The tip and first barrel button began above the image. Press a
    // second barrel button there, then cross into the image holding all three.
    sendInput(mapper, 7, pen(5, 3, NAN, NAN), PLANKMacInputNoEvent);
    event = sendInput(mapper, 7, pen(3, 3, .5, .5), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventMouseMoved);
    CHECK(CGEventGetIntegerValueField(event, kCGTabletEventPointButtons) == 0);
    CHECK(CGEventGetDoubleValueField(event, kCGTabletEventPointPressure) == 0);
    checkPosition(event, -960.25, 629.75); CFRelease(event);
    sendInput(mapper, 7, pen(5, 3, NAN, NAN), PLANKMacInputNoEvent);
    event = sendInput(mapper, 7, pen(2, 0, 1, 899.f / 1079), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventMouseMoved);
    checkPosition(event, -.5, 1169.5); CFRelease(event);
    event = sendInput(mapper, 7, pen(5, 1, NAN, NAN), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventRightMouseDown); number = sequence(event); CFRelease(event);
    event = sendInput(mapper, 7, pen(0, 1, .5, 1), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventRightMouseDragged && sequence(event) == number); CFRelease(event);
    event = sendInput(mapper, 7, pen(5, 0, NAN, NAN), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventRightMouseUp && sequence(event) == number); CFRelease(event);
    // A hover ends the previous contact even if the tip-up sample was lost.
    event = sendInput(mapper, 7, pen(1, 0, .5, 1), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventMouseMoved); CFRelease(event);
    event = sendInput(mapper, 7, pen(0, 0, .5, .5), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventMouseMoved); CFRelease(event);
    event = sendInput(mapper, 7, pen(1, 0, .5, .5), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventLeftMouseDown);
    checkPosition(event, -960.25, 629.75); number = sequence(event); CFRelease(event);
    event = sendInput(mapper, 7, pen(3, 0, 1, 1), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventLeftMouseDragged && sequence(event) == number);
    checkPosition(event, -.5, 1169.5); CFRelease(event);
    event = sendInput(mapper, 7, pen(2, 0, 1, 1), PLANKMacInputEvent);
    CHECK(CGEventGetType(event) == kCGEventLeftMouseUp && sequence(event) == number); CFRelease(event);
    CHECK([mapper stopAndCopyReleaseEvents].count == 1); // proximity exit only

    // Full-frame input uses the same transform even when output pixels differ.
    mapper = make(source, bounds, pixels);
    CHECK([mapper setContentRect:CGRectMake(0, 0, 2560, 1080) inFrame:frame]);
    event = sendInput(mapper, 1, motion(1, 3, 4, 4), PLANKMacInputEvent);
    checkPosition(event, -1440.125, 899.625); CFRelease(event);
    CHECK([mapper stopAndCopyReleaseEvents].count == 0);
}
static void checkMouseMotion(CGEventSourceRef source) {
    CGRect bounds[] = {CGRectMake(0, 0, 5120, 2160), CGRectMake(-2560, 90, 2560, 1080)};
    CGSize pixels = CGSizeMake(5120, 2160);
    CGEventType kinds[] = {kCGEventMouseMoved, kCGEventLeftMouseDragged,
        kCGEventOtherMouseDragged, kCGEventRightMouseDragged,
        kCGEventOtherMouseDragged, kCGEventOtherMouseDragged};
    for (unsigned g = 0; g < 2; ++g) for (unsigned button = 0; button <= 5; ++button) {
        PLANKMacInputEvents *mapper = make(source, bounds[g], pixels);
        double scale = g ? 2 : 1;
        CGEventRef event = sendInput(mapper, 1, motion(100, 100, 5119, 2159), PLANKMacInputEvent);
        checkDelta(event, 100 / scale, 100 / scale); CFRelease(event);
        int64_t number = 0;
        if (button) {
            event = sendInput(mapper, 2, packet((uint8_t[]){button, 1}, 2), PLANKMacInputEvent);
            checkDelta(event, 0, 0); number = sequence(event); CFRelease(event);
        }
        // Coalesced motion, reversal, a stationary report, then another move.
        unsigned positions[][2] = {{400, 250}, {430, 200}, {430, 200}, {410, 230}};
        int deltas[][2] = {{300, 150}, {30, -50}, {0, 0}, {-20, 30}};
        for (unsigned i = 0; i < 4; ++i) {
            event = sendInput(mapper, 1, motion(positions[i][0], positions[i][1], 5119, 2159), PLANKMacInputEvent);
            CHECK(CGEventGetType(event) == kinds[button]);
            if (button) CHECK(sequence(event) == number);
            checkDelta(event, deltas[i][0] / scale, deltas[i][1] / scale);
            CGPoint location = CGEventGetLocation(event);
            CHECK(fabs(location.x - (bounds[g].origin.x + positions[i][0] / scale)) < 1e-7);
            CHECK(fabs(location.y - (bounds[g].origin.y + positions[i][1] / scale)) < 1e-7);
            CFRelease(event);
        }
        // Rejected delivery must not become the next delta's starting point.
        CHECK([mapper consumeType:1 payload:motion(1000, 1000, 5119, 2159) time:now++ accept:^BOOL(CGEventRef value) {
            checkDelta(value, 590 / scale, 770 / scale); return NO;
        }] == PLANKMacInputDenied);
        sendInput(mapper, 1, motion(5120, 100, 5119, 2159), PLANKMacInputMalformed);
        event = sendInput(mapper, 1, motion(430, 250, 5119, 2159), PLANKMacInputEvent);
        checkDelta(event, 20 / scale, 20 / scale);
        if (button) CHECK(sequence(event) == number);
        CFRelease(event);
        NSArray *cleanup = [mapper stopAndCopyReleaseEvents];
        CHECK(cleanup.count == (button ? 1u : 0u));
        if (button) {
            CGEventRef release = (__bridge CGEventRef)cleanup[0];
            checkDelta(release, 0, 0); CHECK(sequence(release) == number);
        }
    }
    // Slow one-backing-pixel moves on scaled displays must add up to the
    // logical movement, not vanish through per-step truncation or double up.
    int forward[][4] = {{1, 0, 1, 0}, {0, 1, 0, 0}};
    int reverse[][4] = {{0, -1, 0, -1}, {0, 0, -1, 0}};
    for (unsigned g = 0; g < 2; ++g) {
        unsigned scale = g ? 4 : 2, width = 1280 * scale, height = 720 * scale;
        PLANKMacInputEvents *mapper = make(source, CGRectMake(40, 90, 1280, 720), CGSizeMake(width, height));
        CGEventRef event = sendInput(mapper, 2, packet((uint8_t[]){1, 1}, 2), PLANKMacInputEvent);
        CFRelease(event);
        for (unsigned i = 0; i < 4; ++i) {
            event = sendInput(mapper, 1, motion(i + 1, i + 1, width - 1, height - 1), PLANKMacInputEvent);
            checkDelta(event, forward[g][i], forward[g][i]); CFRelease(event);
        }
        for (unsigned i = 0; i < 4; ++i) {
            event = sendInput(mapper, 1, motion(3 - i, 3 - i, width - 1, height - 1), PLANKMacInputEvent);
            checkDelta(event, reverse[g][i], reverse[g][i]); CFRelease(event);
        }
        CHECK([mapper stopAndCopyReleaseEvents].count == 1);
    }
}
int main(void) {
    alarm(30);
    @autoreleasepool {
        CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
        CHECK(source != NULL);
        CGEventSourceSetPixelsPerLine(source, 10);
        checkMouseMotion(source);
        checkContentRect(source);
        // Independent expected endpoints, including negative origin and Retina.
        CGRect rectangles[] = {CGRectMake(0, 0, 1920, 1080), CGRectMake(0, 0, 1920, 1080),
            CGRectMake(-2560, -100, 2560, 2160), CGRectMake(40, 90, 1280, 720)};
        CGSize pixels[] = {CGSizeMake(1920, 1080), CGSizeMake(3840, 2160),
            CGSizeMake(2560, 2160), CGSizeMake(5120, 2880)};
        CGPoint ends[] = {CGPointMake(1919, 1079), CGPointMake(1919.5, 1079.5),
            CGPointMake(-1, 2059), CGPointMake(1319.75, 809.75)};
        for (unsigned g = 0; g < 4; ++g) {
            PLANKMacInputEvents *mapper = make(source, rectangles[g], pixels[g]);
            for (unsigned scale = 1; scale < 4; ++scale) for (unsigned step = 0; step <= 10; ++step) {
                CGEventRef event = sendInput(mapper, 1, motion(step * scale, step * scale, 10 * scale, 10 * scale), PLANKMacInputEvent);
                CGPoint actual = CGEventGetLocation(event);
                CHECK(fabs(actual.x - (rectangles[g].origin.x + step / 10.0 * (ends[g].x - rectangles[g].origin.x))) < 1e-7);
                CHECK(fabs(actual.y - (rectangles[g].origin.y + step / 10.0 * (ends[g].y - rectangles[g].origin.y))) < 1e-7);
                CHECK(CGEventGetType(event) == kCGEventMouseMoved);
                CHECK(CGEventGetTimestamp(event) == now - 1); CFRelease(event);
            }
            CHECK([mapper stopAndCopyReleaseEvents].count == 0);
        }
        PLANKMacInputEvents *mapper = make(source, rectangles[0], pixels[0]);
        sendInput(mapper, 1, motion(0, 0, 0, 10), PLANKMacInputMalformed);
        sendInput(mapper, 1, motion(11, 0, 10, 10), PLANKMacInputMalformed);
        sendInput(mapper, 1, motion(0, 11, 10, 10), PLANKMacInputMalformed);
        CGEventRef event = NULL;
        CHECK([mapper consumeType:1 payload:motion(0, 0, 10, 10) time:now accept:nil] == PLANKMacInputMalformed);
        for (unsigned type = 1; type <= 5; ++type) for (unsigned length = 0; length <= 10; ++length) {
            unsigned size = type == 1 ? 8 : type == 5 ? 5 : 2;
            if (length == size) continue;
            sendInput(mapper, type, [NSMutableData dataWithLength:length], PLANKMacInputMalformed);
        }
        for (unsigned type = 6; type <= 255; ++type)
            sendInput(mapper, type, packet((uint8_t[]){1}, 1), type == 7 ? PLANKMacInputMalformed : PLANKMacInputUnsupported);
        sendInput(mapper, 5, key(0x141, YES, 0, 0), PLANKMacInputMalformed);
        sendInput(mapper, 5, key(0x8041, YES, 16, 0), PLANKMacInputMalformed);
        sendInput(mapper, 5, key(0x8041, YES, 0, 2), PLANKMacInputMalformed);
        sendInput(mapper, 5, key(0x8041, YES, 0, 1), PLANKMacInputUnsupported);
        sendInput(mapper, 5, key(0x8000, YES, 0, 0), PLANKMacInputUnsupported);
        sendInput(mapper, 2, packet((uint8_t[]){0, 1}, 2), PLANKMacInputMalformed);
        sendInput(mapper, 2, packet((uint8_t[]){6, 1}, 2), PLANKMacInputMalformed);
        sendInput(mapper, 2, packet((uint8_t[]){1, 2}, 2), PLANKMacInputMalformed);
        // All five button identities, drag, paired up, duplicate suppression.
        unsigned buttons[] = {0, 2, 1, 3, 4};
        CGEventType drag[] = {kCGEventLeftMouseDragged, kCGEventOtherMouseDragged,
            kCGEventRightMouseDragged, kCGEventOtherMouseDragged, kCGEventOtherMouseDragged};
        int64_t previousNumber = 0;
        for (unsigned i = 0; i < 5; ++i) {
            event = sendInput(mapper, 2, packet((uint8_t[]){i + 1, 1}, 2), PLANKMacInputEvent);
            int64_t number = sequence(event);
            CHECK(number != previousNumber); previousNumber = number;
            CHECK(CGEventGetIntegerValueField(event, kCGMouseEventButtonNumber) == buttons[i]);
            CHECK(CGEventGetIntegerValueField(event, kCGMouseEventClickState) == 1); CFRelease(event);
            sendInput(mapper, 2, packet((uint8_t[]){i + 1, 1}, 2), PLANKMacInputNoEvent);
            event = sendInput(mapper, 1, motion(5, 5, 10, 10), PLANKMacInputEvent);
            CHECK(sequence(event) == number);
            CHECK(CGEventGetIntegerValueField(event, kCGMouseEventClickState) == 1);
            CHECK(CGEventGetType(event) == drag[i]); CFRelease(event);
            event = sendInput(mapper, 2, packet((uint8_t[]){i + 1, 0}, 2), PLANKMacInputEvent);
            CHECK(sequence(event) == number); CFRelease(event);
            sendInput(mapper, 2, packet((uint8_t[]){i + 1, 0}, 2), PLANKMacInputNoEvent);
        }
        for (unsigned i = 1; i <= 3; ++i) {
            now += 100000000;
            event = sendInput(mapper, 2, packet((uint8_t[]){1, 1}, 2), PLANKMacInputEvent);
            int64_t number = sequence(event);
            CHECK(number != previousNumber); previousNumber = number;
            CHECK(CGEventGetIntegerValueField(event, kCGMouseEventClickState) == i); CFRelease(event);
            event = sendInput(mapper, 1, motion(5, 5, 10, 10), PLANKMacInputEvent);
            CHECK(sequence(event) == number);
            CHECK(CGEventGetIntegerValueField(event, kCGMouseEventClickState) == i); CFRelease(event);
            event = sendInput(mapper, 2, packet((uint8_t[]){1, 0}, 2), PLANKMacInputEvent);
            CHECK(sequence(event) == number); CFRelease(event);
        }
        now += 1000000000;
        event = sendInput(mapper, 2, packet((uint8_t[]){1, 1}, 2), PLANKMacInputEvent);
        CHECK(CGEventGetIntegerValueField(event, kCGMouseEventClickState) == 1); CFRelease(event);
        event = sendInput(mapper, 2, packet((uint8_t[]){1, 0}, 2), PLANKMacInputEvent); CFRelease(event);
        // Fractions must survive both directions/axes. Never truncate 1/120.
        int amounts[] = {1, 60, 120, -1, -60, -120, 32767, -32768};
        for (unsigned axis = 0; axis < 2; ++axis) for (unsigned a = 0; a < 8; ++a) {
            uint8_t p[2]; plank_transport_input_write_u16(p, (uint16_t)amounts[a]);
            event = sendInput(mapper, axis ? 4 : 3, packet(p, 2), PLANKMacInputEvent);
            CHECK(CGEventGetType(event) == kCGEventScrollWheel);
            CHECK(fabs(CGEventGetDoubleValueField(event, axis ? kCGScrollWheelEventFixedPtDeltaAxis2 : kCGScrollWheelEventFixedPtDeltaAxis1) - amounts[a] / 120.0) < 1.0 / 65536);
            CHECK(CGEventGetIntegerValueField(event, axis ? kCGScrollWheelEventPointDeltaAxis2 : kCGScrollWheelEventPointDeltaAxis1) == llround(amounts[a] / 12.0));
            CFRelease(event);
        }
        sendInput(mapper, 3, packet((uint8_t[]){0, 0}, 2), PLANKMacInputNoEvent);
        // Exact measured OS slider positions, odd persisted values, and safe
        // fallbacks. Never read or modify the test account's OS preferences.
        double positions[] = {0, 0.0735, 0.1265, 0.1838, 0.3125, 0.4412, 0.5882, 1};
        CHECK(PLANKMacScrollLinesForPreference(NULL) == 1);
        CHECK(PLANKMacScrollLinesForPreference(kCFBooleanTrue) == 1);
        CHECK(PLANKMacScrollLinesForPreference(CFSTR("1")) == 1);
        CHECK(PLANKMacScrollLinesForPreference((__bridge CFTypeRef)@(NAN)) == 1);
        CHECK(PLANKMacScrollLinesForPreference((__bridge CFTypeRef)@(INFINITY)) == 1);
        CHECK(PLANKMacScrollLinesForPreference((__bridge CFTypeRef)@(-2)) == 1);
        CHECK(PLANKMacScrollLinesForPreference((__bridge CFTypeRef)@(2)) == 8);
        for (unsigned step = 0; step < 8; ++step) {
            double lines = PLANKMacScrollLinesForPreference((__bridge CFTypeRef)@(positions[step]));
            CHECK(fabs(lines - (step + 1)) < 1e-9);
            if (step) {
                double between = (positions[step - 1] + positions[step]) / 2;
                CHECK(fabs(PLANKMacScrollLinesForPreference((__bridge CFTypeRef)@(between)) - (step + 0.5)) < 1e-9);
            }
            mapper.scrollLinesPerNotch = ^double { return lines; };
            for (unsigned axis = 0; axis < 2; ++axis) for (unsigned a = 0; a < 8; ++a) {
                uint8_t p[2]; plank_transport_input_write_u16(p, (uint16_t)amounts[a]);
                event = sendInput(mapper, axis ? 4 : 3, packet(p, 2), PLANKMacInputEvent);
                double expected = amounts[a] / 120.0 * lines;
                CHECK(CGEventGetIntegerValueField(event, axis ? kCGScrollWheelEventDeltaAxis2 : kCGScrollWheelEventDeltaAxis1) == (int64_t)expected);
                CHECK(fabs(CGEventGetDoubleValueField(event, axis ? kCGScrollWheelEventFixedPtDeltaAxis2 : kCGScrollWheelEventFixedPtDeltaAxis1) - expected) < 1.0 / 65536);
                CHECK(CGEventGetIntegerValueField(event, axis ? kCGScrollWheelEventPointDeltaAxis2 : kCGScrollWheelEventPointDeltaAxis1) == llround(expected * 10));
                CFRelease(event);
            }
        }
        // Invalid providers cannot reverse, disable, or amplify scrolling.
        for (NSNumber *invalid in @[@(NAN), @(INFINITY), @0, @(-1), @9]) {
            mapper.scrollLinesPerNotch = ^double { return invalid.doubleValue; };
            uint8_t p[2]; plank_transport_input_write_u16(p, 120);
            event = sendInput(mapper, 3, packet(p, 2), PLANKMacInputEvent);
            CHECK(CGEventGetDoubleValueField(event, kCGScrollWheelEventFixedPtDeltaAxis1) == 1);
            CFRelease(event);
        }
        mapper.scrollLinesPerNotch = nil;
        // Explicit expected public Mac keycodes (not reusing mapper's table).
        unsigned vk[] = {0x41, 0x5a, 0x30, 0x31, 0x60, 0x69, 0x70, 0x83,
            0x08, 0x09, 0x0d, 0x1b, 0x25, 0x28, 0xba, 0xde};
        unsigned mac[] = {0, 6, 29, 18, 82, 92, 122, 90, 51, 48, 36, 53, 123, 125, 41, 39};
        for (unsigned i = 0; i < sizeof(vk)/sizeof(vk[0]); ++i) {
            event = sendInput(mapper, 5, key(vk[i] | 0x8000, YES, 0, 0), PLANKMacInputEvent);
            CHECK(CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode) == mac[i]);
            CHECK(CGEventGetType(event) == kCGEventKeyDown); CFRelease(event);
            event = sendInput(mapper, 5, key(vk[i], YES, 0, 0), PLANKMacInputEvent);
            CHECK(CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat) == 1); CFRelease(event);
            event = sendInput(mapper, 5, key(vk[i], NO, 0, 0), PLANKMacInputEvent);
            CHECK(CGEventGetType(event) == kCGEventKeyUp); CFRelease(event);
            sendInput(mapper, 5, key(vk[i], NO, 0, 0), PLANKMacInputNoEvent);
        }
        // Both shifts held; release one must not release the other. Snapshots
        // also affect subsequent mouse events (e.g. shift-click).
        event = sendInput(mapper, 5, key(0xa0, YES, 1, 0), PLANKMacInputEvent);
        CHECK(CGEventGetType(event) == kCGEventFlagsChanged); CFRelease(event);
        event = sendInput(mapper, 5, key(0xa1, YES, 1, 0), PLANKMacInputEvent); CFRelease(event);
        event = sendInput(mapper, 5, key(0xa0, NO, 0, 0), PLANKMacInputEvent);
        CHECK(CGEventGetFlags(event) & kCGEventFlagMaskShift); CFRelease(event);
        event = sendInput(mapper, 1, motion(10, 10, 10, 10), PLANKMacInputEvent);
        CHECK(CGEventGetFlags(event) & kCGEventFlagMaskShift); CFRelease(event);
        event = sendInput(mapper, 5, key(0xa1, NO, 0, 0), PLANKMacInputEvent);
        CHECK(!(CGEventGetFlags(event) & kCGEventFlagMaskShift)); CFRelease(event);
        event = sendInput(mapper, 5, key(0x41, YES, 0, 0), PLANKMacInputEvent); CFRelease(event);
        event = sendInput(mapper, 5, key(0xa2, YES, 2, 0), PLANKMacInputEvent); CFRelease(event);
        event = sendInput(mapper, 2, packet((uint8_t[]){3, 1}, 2), PLANKMacInputEvent);
        int64_t cleanupNumber = sequence(event); CFRelease(event);
        CHECK([mapper consumeType:1 payload:motion(0, 0, 10, 10) time:1 accept:^BOOL(CGEventRef value) {
            (void)value; CHECK(NO); return YES;
        }] == PLANKMacInputMalformed);
        NSArray *releases = [mapper stopAndCopyReleaseEvents]; CHECK(releases.count == 3);
        CHECK(CGEventGetType((__bridge CGEventRef)releases[0]) == kCGEventKeyUp);
        CHECK(CGEventGetType((__bridge CGEventRef)releases[1]) == kCGEventFlagsChanged);
        CHECK(!(CGEventGetFlags((__bridge CGEventRef)releases[1]) & kCGEventFlagMaskControl));
        CHECK(CGEventGetType((__bridge CGEventRef)releases[2]) == kCGEventRightMouseUp);
        CHECK(sequence((__bridge CGEventRef)releases[2]) == cleanupNumber);
        CHECK([mapper stopAndCopyReleaseEvents].count == 0);
        sendInput(mapper, 1, motion(0, 0, 10, 10), PLANKMacInputStopped);
        mapper = make(source, rectangles[0], pixels[0]);
        for (unsigned kind = 0; kind < 3; ++kind) {
            uint8_t type = kind == 0 ? 1 : kind == 1 ? 2 : 5;
            NSData *data = kind == 0 ? motion(10, 10, 10, 10) : kind == 1 ?
                packet((uint8_t[]){1, 1}, 2) : key(0x41, YES, 0, 0);
            CHECK([mapper consumeType:type payload:data time:now++ accept:^BOOL(CGEventRef value) {
                CHECK(value != NULL); return NO;
            }] == PLANKMacInputDenied);
        }
        event = sendInput(mapper, 2, packet((uint8_t[]){1, 1}, 2), PLANKMacInputEvent);
        cleanupNumber = sequence(event);
        CHECK(CGEventGetLocation(event).x == 0 && CGEventGetLocation(event).y == 0);
        CHECK(CGEventGetIntegerValueField(event, kCGMouseEventClickState) == 1); CFRelease(event);
        NSArray *rollback = [mapper stopAndCopyReleaseEvents];
        CHECK(rollback.count == 1 && CGEventGetType((__bridge CGEventRef)rollback[0]) == kCGEventLeftMouseUp);
        CHECK(sequence((__bridge CGEventRef)rollback[0]) == cleanupNumber);
        CHECK([mapper stopAndCopyReleaseEvents].count == 0);
        // Interleaved buttons must retain independent press identities; a later
        // press cannot replace the number needed by an earlier drag or release.
        mapper = make(source, rectangles[0], pixels[0]);
        event = sendInput(mapper, 5, key(0xa0, YES, 1, 0), PLANKMacInputEvent); CFRelease(event);
        int64_t held[5];
        for (unsigned i = 0; i < 5; ++i) {
            event = sendInput(mapper, 2, packet((uint8_t[]){i + 1, 1}, 2), PLANKMacInputEvent);
            held[i] = sequence(event);
            for (unsigned j = 0; j < i; ++j) CHECK(held[i] != held[j]);
            CHECK(CGEventGetFlags(event) & kCGEventFlagMaskShift); CFRelease(event);
        }
        for (unsigned i = 0; i < 5; ++i) {
            event = sendInput(mapper, 1, motion(i, i, 10, 10), PLANKMacInputEvent);
            CHECK(CGEventGetType(event) == drag[i] && sequence(event) == held[i]);
            CHECK(CGEventGetFlags(event) & kCGEventFlagMaskShift); CFRelease(event);
            event = sendInput(mapper, 2, packet((uint8_t[]){i + 1, 0}, 2), PLANKMacInputEvent);
            CHECK(sequence(event) == held[i]); CFRelease(event);
        }
        CHECK([mapper stopAndCopyReleaseEvents].count == 1); // Shift only.
        // A rejected release leaves the accepted press available for drag and
        // eventual cleanup, without allocating another press identity.
        mapper = make(source, rectangles[0], pixels[0]);
        event = sendInput(mapper, 2, packet((uint8_t[]){1, 1}, 2), PLANKMacInputEvent);
        cleanupNumber = sequence(event); CFRelease(event);
        CHECK([mapper consumeType:2 payload:packet((uint8_t[]){1, 0}, 2) time:now++ accept:^BOOL(CGEventRef value) {
            CHECK(sequence(value) == cleanupNumber); return NO;
        }] == PLANKMacInputDenied);
        event = sendInput(mapper, 1, motion(1, 1, 10, 10), PLANKMacInputEvent);
        CHECK(CGEventGetType(event) == kCGEventLeftMouseDragged && sequence(event) == cleanupNumber); CFRelease(event);
        rollback = [mapper stopAndCopyReleaseEvents];
        CHECK(rollback.count == 1 && sequence((__bridge CGEventRef)rollback[0]) == cleanupNumber);
        CHECK([mapper stopAndCopyReleaseEvents].count == 0);
        mapper = make(source, rectangles[0], pixels[0]);
        mapper.keyRepeatTiming = ^PLANKMacKeyRepeatTiming { return (PLANKMacKeyRepeatTiming){0.25, 0.05}; };
        now = 10000000000;
        event = sendInput(mapper, 5, key(0x41, YES, 0, 0), PLANKMacInputEvent); CFRelease(event);
        uint64_t due = mapper.nextRepeatTime;
        CHECK(due == 10250000000);
        BOOL (^repeatSink)(CGEventRef) = ^BOOL(CGEventRef value) {
            CHECK(CGEventGetType(value) == kCGEventKeyDown);
            CHECK(CGEventGetIntegerValueField(value, kCGKeyboardEventAutorepeat) == 1);
            CHECK(CGEventGetIntegerValueField(value, kCGKeyboardEventKeycode) == 0);
            return YES;
        };
        CHECK([mapper repeatAtTime:due - 1 accept:repeatSink] == PLANKMacInputNoEvent);
        CHECK([mapper repeatAtTime:due accept:repeatSink] == PLANKMacInputEvent);
        CHECK(mapper.nextRepeatTime == due + 50000000);
        now = due + 1;
        event = sendInput(mapper, 5, key(0xa0, YES, 1, 0), PLANKMacInputEvent); CFRelease(event);
        CHECK(mapper.nextRepeatTime == due + 50000000); // modifier doesn't restart delay
        CHECK([mapper repeatAtTime:due + 50000000 accept:^BOOL(CGEventRef value) {
            CHECK(CGEventGetFlags(value) & kCGEventFlagMaskShift); return repeatSink(value);
        }] == PLANKMacInputEvent);
        uint64_t deniedDue = mapper.nextRepeatTime;
        CHECK([mapper repeatAtTime:deniedDue accept:^BOOL(CGEventRef value) { (void)value; return NO; }] == PLANKMacInputDenied);
        CHECK(mapper.nextRepeatTime == deniedDue);
        CHECK([mapper repeatAtTime:deniedDue + 1000000000 accept:repeatSink] == PLANKMacInputEvent);
        CHECK(mapper.nextRepeatTime == deniedDue + 1050000000); // no catch-up burst
        now = deniedDue + 1000000001;
        event = sendInput(mapper, 5, key(0x41, NO, 1, 0), PLANKMacInputEvent); CFRelease(event);
        CHECK(mapper.nextRepeatTime == 0);
        CHECK([mapper repeatAtTime:now accept:repeatSink] == PLANKMacInputNoEvent);
        event = sendInput(mapper, 5, key(0x42, YES, 1, 0), PLANKMacInputEvent); CFRelease(event);
        event = sendInput(mapper, 5, key(0x43, YES, 1, 0), PLANKMacInputEvent); CFRelease(event);
        CHECK([mapper repeatAtTime:mapper.nextRepeatTime accept:^BOOL(CGEventRef value) {
            CHECK(CGEventGetIntegerValueField(value, kCGKeyboardEventKeycode) == 8); return YES;
        }] == PLANKMacInputEvent); // newest held key only
        CHECK([mapper stopAndCopyReleaseEvents].count == 3); // B, C, Shift
        CHECK(mapper.nextRepeatTime == 0);
        CHECK([mapper repeatAtTime:UINT64_MAX accept:repeatSink] == PLANKMacInputStopped);
        CHECK([mapper stopAndCopyReleaseEvents].count == 0);
        for (NSNumber *delay in @[@(NAN), @(INFINITY), @(-1), @1000000]) {
            mapper = make(source, rectangles[0], pixels[0]);
            mapper.keyRepeatTiming = ^PLANKMacKeyRepeatTiming { return (PLANKMacKeyRepeatTiming){delay.doubleValue, 0.05}; };
            event = sendInput(mapper, 5, key(0x41, YES, 0, 0), PLANKMacInputEvent); CFRelease(event);
            CHECK(mapper.nextRepeatTime == 0);
            CHECK([mapper stopAndCopyReleaseEvents].count == 1);
        }
        mapper = make(source, rectangles[0], pixels[0]);
        mapper.keyRepeatTiming = ^PLANKMacKeyRepeatTiming { return (PLANKMacKeyRepeatTiming){0.25, 0}; };
        event = sendInput(mapper, 5, key(0x41, YES, 0, 0), PLANKMacInputEvent); CFRelease(event);
        CHECK(mapper.nextRepeatTime == 0);
        CHECK([mapper stopAndCopyReleaseEvents].count == 1);
        CFRelease(source);
        printf("macos_input_events checks=%u posted_events=0\n", checks);
    }
    return 0;
}
