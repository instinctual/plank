// SPDX-License-Identifier: GPL-3.0-or-later
// Production tap preparation with read-only HAL fixtures. Stop before audio IO:
// no real tap, audio IO, permission prompt or output change occurs.
#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#include <libproc.h>
#include <notify.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#import "../../apps/host/macos/audio-device/output-format.h"
#include <assert.h>

static BOOL outputPresent = YES, muted;
static Float32 outputGain = 0.25f;
static CATapDescription *created;
static NSDictionary *aggregate;
static BOOL expectedClock = YES;
static unsigned clockReads, rateRequests, destroyedTaps, destroyedAggregates;
static unsigned globalListeners, outputListeners;
enum { targetPID = 987654, targetObject = 143 };
static CATapDescription *reported;
static BOOL targetOwned = YES, targetReplaced;
static char testNotification[128];
static uint32_t registerTestNotification(const char *name, int *token, dispatch_queue_t queue, notify_handler_t handler) {
    NSString *expected = [NSString stringWithFormat:@"user.uid.%u.la.instinctual.PLANK.Host.audio-check", getuid()];
    assert(strcmp(name, expected.UTF8String) == 0);
    snprintf(testNotification, sizeof(testNotification), "user.uid.%u.la.instinctual.PLANK.tests.audio-%d", getuid(), getpid());
    return notify_register_dispatch(testNotification, token, queue, handler);
}
static int fakeProcInfo(int pid, int flavor, uint64_t arg, void *buffer, int size) {
    assert(pid == targetPID && flavor == PROC_PIDTBSDINFO && !arg && size == sizeof(struct proc_bsdinfo));
    struct proc_bsdinfo *info = buffer;
    info->pbi_uid = getuid(); info->pbi_ruid = targetOwned ? getuid() : 0;
    return size;
}
static OSStatus fakeGet(AudioObjectID object, const AudioObjectPropertyAddress *address,
                        UInt32 qualifierSize, const void *qualifier, UInt32 *size, void *data) {
    if (address->mSelector == kAudioHardwarePropertyTranslatePIDToProcessObject) {
        assert(object == kAudioObjectSystemObject && qualifierSize == sizeof(pid_t) &&
               *(const pid_t *)qualifier == targetPID && *size == sizeof(AudioObjectID));
        *(AudioObjectID *)data = targetObject;
        return noErr;
    }
    assert(!qualifierSize && !qualifier);
    if (object == targetObject) {
        assert(*size == sizeof(UInt32));
        if (address->mSelector == kAudioProcessPropertyPID) *(pid_t *)data = targetReplaced ? 1 : targetPID;
        else { assert(address->mSelector == kAudioProcessPropertyIsRunningOutput); *(UInt32 *)data = 1; }
        return noErr;
    }
    if (object == 141) {
        assert(address->mSelector == kAudioTapPropertyDescription && *size == sizeof(CFTypeRef));
        if (!reported) return kAudioHardwareUnspecifiedError;
        *(CFTypeRef *)data = CFBridgingRetain(reported); return noErr;
    }
    if (object == 142) {
        assert(address->mSelector == kAudioAggregateDevicePropertyMainSubDevice && *size == sizeof(CFStringRef));
        CFStringRef uid = expectedClock ? CFSTR(PLANK_OUTPUT_DEVICE_UID) : CFSTR("unexpected-clock");
        CFRetain(uid); *(CFStringRef *)data = uid; ++clockReads;
        return noErr;
    }
    if (object == kAudioObjectSystemObject) {
        // A default-device read would make the physical speaker's gain affect
        // PLANK Output. Resolve only the stable virtual-output UID.
        assert(address->mSelector == kAudioHardwarePropertyDeviceForUID && *size == sizeof(AudioValueTranslation));
        AudioValueTranslation *translation = data;
        assert(CFEqual(*(CFStringRef *)translation->mInputData, CFSTR(PLANK_OUTPUT_DEVICE_UID)));
        *(AudioObjectID *)translation->mOutputData = outputPresent ? 42 : 0;
        return noErr;
    }
    assert(object == 42 && address->mScope == kAudioObjectPropertyScopeOutput);
    if (address->mSelector == kAudioDevicePropertyVolumeScalar) {
        assert(*size == sizeof(Float32)); *(Float32 *)data = outputGain;
    } else {
        assert(address->mSelector == kAudioDevicePropertyMute && *size == sizeof(UInt32));
        *(UInt32 *)data = muted;
    }
    return noErr;
}
static Boolean fakeHas(AudioObjectID object, const AudioObjectPropertyAddress *address) {
    assert(object == 42 && address->mScope == kAudioObjectPropertyScopeOutput);
    return address->mElement == kAudioObjectPropertyElementMain &&
        (address->mSelector == kAudioDevicePropertyVolumeScalar || address->mSelector == kAudioDevicePropertyMute);
}
static OSStatus fakeAdd(AudioObjectID object, const AudioObjectPropertyAddress *address,
                        dispatch_queue_t queue, AudioObjectPropertyListenerBlock block) {
    assert(queue && block);
    if (object == kAudioObjectSystemObject) {
        assert(address->mSelector == kAudioHardwarePropertyDevices); ++globalListeners;
    } else {
        assert(object == 42 && address->mScope == kAudioObjectPropertyScopeOutput); ++outputListeners;
    }
    return noErr;
}
static OSStatus fakeRemove(AudioObjectID object, const AudioObjectPropertyAddress *address,
                           dispatch_queue_t queue, AudioObjectPropertyListenerBlock block) {
    assert(queue && block);
    if (object == kAudioObjectSystemObject) {
        assert(address->mSelector == kAudioHardwarePropertyDevices && globalListeners); --globalListeners;
    } else {
        assert(object == 42 && outputListeners); --outputListeners;
    }
    return noErr;
}
static OSStatus fakeCreate(CATapDescription *description, AudioObjectID *tap) {
    assert(tap && !*tap); created = description; *tap = 141;
    return noErr;
}
static OSStatus fakeAggregate(CFDictionaryRef description, AudioObjectID *device) {
    assert(device && !*device); aggregate = [(__bridge NSDictionary *)description copy]; *device = 142;
    return noErr;
}
static OSStatus fakeSet(AudioObjectID object, const AudioObjectPropertyAddress *address,
                        UInt32 qualifierSize, const void *qualifier, UInt32 size, const void *data) {
    assert(object == 142 && address->mSelector == kAudioDevicePropertyNominalSampleRate &&
        !qualifierSize && !qualifier && size == sizeof(Float64) && *(const Float64 *)data == 48000);
    ++rateRequests;
    return kAudioHardwareUnspecifiedError; // end preparation before IO/format setup
}
static OSStatus fakeDestroyTap(AudioObjectID object) {
    assert(object == 141); ++destroyedTaps; return noErr;
}
static OSStatus fakeDestroyAggregate(AudioObjectID object) {
    assert(object == 142); ++destroyedAggregates; return noErr;
}
#define AudioObjectGetPropertyData fakeGet
#define AudioObjectSetPropertyData fakeSet
#define AudioObjectHasProperty fakeHas
#define AudioObjectAddPropertyListenerBlock fakeAdd
#define AudioObjectRemovePropertyListenerBlock fakeRemove
#define AudioHardwareCreateProcessTap fakeCreate
#define AudioHardwareCreateAggregateDevice fakeAggregate
#define AudioHardwareDestroyProcessTap fakeDestroyTap
#define AudioHardwareDestroyAggregateDevice fakeDestroyAggregate
#define proc_pidinfo fakeProcInfo
#define notify_register_dispatch registerTestNotification
#include "../../apps/host/macos/media/audio-tap.m"

@interface TestTap : PLANKMacAudioTap
@property(copy) NSArray<NSNumber *> *allowed;
@end
@implementation TestTap
- (NSArray<NSNumber *> *)ownedAudioProcesses { return _allowed; }
@end

static void exerciseDiagnostic(void) {
    CATapDescription *requested = [[CATapDescription alloc] initWithProcesses:@[@(targetObject)]
        andDeviceUID:@PLANK_OUTPUT_DEVICE_UID withStream:0];
    reported = [[CATapDescription alloc] initWithProcesses:@[] andDeviceUID:@PLANK_OUTPUT_DEVICE_UID withStream:0];
    reported.UUID = requested.UUID; reported.privateTap = YES; reported.processRestoreEnabled = NO;
    TapMembership m = readTapMembership(141, requested, targetPID);
    assert(m.requested == 1 && m.listed == 0 && m.scopeMatches == 1 && m.running == 1);
    reported.processes = @[@(targetObject)];
    assert(readTapMembership(141, requested, targetPID).listed == 1);
    reported.exclusive = YES;
    assert(readTapMembership(141, requested, targetPID).scopeMatches == 0);
    reported = nil;
    m = readTapMembership(141, requested, targetPID);
    assert(m.requested == 1 && m.listed == -1 && m.scopeMatches == -1);
    targetReplaced = YES;
    assert(readTapMembership(141, requested, targetPID).requested == -1);
    targetReplaced = NO; targetOwned = NO;
    assert(readTapMembership(141, requested, targetPID).requested == -1);
    targetOwned = YES;

    PLANKTapBlock block = { .frames = 2, .samples = {-0.5f, 0.25f, 0.2f, -0.75f} };
    TapLevels levels = {0};
    applyOutputGains(&block, 0, 0, &levels);
    assert(levels.frames == 2 && levels.tapPeak == 0.75f && levels.encoderInputPeak == 0);
    block.samples[0] = -0.25f;
    applyOutputGains(&block, 0.5f, 1, &levels);
    assert(levels.frames == 4 && levels.tapPeak == 0.75f && levels.encoderInputPeak == 0.125f);
    assert(block.samples[0] == -0.125f);
    applyOutputGains(&block, 0.5f, 1, NULL);
    assert(block.samples[0] == -0.0625f && levels.frames == 4);
}
@interface DiagnosticTestTap : PLANKMacAudioTap {
@public dispatch_semaphore_t began, ended;
}
@end
@implementation DiagnosticTestTap
- (void)logMembershipForPID:(pid_t)pid phase:(const char *)phase {
    assert(pid == targetPID);
    dispatch_semaphore_signal(strcmp(phase, "start") == 0 ? began : ended);
}
@end

static void exerciseDiagnosticRequest(void) {
    dispatch_queue_t owner = dispatch_queue_create("plank.test.audio-diagnostic", DISPATCH_QUEUE_SERIAL);
    DiagnosticTestTap *tap = [[DiagnosticTestTap alloc] initWithQueue:owner
        sample:^BOOL(CMSampleBufferRef sample) { (void)sample; assert(0); return NO; } failed:^{ assert(0); }];
    assert(tap);
    tap->began = dispatch_semaphore_create(0); tap->ended = dispatch_semaphore_create(0);
    dispatch_sync(owner, ^{ [tap enableDiagnosticRequests]; });
    int writer = NOTIFY_TOKEN_INVALID;
    assert(notify_register_check(testNotification, &writer) == NOTIFY_STATUS_OK);
    assert(notify_set_state(writer, targetPID) == NOTIFY_STATUS_OK);
    assert(notify_post(testNotification) == NOTIFY_STATUS_OK);
    assert(!dispatch_semaphore_wait(tap->began, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
    // The window expires even when the audio callback delivers no buffers.
    assert(!dispatch_semaphore_wait(tap->ended, dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC)));
    assert(notify_cancel(writer) == NOTIFY_STATUS_OK);
    dispatch_sync(owner, ^{ [tap stopWithCompletion:^{}]; });
    dispatch_sync((dispatch_queue_t)[tap valueForKey:@"control"], ^{});
    dispatch_sync(owner, ^{});
}

static void exercise(NSArray<NSNumber *> *allowed, BOOL present, BOOL matchingClock) {
    outputPresent = present; muted = NO; created = nil; aggregate = nil; expectedClock = matchingClock;
    clockReads = rateRequests = destroyedTaps = destroyedAggregates = 0;
    dispatch_queue_t owner = dispatch_queue_create("plank.test.output-tap-owner", DISPATCH_QUEUE_SERIAL);
    TestTap *tap = [[TestTap alloc] initWithQueue:owner sample:^BOOL(CMSampleBufferRef sample) {
        (void)sample; assert(0); return NO;
    } failed:^{ assert(0); }];
    assert(tap); tap.allowed = allowed;
    dispatch_queue_t control = [tap valueForKey:@"control"];
    dispatch_sync(control, ^{ assert(![tap prepare]); });
    dispatch_sync(owner, ^{});
    if (present) {
        assert(created && [created.deviceUID isEqualToString:@PLANK_OUTPUT_DEVICE_UID]);
        assert([created.stream isEqual:@0] && !created.isMixdown && !created.isExclusive);
        assert(created.isPrivate && !created.isProcessRestoreEnabled && created.muteBehavior == CATapUnmuted);
        assert([created.processes isEqual:allowed]);
        assert([aggregate[@kAudioAggregateDeviceMainSubDeviceKey] isEqual:@PLANK_OUTPUT_DEVICE_UID]);
        assert([aggregate[@kAudioAggregateDeviceSubDeviceListKey] isEqual:@[@{
            @kAudioSubDeviceUIDKey: @PLANK_OUTPUT_DEVICE_UID}]]);
        assert(!aggregate[@kAudioAggregateDeviceClockDeviceKey]); // no separate clock overrides the output
        assert([aggregate[@kAudioAggregateDeviceIsPrivateKey] boolValue]);
        assert(![aggregate[@kAudioAggregateDeviceTapAutoStartKey] boolValue]);
        assert(([aggregate[@kAudioAggregateDeviceTapListKey] isEqual:@[@{
            @kAudioSubTapUIDKey: created.UUID.UUIDString, @kAudioSubTapDriftCompensationKey: @YES}]]));
        assert(clockReads == 1 && rateRequests == (matchingClock ? 1u : 0u));
        assert([[tap valueForKey:@"leftGain"] floatValue] == outputGain);
        assert([[tap valueForKey:@"rightGain"] floatValue] == outputGain);
        muted = YES;
        dispatch_sync(control, ^{ [tap refreshOutputVolume]; }); dispatch_sync(owner, ^{});
        assert([[tap valueForKey:@"leftGain"] floatValue] == 0);
        assert([[tap valueForKey:@"rightGain"] floatValue] == 0);
    } else {
        assert(!created && !aggregate && !clockReads && !rateRequests && !outputListeners);
        assert([[tap valueForKey:@"leftGain"] floatValue] == 0);
    }
    dispatch_sync(owner, ^{ [tap stopWithCompletion:^{}]; });
    dispatch_sync(control, ^{}); dispatch_sync(owner, ^{});
    assert(!globalListeners && !outputListeners);
    assert(destroyedTaps == (present ? 1u : 0u) && destroyedAggregates == (present ? 1u : 0u));
}
int main(void) { @autoreleasepool {
    exerciseDiagnostic();
    exerciseDiagnosticRequest();
    exercise(@[@101, @102], YES, YES);
    exercise(@[], YES, YES); // Empty allowlist must remain inclusive, never a global tap.
    exercise(@[@101], YES, NO); // A different clock must fail and release partial resources.
    exercise(@[@101], NO, YES);
    // Even a stopped callback must silence the aggregate's virtual output.
    TapInput input; PLANKTapBufferInit(&input.buffer); atomic_store(&input.buffer.stopped, true);
    float samples[8]; for (unsigned i = 0; i < 8; ++i) samples[i] = 0.5f;
    AudioBufferList output = {1, {{2, sizeof(samples), samples}}};
    assert(receive(142, NULL, NULL, NULL, &output, NULL, &input) == noErr);
    for (unsigned i = 0; i < 8; ++i) assert(samples[i] == 0);
    puts("output_tap_device_scope_clock_unmuted_allowlist_fixed_gain_missing_device=pass real_hal=0");
} }
