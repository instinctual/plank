// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#import "https-auth-server.h"
#import "preview-session.h"

// A graphical Host's actual control + A/V/input runtime, not a test server.
// The supervisor/agent supplies an admission-bound graphical snapshot. Only
// authenticated launch starts media; one stream may exist at a time.
// Certificate paths must name the SAME identity supplied to HTTPS and belong
// to this role. Never give a desktop agent the machine coordinator's private key.
// Factories permit non-posting/synthetic qualification without a second launch
// implementation; the application supplies ScreenCapture and QuartzInput.
@interface PLANKMacHostRuntime : NSObject
// Optional administrator-owned localhost metrics policy, set before start.
@property(copy) NSDictionary *metricsConfiguration;
// Optional desktop-only mode preparation, configured before start. Called on
// the auth lane with a cancellation/authority predicate; must finish boundedly.
@property(copy) BOOL (^prepareDisplay)(unsigned width, unsigned height, unsigned scale, NSString *encodingMode, BOOL (^valid)(void));
// Restore only a previously owned virtual display, never an active stream or
// a physical display. Configured before start; same bounded auth lane.
@property(copy) BOOL (^recoverDisplay)(BOOL (^valid)(void));
// Paired with prepareDisplay only for the opt-in display mirroring policy.
// Called after drain or preparation. Complete exactly once, even after the
// caller's seven-second wait expires. After 30 seconds without completion,
// the graphical worker exits with the reservation held for process cleanup.
// The second result requires a restored, identity-checked local display; a
// headless owner must remain available for topology-before-display reconnects.
@property(copy) void (^releaseDisplay)(void (^completion)(BOOL restored, BOOL localDisplay));
// A mirrored virtual output is process-owned on supported macOS versions.
// Once its final display lease is restored, close admission before asking the
// graphical owner to drain and exit. Not called for an active/replacement lease.
// Invoked without the runtime lock or a display reservation; configure before start.
@property(copy) void (^retireDisplayOwner)(void);
- (instancetype)initWithIdentity:(SecIdentityRef)identity
                       authority:(NSData *)authority
                     information:(PLANKMacServerInformation *)information
                        snapshot:(PLANKMacGraphicalSnapshot)snapshot
                        topology:(NSDictionary *(^)(void))topology
                         address:(NSString *)address
         idleTimeoutMilliseconds:(uint32_t)idleTimeoutMilliseconds
                     certificate:(NSString *)certificate privateKey:(NSString *)privateKey
                         capture:(id<PLANKMacPreviewCapture> (^)(void))capture
                           input:(id<PLANKMacInputDevice> (^)(void))input;
// Start exactly once, after machine admission. Port zero is for qualification.
- (BOOL)startOnPort:(uint16_t)port ready:(void (^)(uint16_t))ready failed:(void (^)(void))failed;
// Immediately closes launch admission. Completion waits for authentication,
// capture, encoder, input receiver and native endpoint destruction. No main-
// thread wait and no fixed delay in place of completion. Safe to call repeatedly.
- (void)stopWithCompletion:(void (^)(void))completion;
@end
