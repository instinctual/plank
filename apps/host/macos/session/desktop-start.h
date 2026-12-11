// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#import <Foundation/Foundation.h>

// Startup scheduling only. This grants no graphical or remote-user authority.
typedef struct {
    uint32_t uid, audit;
    unsigned attempts;
    BOOL finished, workerExited, plannedRestart, attemptCharged;
} PLANKMacDesktopStartState;
BOOL PLANKMacDesktopStartObserve(PLANKMacDesktopStartState *state, NSDictionary *console);
BOOL PLANKMacDesktopStartNext(PLANKMacDesktopStartState *state);
void PLANKMacDesktopStartComplete(PLANKMacDesktopStartState *state, uint32_t uid, uint32_t audit, BOOL success);
BOOL PLANKMacDesktopStartExited(PLANKMacDesktopStartState *state, uint32_t uid, uint32_t audit, BOOL planned);
unsigned PLANKMacDesktopStartRetrySeconds(const PLANKMacDesktopStartState *state);

// Main-queue object owned by the existing root coordinator. No extra service.
@interface PLANKMacDesktopStart : NSObject
- (BOOL)start;
// Call only after the coordinator observes the admitted desktop process exit
// and releases its exact lease. Never an IPC retirement request or peer error.
// Planned replacements do not spend the failure budget; a replacement which
// fails to start or exits unexpectedly does. Prior failures are never forgiven.
- (void)desktopProcessExitedForUID:(uint32_t)uid audit:(uint32_t)audit planned:(BOOL)planned;
- (void)stop;
@end
