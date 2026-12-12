// SPDX-License-Identifier: GPL-3.0-or-later
// Synthetic protocol-state tests: no network, Open Directory or real credentials.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <assert.h>
#include <unistd.h>
#include <dispatch/dispatch.h>
#import "authentication-session.h"

static PLANKMacGraphicalIdentity desktop = {true, 1, {123, {1}}, PLANKMacScopeDesktop};
static unsigned verifications;
static unsigned checks;
static dispatch_semaphore_t verificationEntered, verificationRelease;
#define CHECK(value) do { assert((value)); ++checks; } while (0)

PLANKMacAuthenticationResult PLANKMacVerifyAccountIsolated(
        NSString *name, NSMutableData *password, PLANKMacAccountIdentity *output) {
    ++verifications;
    [password resetBytesInRange:NSMakeRange(0, password.length)];
    if ([name hasPrefix:@"retire"]) desktop.active = false;
    if ([name isEqualToString:@"retire-denied"]) return PLANKMacAuthenticationDenied;
    if ([name isEqualToString:@"retire-unavailable"]) return PLANKMacAuthenticationUnavailable;
    if ([name isEqualToString:@"invalid-password"]) return PLANKMacAuthenticationDenied;
    if ([name isEqualToString:@"unavailable"]) return PLANKMacAuthenticationUnavailable;
    *output = (PLANKMacAccountIdentity){123, {1}};
    if ([name isEqualToString:@"wrong-owner"]) output->uid = 456;
    if ([name isEqualToString:@"root"]) output->uid = 0;
    if ([name isEqualToString:@"phase-change"]) desktop.phase = PLANKMacScopeDesktop;
    if ([name isEqualToString:@"replace"]) ++desktop.generation;
    if ([name isEqualToString:@"blocked"]) {
        dispatch_semaphore_signal(verificationEntered);
        dispatch_semaphore_wait(verificationRelease, DISPATCH_TIME_FOREVER);
    }
    return PLANKMacAuthenticationVerified;
}

static NSDictionary *respond(PLANKMacAuthenticationSession *sessions, NSData *peer, NSString *id) {
    NSMutableData *password = [NSMutableData dataWithBytes:"test" length:4];
    NSDictionary *response = [sessions respondForPeer:peer conversation:id password:password];
    static const unsigned char empty[4] = {0};
    CHECK(!memcmp(password.bytes, empty, 4));
    return response;
}

static void handoffCases(NSData *peer, NSData *other) {
    PLANKMacGraphicalIdentity scopes[] = {
        {true, 100, {0, {0}}, PLANKMacScopeSignIn},
        {true, 101, {123, {1}}, PLANKMacScopeDesktop}
    };
    for (unsigned phase = 0; phase < 2; ++phase) {
        desktop = scopes[phase];
        PLANKMacAuthenticationSession *sessions = [[PLANKMacAuthenticationSession alloc]
            initWithGraphicalSnapshot:^{ return desktop; }];
        NSDictionary *start = [sessions startForPeer:peer username:@"test"];
        NSString *oldToken = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
        PLANKMacStreamLease *lease = [sessions claimToken:oldToken peer:peer];
        CHECK(lease && [sessions activateStreamLease:lease]);
        start = [sessions startForPeer:peer username:@"test"];
        unsigned previous = verifications;
        desktop = (PLANKMacGraphicalIdentity){0};
        PLANKMacAccountIdentity identity = {0};
        // Media/watchdog validation may prune the conversation before its
        // response arrives. Retirement must still be retryable, with no grant.
        CHECK(![sessions authorizeStreamLease:lease identity:&identity]);
        CHECK(![sessions hasStreamLease] && lease.transportToken == nil);
        CHECK([[sessions valueForKey:@"pending"] count] == 0);
        CHECK([[sessions startForPeer:peer username:@"test"][@"state"] isEqual:@"busy"]);
        NSDictionary *reply = respond(sessions, peer, start[@"conversation_id"]);
        CHECK([reply[@"state"] isEqual:@"busy"] && !reply[@"session_token"]);
        CHECK(verifications == previous);
        CHECK([[sessions valueForKey:@"tokens"] count] == 0);
        // Structural errors remain errors even while the worker is retiring.
        CHECK([[sessions startForPeer:peer username:@""][@"state"] isEqual:@"denied"]);
        CHECK([respond(sessions, other, @"malformed")[@"state"] isEqual:@"denied"]);

        desktop = scopes[1 - phase];
        CHECK(![sessions authorizeToken:oldToken peer:peer identity:&identity]);
        CHECK(![sessions authorizeStreamLease:lease identity:&identity]);
        CHECK([respond(sessions, peer, start[@"conversation_id"])[@"state"] isEqual:@"denied"]);
        start = [sessions startForPeer:peer username:@"test"];
        CHECK([respond(sessions, other, start[@"conversation_id"])[@"state"] isEqual:@"denied"]);
        reply = respond(sessions, peer, start[@"conversation_id"]);
        CHECK([reply[@"state"] isEqual:@"authenticated"]);
        CHECK([reply[@"desktop_stage"] isEqual:(phase ? @"greeter" : @"desktop")]);
        CHECK([sessions authorizeToken:reply[@"session_token"] peer:peer identity:&identity]);
        CHECK([respond(sessions, peer, start[@"conversation_id"])[@"state"] isEqual:@"denied"]);
        [sessions revokeAll];
    }
    for (NSString *name in @[@"retire", @"retire-unavailable", @"retire-denied"]) {
        desktop = scopes[0];
        PLANKMacAuthenticationSession *sessions = [[PLANKMacAuthenticationSession alloc]
            initWithGraphicalSnapshot:^{ return desktop; }];
        NSDictionary *start = [sessions startForPeer:peer username:name];
        NSDictionary *reply = respond(sessions, peer, start[@"conversation_id"]);
        CHECK([reply[@"state"] isEqual:([name isEqual:@"retire-denied"] ? @"denied" : @"busy")]);
        CHECK(!reply[@"session_token"] && [[sessions valueForKey:@"tokens"] count] == 0);
        CHECK(![[sessions valueForKey:@"verifying"] boolValue]);
    }
    // The existing same-scope revokeAll test remains terminal. A concurrent
    // revoke caused by OS handoff must instead defer, and still issue no token.
    desktop = scopes[0];
    PLANKMacAuthenticationSession *sessions = [[PLANKMacAuthenticationSession alloc]
        initWithGraphicalSnapshot:^{ return desktop; }];
    verificationEntered = dispatch_semaphore_create(0);
    verificationRelease = dispatch_semaphore_create(0);
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    NSDictionary *start = [sessions startForPeer:peer username:@"blocked"];
    __block NSDictionary *late;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        NSMutableData *password = [NSMutableData dataWithBytes:"test" length:4];
        late = [sessions respondForPeer:peer conversation:start[@"conversation_id"] password:password];
        dispatch_semaphore_signal(finished);
    });
    CHECK(dispatch_semaphore_wait(verificationEntered, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)) == 0);
    desktop = (PLANKMacGraphicalIdentity){0};
    [sessions revokeAll];
    dispatch_semaphore_signal(verificationRelease);
    CHECK(dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)) == 0);
    CHECK([late[@"state"] isEqual:@"busy"] && !late[@"session_token"]);
    CHECK([[sessions valueForKey:@"tokens"] count] == 0);
}

int main(void) {
    alarm(15);
    @autoreleasepool {
        NSData *peer = [NSData dataWithBytes:"abcd" length:4];
        NSData *other = [NSData dataWithBytes:"efgh" length:4];
        PLANKMacAuthenticationSession *sessions = [[PLANKMacAuthenticationSession alloc]
            initWithGraphicalSnapshot:^{ return desktop; }];
        CHECK(sessions != nil);
        CHECK([[sessions startForPeer:[NSData data] username:@"test"][@"state"] isEqual:@"denied"]);
        CHECK([[sessions startForPeer:peer username:@""][@"state"] isEqual:@"denied"]);
        NSDictionary *start = [sessions startForPeer:peer username:@"test"];
        CHECK([start[@"state"] isEqual:@"challenge"]);
        CHECK([start[@"conversation_id"] length] == 44);
        CHECK([start[@"messages"][0][@"style"] intValue] == 1);
        CHECK([NSJSONSerialization isValidJSONObject:start]);
        CHECK([respond(sessions, other, start[@"conversation_id"])[@"state"] isEqual:@"denied"]);
        CHECK(verifications == 0);
        NSDictionary *success = respond(sessions, peer, start[@"conversation_id"]);
        CHECK([success[@"state"] isEqual:@"authenticated"]);
        CHECK([success[@"desktop_stage"] isEqual:@"desktop"]);
        NSString *token = success[@"session_token"];
        CHECK(token.length == 44 && [NSJSONSerialization isValidJSONObject:success]);
        CHECK([respond(sessions, peer, start[@"conversation_id"])[@"state"] isEqual:@"denied"]);
        CHECK(verifications == 1);
        NSDictionary *unavailable = [sessions startForPeer:peer username:@"unavailable"];
        CHECK([respond(sessions, peer, unavailable[@"conversation_id"])[@"state"] isEqual:@"busy"]);
        CHECK(verifications == 2);
        // Temporary verifier failure neither grants a token nor revokes an
        // existing verified setup, and its consumed challenge cannot replay.
        CHECK([respond(sessions, peer, unavailable[@"conversation_id"])[@"state"] isEqual:@"denied"]);
        PLANKMacAccountIdentity identity = {0};
        CHECK([sessions authorizeToken:token peer:peer identity:&identity] && identity.uid == 123);
        CHECK(![sessions authorizeToken:token peer:other identity:&identity] && identity.uid == 0);
        ++desktop.generation;
        CHECK(![sessions authorizeToken:token peer:peer identity:&identity]);
        for (NSString *name in @[@"wrong-owner", @"replace"]) {
            start = [sessions startForPeer:peer username:name];
            CHECK([respond(sessions, peer, start[@"conversation_id"])[@"state"]
                isEqual:([name isEqual:@"replace"] ? @"busy" : @"denied")]);
        }
        start = [sessions startForPeer:peer username:@"test"];
        unsigned previous = verifications;
        ++desktop.generation;
        CHECK([respond(sessions, peer, start[@"conversation_id"])[@"state"] isEqual:@"busy"]);
        CHECK(verifications == previous);
        start = [sessions startForPeer:peer username:@"test"];
        // KVC test-only access: avoid a product clock/expiration bypass API.
        id pending = [sessions valueForKey:@"pending"];
        [pending[start[@"conversation_id"]] setValue:@0 forKey:@"expires"];
        CHECK([respond(sessions, peer, start[@"conversation_id"])[@"state"] isEqual:@"denied"]);
        CHECK(verifications == previous);
        start = [sessions startForPeer:peer username:@"test"];
        token = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
        id tokens = [sessions valueForKey:@"tokens"];
        [tokens[token] setValue:@0 forKey:@"expires"];
        CHECK(![sessions authorizeToken:token peer:peer identity:&identity]);
        start = [sessions startForPeer:peer username:@"test"];
        token = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
        [sessions revokeToken:token];
        CHECK(![sessions authorizeToken:token peer:peer identity:&identity]);
        start = [sessions startForPeer:peer username:@"test"];
        token = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
        [sessions revokeAll];
        CHECK(![sessions authorizeToken:token peer:peer identity:&identity]);
        desktop.active = false;
        CHECK([[sessions startForPeer:peer username:@"test"][@"state"] isEqual:@"busy"]);
        desktop.active = true;
        for (int i = 0; i < 16; ++i)
            CHECK([[sessions startForPeer:peer username:@"test"][@"state"] isEqual:@"challenge"]);
        CHECK([[sessions startForPeer:peer username:@"test"][@"state"] isEqual:@"busy"]);
        [sessions revokeAll];

        // Repeated abandoned setups from one verified account/peer stay at one
        // token. A name alone, wrong password or wrong owner cannot replace it.
        NSString *priorToken = nil;
        for (int i = 0; i < 64; ++i) {
            start = [sessions startForPeer:peer username:@"test"];
            token = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
            CHECK(token != nil);
            CHECK([tokens count] == 1);
            if (priorToken) CHECK(![sessions authorizeToken:priorToken peer:peer identity:&identity]);
            priorToken = token;
        }
        for (NSString *name in @[@"invalid-password", @"wrong-owner"]) {
            start = [sessions startForPeer:peer username:name];
            CHECK([sessions authorizeToken:token peer:peer identity:&identity]);
            CHECK([respond(sessions, peer, start[@"conversation_id"])[@"state"] isEqual:@"denied"]);
            CHECK([sessions authorizeToken:token peer:peer identity:&identity]);
        }
        // Four distinct peers may prepare concurrently. Even at the bound the
        // existing peer can verify and replace, without an expiry/restart wait.
        for (uint32_t i = 1; i <= 3; ++i) {
            NSData *distinctPeer = [NSData dataWithBytes:&i length:sizeof(i)];
            start = [sessions startForPeer:distinctPeer username:@"test"];
            CHECK(respond(sessions, distinctPeer, start[@"conversation_id"])[@"session_token"] != nil);
        }
        CHECK([tokens count] == 4);
        start = [sessions startForPeer:other username:@"test"];
        CHECK([start[@"state"] isEqual:@"challenge"]);
        CHECK([respond(sessions, other, start[@"conversation_id"])[@"state"] isEqual:@"busy"]);
        start = [sessions startForPeer:peer username:@"test"];
        priorToken = token;
        token = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
        CHECK(token != nil && [tokens count] == 4);
        CHECK(![sessions authorizeToken:priorToken peer:peer identity:&identity]);
        [sessions revokeToken:token];
        start = [sessions startForPeer:other username:@"test"];
        CHECK([respond(sessions, other, start[@"conversation_id"])[@"state"] isEqual:@"authenticated"]);
        [sessions revokeAll];

        start = [sessions startForPeer:peer username:@"test"];
        token = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
        CHECK([sessions claimToken:token peer:other] == nil);
        CHECK([sessions authorizeToken:token peer:peer identity:&identity]);
        PLANKMacStreamLease *lease = [sessions claimToken:token peer:peer];
        CHECK(lease != nil && lease.transportToken.length == 44);
        CHECK([sessions hasStreamLease]); // reserved setup already occupies the Host
        CHECK(![lease.transportToken isEqual:token]);
        CHECK(![sessions authorizeToken:token peer:peer identity:&identity]);
        CHECK([sessions claimToken:token peer:peer] == nil);
        CHECK(![sessions authorizeStreamLease:lease identity:&identity] && identity.uid == 0);
        CHECK(![sessions activateStreamLease:[PLANKMacStreamLease new]]);
        CHECK([sessions activateStreamLease:lease]);
        CHECK(![sessions activateStreamLease:lease]);
        __block unsigned enqueues = 0;
        CHECK([sessions performWithStreamLease:lease action:^{ ++enqueues; }]);
        CHECK(enqueues == 1);
        CHECK([sessions authorizeStreamLease:lease identity:&identity] && identity.uid == 123);
        // A claimed lease must not inherit the five-minute setup-token expiry.
        [[lease valueForKey:@"record"] setValue:@0 forKey:@"expires"];
        [lease setValue:@0 forKey:@"activateBefore"];
        CHECK([sessions authorizeStreamLease:lease identity:&identity]);
        // Setup retries and bad credentials must not disturb the live stream.
        for (int i = 0; i < 32; ++i) {
            start = [sessions startForPeer:peer username:@"test"];
            CHECK(respond(sessions, peer, start[@"conversation_id"])[@"session_token"] != nil);
            CHECK([sessions authorizeStreamLease:lease identity:&identity]);
        }
        start = [sessions startForPeer:peer username:@"invalid-password"];
        CHECK([respond(sessions, peer, start[@"conversation_id"])[@"state"] isEqual:@"denied"]);
        CHECK([sessions authorizeStreamLease:lease identity:&identity]);
        // A second client can authenticate, but may not implicitly take over.
        start = [sessions startForPeer:other username:@"test"];
        NSString *otherToken = respond(sessions, other, start[@"conversation_id"])[@"session_token"];
        CHECK(otherToken != nil && [sessions claimToken:otherToken peer:other] == nil);
        CHECK([sessions authorizeTakeoverToken:otherToken peer:other lease:lease]);
        CHECK(![sessions authorizeTakeoverToken:otherToken peer:peer lease:lease]);
        CHECK(![sessions authorizeTakeoverToken:otherToken peer:other lease:[PLANKMacStreamLease new]]);
        CHECK([sessions reserveTakeoverToken:otherToken peer:other lease:lease]);
        // Same-account clients behind one relay share an IP. A reconnect must
        // not invalidate the replacement's already-approved setup token.
        start = [sessions startForPeer:other username:@"test"];
        NSString *competing = respond(sessions, other, start[@"conversation_id"])[@"session_token"];
        CHECK(competing != nil && [sessions authorizeToken:otherToken peer:other identity:&identity]);
        CHECK(![sessions reserveTakeoverToken:competing peer:other lease:lease]);
        [sessions setValue:@0 forKey:@"takeoverDeadline"];
        CHECK([sessions reserveTakeoverToken:competing peer:other lease:lease]);
        [sessions revokeToken:competing];
        CHECK([sessions reserveTakeoverToken:otherToken peer:other lease:lease]);
        [sessions revokeToken:otherToken];
        CHECK(![sessions authorizeTakeoverToken:otherToken peer:other lease:lease]);
        CHECK([sessions authorizeStreamLease:lease identity:&identity]);
        start = [sessions startForPeer:peer username:@"test"];
        NSString *second = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
        CHECK([sessions claimToken:second peer:peer] == nil); // no implicit takeover
        [sessions endStreamLease:[PLANKMacStreamLease new]];
        CHECK([sessions hasStreamLease]); // wrong lease cannot clear discovery state
        CHECK([sessions authorizeStreamLease:lease identity:&identity]);
        [sessions revokeToken:token]; // failed launch response still revokes its claim
        CHECK(![sessions hasStreamLease]);
        CHECK(![sessions performWithStreamLease:lease action:^{ ++enqueues; }]);
        CHECK(enqueues == 1);
        CHECK(![sessions authorizeStreamLease:lease identity:&identity]);
        CHECK(lease.transportToken == nil);
        lease = [sessions claimToken:second peer:peer];
        CHECK(lease != nil);
        [lease setValue:@0 forKey:@"activateBefore"];
        CHECK(![sessions activateStreamLease:lease]);
        CHECK(lease.transportToken == nil);
        CHECK(![sessions hasStreamLease]); // expired setup clears occupancy
        CHECK([sessions claimToken:second peer:peer] == nil);

        NSString *proof = [@"" stringByPaddingToLength:64 withString:@"0" startingAtIndex:0];
        NSString *challenge = @"60e05bd1b195af2f94112fa7197a5c88289058840ce7c6df9693756bc6250f55";
        for (unsigned test = 0; test < 5; ++test) {
            start = [sessions startForPeer:peer username:@"test"];
            token = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
            lease = [sessions claimToken:token peer:peer];
            CHECK(lease && [sessions activateStreamLease:lease]);
            CHECK(![sessions issueWakeTicketForToken:token challenge:@"bad"]);
            NSString *ticket = [sessions issueWakeTicketForToken:token challenge:challenge];
            CHECK(ticket.length == 44 && ![ticket isEqual:lease.transportToken]);
            CHECK([[sessions wakeForPeer:peer ticket:ticket verifier:proof][@"state"] isEqual:@"busy"]);
            if (test == 1) [sessions endStreamLease:lease];
            else [sessions parkStreamLease:lease];
            CHECK(![sessions hasStreamLease]);
            CHECK(![sessions authorizeToken:token peer:peer identity:&identity]);
            CHECK([[sessions wakeForPeer:other ticket:ticket verifier:proof][@"state"] isEqual:@"denied"]);
            CHECK([[sessions wakeForPeer:peer ticket:ticket verifier:challenge][@"state"] isEqual:@"denied"]);
            if (test == 2) ++desktop.generation;
            if (test == 3) [[sessions valueForKey:@"parked"] setValue:@0 forKey:@"expires"];
            if (test == 4) {
                start = [sessions startForPeer:other username:@"test"];
                NSString *replacement = respond(sessions, other, start[@"conversation_id"])[@"session_token"];
                PLANKMacStreamLease *changed = [sessions claimToken:replacement peer:other];
                CHECK(changed != nil);
                [sessions endStreamLease:changed];
            }
            NSString *fresh = [sessions wakeForPeer:peer ticket:ticket verifier:proof][@"session_token"];
            if (test == 2) --desktop.generation;
            if (!test) {
                CHECK(fresh && [sessions authorizeToken:fresh peer:peer identity:&identity]);
                CHECK([sessions claimToken:fresh peer:peer] != nil);
            } else CHECK(!fresh);
            CHECK([[sessions wakeForPeer:peer ticket:ticket verifier:proof][@"state"] isEqual:@"denied"]);
            [sessions revokeAll];
        }

        start = [sessions startForPeer:peer username:@"test"];
        token = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
        lease = [sessions claimToken:token peer:peer];
        CHECK([sessions activateStreamLease:lease]);
        ++desktop.generation;
        CHECK(![sessions authorizeStreamLease:lease identity:&identity]);
        CHECK(![sessions hasStreamLease]);
        --desktop.generation;
        CHECK(![sessions authorizeStreamLease:lease identity:&identity]); // revoked stays revoked

        start = [sessions startForPeer:peer username:@"test"];
        token = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
        lease = [sessions claimToken:token peer:peer];
        CHECK([sessions activateStreamLease:lease]);
        verificationEntered = dispatch_semaphore_create(0);
        verificationRelease = dispatch_semaphore_create(0);
        dispatch_semaphore_t verificationFinished = dispatch_semaphore_create(0);
        start = [sessions startForPeer:peer username:@"blocked"];
        __block NSDictionary *lateResponse;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            NSMutableData *password = [NSMutableData dataWithBytes:"test" length:4];
            lateResponse = [sessions respondForPeer:peer conversation:start[@"conversation_id"] password:password];
            dispatch_semaphore_signal(verificationFinished);
        });
        CHECK(dispatch_semaphore_wait(verificationEntered, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)) == 0);
        // This must complete while verification is blocked, not wait for the
        // helper's multi-second timeout. The outer alarm detects a lock regression.
        CHECK([sessions authorizeStreamLease:lease identity:&identity]);
        [sessions revokeAll];
        CHECK(![sessions authorizeStreamLease:lease identity:&identity]);
        dispatch_semaphore_signal(verificationRelease);
        CHECK(dispatch_semaphore_wait(verificationFinished, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)) == 0);
        CHECK([lateResponse[@"state"] isEqual:@"denied"]); // no grant after revokeAll
        CHECK([[sessions valueForKey:@"tokens"] count] == 0);
        start = [sessions startForPeer:peer username:@"test"];
        CHECK([respond(sessions, peer, start[@"conversation_id"])[@"state"] isEqual:@"authenticated"]);
        [sessions revokeAll];
        // Sign-in requires explicit valid scope. Absence of a desktop is not a
        // sign-in grant, and a remote principal is never the root GUI agent.
        desktop = (PLANKMacGraphicalIdentity){0};
        CHECK([[sessions startForPeer:peer username:@"test"][@"state"] isEqual:@"busy"]);
        desktop = (PLANKMacGraphicalIdentity){true, 40, {0, {0}}, PLANKMacScopeSignIn};
        for (NSString *name in @[@"root", @"replace", @"phase-change"]) {
            desktop.phase = PLANKMacScopeSignIn;
            start = [sessions startForPeer:peer username:name];
            CHECK([start[@"state"] isEqual:@"challenge"]);
            CHECK([respond(sessions, peer, start[@"conversation_id"])[@"state"]
                isEqual:([name isEqual:@"root"] ? @"denied" : @"busy")]);
        }
        desktop.phase = PLANKMacScopeSignIn;
        start = [sessions startForPeer:peer username:@"wrong-owner"];
        success = respond(sessions, peer, start[@"conversation_id"]);
        CHECK([success[@"desktop_stage"] isEqual:@"greeter"]);
        token = success[@"session_token"];
        CHECK([sessions authorizeToken:token peer:peer identity:&identity] && identity.uid == 456);
        // Different accounts behind the same relay/NAT do not supersede each
        // other during sign-in. Identity is verified, not a username string.
        start = [sessions startForPeer:peer username:@"test"];
        NSString *samePeerOtherAccount = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
        CHECK(samePeerOtherAccount != nil && [tokens count] == 2);
        CHECK([sessions authorizeToken:token peer:peer identity:&identity] && identity.uid == 456);
        lease = [sessions claimToken:token peer:peer];
        CHECK([sessions activateStreamLease:lease]);
        CHECK([sessions performWithStreamLease:lease action:^{ ++enqueues; }]);
        // At LoginWindow more than one account may authenticate. That must
        // never permit transferring a different account's existing stream.
        CHECK(![sessions authorizeTakeoverToken:samePeerOtherAccount peer:peer lease:lease]);
        // Any phase change ends access, even when the verified user becomes the
        // desktop owner and a faulty fixture reuses the generation.
        PLANKMacGraphicalIdentity signIn = desktop;
        desktop.phase = PLANKMacScopeDesktop;
        desktop.account = identity;
        CHECK(![sessions authorizeStreamLease:lease identity:&identity]);
        CHECK(lease.transportToken == nil);
        desktop = signIn;
        CHECK(![sessions authorizeStreamLease:lease identity:&identity]);
        CHECK(![sessions authorizeToken:token peer:peer identity:&identity]);
        // Pending challenge cannot follow login either, even for the same user.
        start = [sessions startForPeer:peer username:@"test"];
        desktop = (PLANKMacGraphicalIdentity){true, signIn.generation, {123, {1}}, PLANKMacScopeDesktop};
        previous = verifications;
        CHECK([respond(sessions, peer, start[@"conversation_id"])[@"state"] isEqual:@"busy"]);
        CHECK(verifications == previous);
        start = [sessions startForPeer:peer username:@"test"];
        token = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
        CHECK([sessions authorizeToken:token peer:peer identity:&identity]);
        desktop = signIn;
        CHECK(![sessions authorizeToken:token peer:peer identity:&identity]);
        start = [sessions startForPeer:peer username:@"test"];
        token = respond(sessions, peer, start[@"conversation_id"])[@"session_token"];
        ++desktop.generation; // replacement LoginWindow agent
        CHECK(![sessions authorizeToken:token peer:peer identity:&identity]);
        [sessions revokeAll];
        handoffCases(peer, other);
        printf("macos_authentication_session=pass checks=%u synthetic_only=1\n", checks);
    }
}
