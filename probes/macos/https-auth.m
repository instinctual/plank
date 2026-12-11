// SPDX-License-Identifier: GPL-3.0-or-later
// Loopback-only, 60-second qualification executable; not an installed service.
#import "https-auth-server.h"
#import "graphical-authority.h"
#import "fixed-capture.h"
#include <sys/resource.h>
#include <unistd.h>
#include <signal.h>
#include <stdatomic.h>
#ifdef PLANK_MAC_PREVIEW_TEST
#import "host-runtime.h"
#import "screen-capture.h"
#endif

#if defined(PLANK_MAC_PREVIEW_TEST) && defined(PLANK_SYNTHETIC_AUTH_TEST)
#import "macos-fake-input.h"
static BOOL testScreenAllowed = YES, testInputAllowed = YES;
@interface PLANKNoPixelCapture : NSObject <PLANKMacPreviewCapture>
@end
@implementation PLANKNoPixelCapture
- (BOOL)available { return testScreenAllowed; }
- (void)startWithTopology:(NSDictionary *)topology bitrate:(uint32_t)bitrate video:(PLANKMacNativeVideo *)video
                   audio:(PLANKMacNativeAudio *)audio
    queue:(dispatch_queue_t)queue started:(void (^)(uint32_t))started failed:(void (^)(void))failed {
    (void)topology; (void)video; (void)audio; (void)queue; (void)failed; started(bitrate * 2);
}
- (void)setBitrate:(uint32_t)bitrate completion:(void (^)(uint32_t))completion { completion(bitrate * 2); }
- (void)stopWithCompletion:(void (^)(void))completion { completion(); }
@end
#endif

#ifdef PLANK_SYNTHETIC_AUTH_TEST
// Linked ONLY into the synthetic test executable, never the real verifier.
PLANKMacAuthenticationResult PLANKMacVerifyAccountIsolated(
        NSString *name, NSMutableData *password, PLANKMacAccountIdentity *identity) {
    memset(identity, 0, sizeof(*identity));
    BOOL accepted = [name isEqual:@"synthetic"] && password.length == 4 && !memcmp(password.bytes, "test", 4);
    [password resetBytesInRange:NSMakeRange(0, password.length)];
    if (!accepted) return PLANKMacAuthenticationDenied;
    *identity = (PLANKMacAccountIdentity){123, {1}};
    return PLANKMacAuthenticationVerified;
}
#endif

int main(int argc, const char *argv[]) {
#ifndef PLANK_SYNTHETIC_AUTH_TEST
    if (argc == 2 && !strcmp(argv[1], PLANK_MAC_ACCOUNT_WORKER_ARGUMENT)) return PLANKMacAccountWorkerMain();
#endif
    struct rlimit noCore = {0, 0};
    if (setrlimit(RLIMIT_CORE, &noCore)) return 2;
    alarm(65);
    unsigned fixtureLifetime = 60;
    @autoreleasepool {
        PLANKMacGraphicalAuthority *authority = [[PLANKMacGraphicalAuthority alloc] initWithPhase:PLANKMacScopeDesktop];
        if (argc == 1) {
            PLANKMacGraphicalIdentity before = [authority snapshot];
            [authority revoke];
            PLANKMacGraphicalIdentity after = [authority snapshot];
            printf("macos_desktop_authority active=%d revocation_pass=%d\n", before.active, !after.active);
            return after.active ? 1 : 0;
        }
#if defined(PLANK_MAC_PREVIEW_TEST) && defined(PLANK_SYNTHETIC_AUTH_TEST)
        if (argc == 3) {
            testScreenAllowed = strcmp(argv[2], "screen-denied") != 0;
            testInputAllowed = strcmp(argv[2], "input-denied") != 0;
            if (!strcmp(argv[2], "display-lease")) { fixtureLifetime = 85; alarm(90); } // Exercise the real 60s lease plus TLS setup.
            else if (testScreenAllowed && testInputAllowed) return 2;
        } else
#endif
        if (argc != 2) return 2;
        // Create an in-memory identity directly with Apple's supported API.
        // No PKCS#12 importer, keychain insertion or trust-store modification.
        NSString *directory = [NSString stringWithUTF8String:argv[1]];
        NSData *machineAuthority = [NSData dataWithContentsOfFile:[directory stringByAppendingPathComponent:@"authority.der"]];
        NSData *certificateBytes = [NSData dataWithContentsOfFile:[directory stringByAppendingPathComponent:@"cert.der"]];
        NSMutableData *keyBytes = [[NSData dataWithContentsOfFile:[directory stringByAppendingPathComponent:@"key.der"]] mutableCopy];
        if (!certificateBytes || !keyBytes) return 2;
        SecCertificateRef certificate = SecCertificateCreateWithData(NULL, (__bridge CFDataRef)certificateBytes);
        NSDictionary *attributes = @{(__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeRSA,
            (__bridge id)kSecAttrKeyClass: (__bridge id)kSecAttrKeyClassPrivate};
        SecKeyRef key = SecKeyCreateWithData((__bridge CFDataRef)keyBytes, (__bridge CFDictionaryRef)attributes, NULL);
        [keyBytes resetBytesInRange:NSMakeRange(0, keyBytes.length)];
        SecIdentityRef identity = certificate && key ? SecIdentityCreate(NULL, certificate, key) : NULL;
        if (key) CFRelease(key);
        if (certificate) CFRelease(certificate);
        if (!identity) { puts("macos_https_identity_create=failed"); return 2; }
#ifdef PLANK_SYNTHETIC_AUTH_TEST
        __block atomic_bool scopeActive = true;
        PLANKMacGraphicalSnapshot snapshot = ^{ return (PLANKMacGraphicalIdentity){atomic_load(&scopeActive), 1, {123, {1}}, PLANKMacScopeDesktop}; };
#else
        PLANKMacGraphicalSnapshot snapshot = ^{ return [authority snapshot]; };
#endif
#ifdef PLANK_SYNTHETIC_AUTH_TEST
        __block unsigned desktopWidth = 3840, desktopHeight = 2160;
        __block unsigned desktopScale = 2;
        __block NSString *encodingMode = @"hevc-10-420-videotoolbox";
        NSString *recoveryMode = NSProcessInfo.processInfo.environment[@"PLANK_TEST_RECOVERY"];
        __block BOOL topologyReady = recoveryMode == nil;
        __block NSTimeInterval topologyReadyAt = 0;
        NSDictionary *(^topology)(void) = ^{
            if (!topologyReady || NSProcessInfo.processInfo.systemUptime < topologyReadyAt) return (NSDictionary *)nil;
            return PLANKMacFixedCaptureDescription(@"98454815-80ab-4a88-b187-92f59353afca", @"cgdisplay:42",
                desktopWidth, desktopHeight, CGRectMake(-1920, 0, desktopWidth / desktopScale, desktopHeight / desktopScale), encodingMode);
        };
#else
        PLANKMacFixedCapture *capture = [PLANKMacFixedCapture new];
        NSDictionary *(^topology)(void) = ^{ return [capture snapshot]; };
#endif
        // Explicit synthetic workstation metadata, even for the real-account
        // test. Never publish the developer's machine name or hardware UUID.
        PLANKMacServerInformation *information = [[PLANKMacServerInformation alloc]
            initWithName:@"PLANK Mac qualification" workstationUUID:
                [[NSUUID alloc] initWithUUIDString:@"f92140f5-8740-4b3b-82f7-74db5353de27"]
            version:@"macos-host-qualification"];
#ifdef PLANK_MAC_PREVIEW_TEST
        // Qualification uses the actual Host assembly, with an explicit
        // loopback address and synthetic devices only in the synthetic build.
        PLANKMacHostRuntime *runtime = [[PLANKMacHostRuntime alloc] initWithIdentity:identity authority:machineAuthority
            information:information snapshot:snapshot topology:topology address:@"127.0.0.1"
            idleTimeoutMilliseconds:10000
            certificate:[directory stringByAppendingPathComponent:@"cert.pem"]
            privateKey:[directory stringByAppendingPathComponent:@"key.pem"]
            capture:^id<PLANKMacPreviewCapture> {
#ifdef PLANK_SYNTHETIC_AUTH_TEST
                return [PLANKNoPixelCapture new];
#else
                return [PLANKMacScreenCapture new];
#endif
            } input:^id<PLANKMacInputDevice> {
#ifdef PLANK_SYNTHETIC_AUTH_TEST
                PLANKFakeInput *input = [PLANKFakeInput new];
                input.availableFlag = testInputAllowed;
                return input;
#else
                return [PLANKMacQuartzInput new];
#endif
            }];
#ifdef PLANK_SYNTHETIC_AUTH_TEST
        __weak PLANKMacHostRuntime *weakRuntime = runtime;
        NSString *displayProbe = NSProcessInfo.processInfo.environment[@"PLANK_TEST_DISPLAY_TRANSACTION"];
        BOOL (^lockAvailable)(void) = ^BOOL {
            if (!displayProbe) return YES;
            dispatch_semaphore_t acquired = dispatch_semaphore_create(0);
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                // Exercise the actual admission lock from another queue while
                // the real runtime invokes its slow display provider.
                BOOL rejected = ![weakRuntime startOnPort:0 ready:^(uint16_t port) { (void)port; } failed:nil];
                if (rejected) dispatch_semaphore_signal(acquired);
            });
            return dispatch_semaphore_wait(acquired, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0;
        };
        __block unsigned restorationCount = 0, preparationCount = 0;
        runtime.releaseDisplay = ^(void (^completion)(BOOL, BOOL)) {
            if (!lockAvailable()) {
                puts("display_lock_held_during_restore=1"); fflush(stdout); completion(NO, NO); return;
            }
            restorationCount++;
            if ([displayProbe isEqual:@"stalled"]) {
                // Simulate WindowServer blocking the graphical queue. Drop
                // the callback too, so only the runtime can enforce its deadline.
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSData data] writeToFile:[directory stringByAppendingPathComponent:@"display-restoring"] atomically:YES];
                    [NSThread sleepForTimeInterval:60];
                });
                return;
            }
            void (^restore)(void) = ^{
                BOOL headless = [displayProbe isEqual:@"headless"];
                if (!headless) { desktopWidth = 1920; desktopHeight = 1080; desktopScale = 1; }
                puts("macos_display_released"); fflush(stdout); completion(YES, !headless);
            };
            if ([displayProbe isEqual:@"late"] && restorationCount == 1) {
                [[NSData data] writeToFile:[directory stringByAppendingPathComponent:@"display-restoring"] atomically:YES];
                // Real seven-second runtime timeout, then a late main-queue
                // success. No accelerated clock or alternate runtime path.
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 9*NSEC_PER_SEC), dispatch_get_main_queue(), restore);
            } else restore();
        };
        runtime.prepareDisplay = ^BOOL(unsigned width, unsigned height, unsigned scale, NSString *mode, BOOL (^valid)(void)) {
            if (!valid() || !((width == 1920 && height == 1080) || (width == 3840 && height == 2160) ||
                              (width == 3420 && height == 2214))) return NO;
            if (!lockAvailable()) return NO;
            if ([displayProbe isEqual:@"retry"] && preparationCount++ == 0) return NO;
            if ([displayProbe isEqual:@"cancel"]) {
                [[NSData data] writeToFile:[directory stringByAppendingPathComponent:@"display-entered"] atomically:YES];
                while (valid()) usleep(10000);
                puts("display_cancelled_without_lock_wait=1"); fflush(stdout);
                return NO;
            }
            desktopWidth = width; desktopHeight = height; desktopScale = scale;
            encodingMode = mode;
            return valid();
        };
#endif
#else
        PLANKMacAuthenticationSession *sessions = [[PLANKMacAuthenticationSession alloc] initWithGraphicalSnapshot:snapshot];
        PLANKMacHTTPSAuthServer *server = [[PLANKMacHTTPSAuthServer alloc] initWithIdentity:identity authority:machineAuthority
            sessions:sessions information:information topology:topology launch:nil];
#ifdef PLANK_SYNTHETIC_AUTH_TEST
        __block unsigned recoveryAttempts = 0;
        if (recoveryMode) server.recoverTopology = ^BOOL(BOOL (^valid)(void)) {
            if (!valid()) abort();
            puts("macos_recovery_called"); fflush(stdout);
            recoveryAttempts++;
            if ([recoveryMode isEqual:@"revoked"]) scopeActive = NO;
            if ([recoveryMode isEqual:@"timeout"]) {
                // Test-only stalled provider: the real request deadline must
                // revoke authority while the network queue remains responsive.
                while (valid()) usleep(10000);
                puts("macos_recovery_cancelled"); fflush(stdout);
            }
            topologyReady = [@[@"success", @"settling", @"unsettled"] containsObject:recoveryMode];
            if ([recoveryMode isEqual:@"retry"]) topologyReady = recoveryAttempts > 1;
            if ([recoveryMode isEqual:@"settling"]) topologyReadyAt = NSProcessInfo.processInfo.systemUptime + .2;
            if ([recoveryMode isEqual:@"unsettled"]) topologyReadyAt = NSProcessInfo.processInfo.systemUptime + 60;
            return topologyReady && valid();
        };
#endif
#endif
        CFRelease(identity);
        void (^ready)(uint16_t) = ^(uint16_t port) {
            printf("macos_https_auth_ready port=%u desktop_active=%d\n", port, snapshot().active);
            fflush(stdout);
        };
        uint16_t listenPort = 0;
#ifdef PLANK_SYNTHETIC_AUTH_TEST
        // Cross-UID handoff fixture only. Always loopback; no installed job,
        // real credentials, persistent account or graphical session involved.
        NSString *requestedPort = NSProcessInfo.processInfo.environment[@"PLANK_TEST_LISTEN_PORT"];
        if (requestedPort) {
            unsigned long long value = 0; NSScanner *scanner = [NSScanner scannerWithString:requestedPort];
            if (![scanner scanUnsignedLongLong:&value] || !scanner.isAtEnd || value > UINT16_MAX) return 2;
            listenPort = (uint16_t)value;
        }
#endif
        void (^stop)(void) = ^{
#ifdef PLANK_MAC_PREVIEW_TEST
            [runtime stopWithCompletion:^{ puts("macos_host_runtime_drained=1"); exit(0); }];
#else
            [server stopWithCompletion:^{ exit(0); }];
#endif
        };
#if defined(PLANK_MAC_PREVIEW_TEST) && defined(PLANK_SYNTHETIC_AUTH_TEST)
        if (NSProcessInfo.processInfo.environment[@"PLANK_TEST_DISPLAY_RETIREMENT"]) {
            runtime.retireDisplayOwner = ^{
                if (!lockAvailable()) { puts("display_lock_held_during_retirement=1"); fflush(stdout); exit(3); }
                puts("macos_display_owner_retiring=1"); fflush(stdout);
                [[NSData data] writeToFile:[directory stringByAppendingPathComponent:@"display-retiring"] atomically:YES];
                // Match production: enqueue normal drain immediately. Retry
                // tests cannot rely on an artificial shutdown grace period.
                dispatch_async(dispatch_get_main_queue(), stop);
            };
        }
#endif
#ifdef PLANK_MAC_PREVIEW_TEST
        if (![runtime startOnPort:listenPort ready:ready failed:^{ exit(2); }]) return 2;
#else
        if (![server startOnAddress:@"127.0.0.1" port:listenPort ready:ready failed:^{ exit(2); }]) return 2;
#endif
        signal(SIGTERM, SIG_IGN);
        dispatch_source_t termination = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(termination, stop);
        dispatch_resume(termination);
#ifdef PLANK_SYNTHETIC_AUTH_TEST
        // Test-only retirement while HTTPS is still reachable. No production
        // signal handler, network command or real graphical mutation is added.
        signal(SIGUSR1, SIG_IGN);
        dispatch_source_t retirement = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(retirement, ^{
            atomic_store(&scopeActive, false);
            puts("macos_https_auth_retired=1"); fflush(stdout);
        });
        dispatch_resume(retirement);
#endif
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, fixtureLifetime * NSEC_PER_SEC), dispatch_get_main_queue(), stop);
        // Aqua notifications and the authority watcher require the main run loop.
        [[NSRunLoop mainRunLoop] run];
    }
}
