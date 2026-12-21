// SPDX-License-Identifier: GPL-3.0-or-later
// Production capture owner and real pixel/sample buffers. Replace the hardware
// boundary only. No screen access, live encoder, audio or user input.
#import <Foundation/Foundation.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <VideoToolbox/VideoToolbox.h>
#include <assert.h>
#include <unistd.h>

static unsigned builds, invalidations, submissions, forced;
static bool rejectWrite, ignorePeak;
static NSDictionary *rates;
static CMTime lastPTS;
static OSStatus createEncoder(int32_t width, int32_t height, CFDictionaryRef spec,
                              CFDictionaryRef surface, VTCompressionSessionRef *out) {
    assert(width == 64 && height == 64 && spec && surface);
    ++builds;
    *out = (VTCompressionSessionRef)CFBridgingRetain([NSObject new]);
    return noErr;
}
static OSStatus setProperties(VTCompressionSessionRef session, CFDictionaryRef properties) {
    assert(session);
    NSDictionary *values = (__bridge NSDictionary *)properties;
    if (values.count == 2 && rejectWrite) return kVTPropertyNotSupportedErr;
    rates = values;
    return noErr;
}
static OSStatus copyProperty(VTCompressionSessionRef session, CFStringRef key, CFTypeRef *value) {
    assert(session);
    if (CFEqual(key, kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder))
        *value = CFRetain(kCFBooleanTrue);
    else if (ignorePeak && CFEqual(key, kVTCompressionPropertyKey_DataRateLimits))
        *value = CFBridgingRetain(@[@1, @1]);
    else *value = CFBridgingRetain(rates[(__bridge NSString *)key]);
    return noErr;
}
static OSStatus submit(VTCompressionSessionRef session, CVPixelBufferRef pixel, CMTime pts,
                       CFDictionaryRef options, void (^done)(OSStatus, VTEncodeInfoFlags, CMSampleBufferRef)) {
    assert(session && pixel && done);
    ++submissions;
    if (options && CFDictionaryContainsKey(options, kVTEncodeFrameOptionKey_ForceKeyFrame)) ++forced;
    lastPTS = CMTimeConvertScale(pts, 90000, kCMTimeRoundingMethod_RoundTowardZero);
    // Request recovery, without manufacturing compressed video.
    done(noErr, kVTEncodeInfo_FrameDropped, NULL);
    return noErr;
}
#define VTCompressionSessionCreate(a,w,h,c,s,p,b,d,e,o) createEncoder(w,h,s,p,o)
#define VTCompressionSessionPrepareToEncodeFrames(e) noErr
#define VTCompressionSessionInvalidate(e) (++invalidations)
#define VTSessionSetProperties(e,p) setProperties(e,p)
#define VTSessionCopyProperty(e,k,a,v) copyProperty(e,k,v)
#define VTCompressionSessionEncodeFrameWithOutputHandler(e,p,t,d,o,i,...) submit(e,p,t,o,__VA_ARGS__)
#import "screen-capture.m"

@interface FakeVideo : NSObject
@property BOOL pending, busy;
@end
@implementation FakeVideo
- (void)requestKeyFrame { _pending = YES; }
- (BOOL)beginKeyFrameRequest {
    if (!_pending || _busy) return NO;
    _busy = YES; return YES;
}
- (void)completeKeyFrameRequest { _busy = NO; }
@end

static void frame(PLANKMacScreenCapture *capture, SCFrameStatus status, int64_t tick) {
    CVPixelBufferRef pixel = NULL;
    NSDictionary *options = @{(__bridge NSString *)kCVPixelBufferIOSurfacePropertiesKey: @{}};
    assert(!CVPixelBufferCreate(NULL, 64, 64, kCVPixelFormatType_420YpCbCr10BiPlanarFullRange,
        (__bridge CFDictionaryRef)options, &pixel));
    CMVideoFormatDescriptionRef format = NULL;
    assert(!CMVideoFormatDescriptionCreateForImageBuffer(NULL, pixel, &format));
    CMSampleTimingInfo timing = {kCMTimeInvalid, CMTimeMake(tick, 90000), kCMTimeInvalid};
    CMSampleBufferRef sample = NULL;
    assert(!CMSampleBufferCreateReadyWithImageBuffer(NULL, pixel, format, &timing, &sample));
    NSArray *attachments = (__bridge NSArray *)CMSampleBufferGetSampleAttachmentsArray(sample, true);
    NSMutableDictionary *metadata = attachments.firstObject;
    metadata[SCStreamFrameInfoStatus] = @(status);
    [capture stream:(SCStream *)(id)capture didOutputSampleBuffer:sample ofType:SCStreamOutputTypeScreen];
    CFRelease(sample); CFRelease(format); CFRelease(pixel);
}
static void checkLoginCanvas(void) {
    // Exercise actual SCK configuration objects without requesting any pixels.
    CGSize frame = CGSizeMake(5120, 2160);
    PLANKMacSignInSource login = {1, {3840, 2160}, {{0, 0}, {1920, 1080}}, {{640, 0}, {3840, 2160}}};
    assert(displayStreamConfiguration(frame, frame, NULL));
    assert(!displayStreamConfiguration(frame, login.pixels, NULL));
    assert(!displayStreamConfiguration(frame, frame, &login));
    SCStreamConfiguration *config = displayStreamConfiguration(frame, login.pixels, &login);
    assert(config.width == 5120 && config.height == 2160);
    assert(!config.preservesAspectRatio && CGRectEqualToRect(config.destinationRect, login.contentRect));
    login.pixels = CGSizeMake(2160, 3840);
    login.contentRect = CGRectMake(1952, 0, 1216, 2160);
    config = displayStreamConfiguration(frame, login.pixels, &login);
    assert(config && !config.preservesAspectRatio && CGRectEqualToRect(config.destinationRect, login.contentRect));
    puts("macos_login_canvas=pass geometry_checked=1 capture_started=0");
}

int main(void) {
    alarm(10);
    @autoreleasepool {
        checkLoginCanvas();
        dispatch_queue_t owner = dispatch_queue_create("plank.test.video-recovery", DISPATCH_QUEUE_SERIAL);
        PLANKMacScreenCapture *capture = [PLANKMacScreenCapture new];
        FakeVideo *video = [FakeVideo new];
        dispatch_sync(owner, ^{
            [capture setValue:owner forKey:@"queue"];
            [capture setValue:video forKey:@"video"];
            [capture setValue:@64 forKey:@"width"];
            [capture setValue:@64 forKey:@"height"];
            assert([capture prepareEncoder:50000]);
        });
        // Hot change, partially applied pair and outright rejection.
        for (unsigned i = 0; i < 3; ++i) {
            uint32_t target = 15000 + i * 10000;
            dispatch_semaphore_t ready = dispatch_semaphore_create(0);
            dispatch_sync(owner, ^{
                rejectWrite = i == 2; ignorePeak = i == 1; video.pending = NO;
                [capture setBitrate:target completion:^(uint32_t peak) {
                    assert(peak == 2 * target && builds == i + 1 && invalidations == i);
                    assert(video.pending == (i != 0));
                    assert([rates[(__bridge NSString *)kVTCompressionPropertyKey_AverageBitRate] unsignedIntValue] == target * 1000);
                    NSArray *limits = rates[(__bridge NSString *)kVTCompressionPropertyKey_DataRateLimits];
                    assert(limits.count == 2 && [limits[0] unsignedIntValue] == target * 250 && [limits[1] intValue] == 1);
                    dispatch_semaphore_signal(ready);
                }];
            });
            dispatch_semaphore_wait(ready, DISPATCH_TIME_FOREVER);
        }
        dispatch_sync(owner, ^{
            video.pending = NO;
            [capture refreshIdleVideo]; assert(!submissions);
            frame(capture, SCFrameStatusComplete, 90000);
            assert(submissions == 1 && forced == 0);
            [capture refreshIdleVideo]; assert(submissions == 1); // in flight
        });
        dispatch_sync(owner, ^{
            assert(video.pending);
            frame(capture, SCFrameStatusIdle, 90000);
            [capture setValue:@(clock_gettime_nsec_np(CLOCK_MONOTONIC) - NSEC_PER_SEC) forKey:@"lastCaptureNs"];
            [capture refreshIdleVideo];
            assert(submissions == 2 && forced == 1 && lastPTS.value >= 180000);
        });
        dispatch_sync(owner, ^{
            assert(!video.busy && video.pending);
            [capture refreshIdleVideo]; assert(submissions == 2);
            int64_t recovery = lastPTS.value;
            frame(capture, SCFrameStatusComplete, 90001);
            assert(submissions == 3 && lastPTS.value == recovery + 1);
        });
        dispatch_sync(owner, ^{
            frame(capture, SCFrameStatusBlank, 90002);
            [capture setValue:@0 forKey:@"lastRefreshNs"];
            [capture setValue:@1 forKey:@"lastCaptureNs"];
            [capture refreshIdleVideo]; assert(submissions == 3);
            [capture stopWithCompletion:^{ assert(invalidations == builds); }];
        });
        puts("macos_capture_recovery=pass hot_rate=1 partial_fallback=1 rejected_fallback=1 idle_key=1 blank=1 pts=1");
    }
}
