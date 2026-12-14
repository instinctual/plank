// SPDX-License-Identifier: GPL-3.0-or-later
#import "native-input.h"

@implementation PLANKMacNativeInput {
    PlankTransportNativeEndpoint *_endpoint;
    PLANKMacAuthenticationSession *_sessions;
    PLANKMacStreamLease *_lease;
    PLANKMacInputEvents *_events;
    BOOL (^_validity)(void);
    void (^_deliver)(CGEventRef, BOOL);
    BOOL _stopped, _transportFailed;
}
- (instancetype)init { return nil; }
- (instancetype)initWithEndpoint:(PlankTransportNativeEndpoint *)endpoint
                        sessions:(PLANKMacAuthenticationSession *)sessions
                           lease:(PLANKMacStreamLease *)lease
                          events:(PLANKMacInputEvents *)events
                        validity:(BOOL (^)(void))validity
                         deliver:(void (^)(CGEventRef, BOOL))deliver {
    if (!endpoint || !sessions || !lease || !events || !validity || !deliver) return nil;
    self = [super init];
    if (self) {
        _endpoint = endpoint; _sessions = sessions; _lease = lease; _events = events;
        _validity = [validity copy]; _deliver = [deliver copy];
    }
    return self;
}
- (uint32_t)transportState {
    return plank_transport_native_endpoint_state(_endpoint);
}
// Check the endpoint only after the lease, permissions and topology. A real
// denial must never be reclassified by a later, unrelated transport failure.
- (BOOL)transportReady {
    uint32_t state = [self transportState];
    _transportFailed = state == PLANK_TRANSPORT_STATE_FAILED;
    return state == PLANK_TRANSPORT_STATE_READY;
}
- (BOOL)authorizedForInput {
    PLANKMacAccountIdentity identity = {0};
    return [_sessions authorizeStreamLease:_lease identity:&identity] && _validity() && [self transportReady];
}
- (PLANKMacInputResult)finishInput:(PLANKMacInputResult)result {
    if (result == PLANKMacInputDenied || result == PLANKMacInputStopped) _stopped = YES;
    return result == PLANKMacInputDenied && _transportFailed ? PLANKMacInputTransportFailed : result;
}
- (PLANKMacInputResult)consumeType:(uint8_t)type payload:(NSData *)payload time:(uint64_t)time {
    if (_stopped) return PLANKMacInputStopped;
    if (![self authorizedForInput]) return [self finishInput:PLANKMacInputDenied];
    // Event construction is outside the auth lock. Recheck authority immediately
    // before bounded delivery, linearized with end/revoke. No event queue/retry.
    PLANKMacInputResult result = [_events consumeType:type payload:payload time:time accept:^BOOL(CGEventRef event) {
        return [self deliverAuthorized:event userActivity:YES];
    }];
    return [self finishInput:result];
}
- (BOOL)deliverAuthorized:(CGEventRef)event userActivity:(BOOL)userActivity {
    __block BOOL delivered = NO;
    [_sessions performWithStreamLease:_lease action:^{
        if (self->_validity() && [self transportReady]) {
            self->_deliver(event, userActivity); delivered = YES;
        }
    }];
    return delivered;
}
- (uint64_t)nextRepeatTime { return _stopped ? 0 : _events.nextRepeatTime; }
- (PLANKMacInputResult)repeatAtTime:(uint64_t)time {
    if (_stopped) return PLANKMacInputStopped;
    if (![self authorizedForInput]) return [self finishInput:PLANKMacInputDenied];
    PLANKMacInputResult result = [_events repeatAtTime:time accept:^BOOL(CGEventRef event) {
        return [self deliverAuthorized:event userActivity:NO];
    }];
    return [self finishInput:result];
}
- (NSUInteger)stop {
    _stopped = YES;
    NSArray *events = [_events stopAndCopyReleaseEvents];
    __block NSUInteger count = 0;
    for (id event in events) {
        // Each release rechecks the current authority; stop cannot clear a key
        // in a new session merely because it was held in a previous session.
        if (![_sessions performWithStreamLease:_lease action:^{
            if (self->_validity()) {
                self->_deliver((__bridge CGEventRef)event, NO); ++count;
            }
        }]) break;
    }
    return count;
}
@end
