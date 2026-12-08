// SPDX-License-Identifier: GPL-3.0-or-later
#import "media-features.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned checks;
#define CHECK(x) do { ++checks; if (!(x)) { fprintf(stderr, "line %d: %s\n", __LINE__, #x); exit(1); } } while (0)
int main(int argc, const char **argv) {
    if (argc != 3) return 2;
    @autoreleasepool {
        NSDictionary *vector = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@(argv[1])] options:0 error:NULL];
        NSDictionary *current = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@(argv[2])] options:0 error:NULL];
        CHECK(vector && current);
        CHECK([current isEqual:vector[@"launch"]]);
        unsigned status = 0;
        NSDictionary *offer = vector[@"offer"], *launch = vector[@"launch"];
        CHECK([PLANKMacNegotiateMedia(offer, &status) isEqual:vector[@"response"]] && status == 200);
        NSDictionary *normalized = PLANKMacNormalizeMediaLaunch(launch);
        CHECK(normalized.count == 12 && [normalized[@"schema_version"] isEqual:@7]);
        for (NSString *key in @[@"width", @"height", @"encoding_mode", @"frame_rate", @"bitrate_kbps"])
            CHECK([normalized[key] isEqual:launch[@"features"][@"desktop"][key]]);
        CHECK(!PLANKMacNormalizeMediaLaunch(normalized));
        CHECK([PLANKMacMediaReplyFeatures(launch, YES, YES, YES) isEqual:launch[@"features"]]);
        NSMutableDictionary *oldLaunch = [launch mutableCopy], *oldFeatures = [launch[@"features"] mutableCopy];
        [oldFeatures removeObjectForKey:@"video_details"];
        oldLaunch[@"features"] = oldFeatures;
        CHECK(PLANKMacNormalizeMediaLaunch(oldLaunch));
        CHECK(PLANKMacMediaReplyFeatures(oldLaunch, YES, YES, YES)[@"video_details"] == NSNull.null);
        NSDictionary *disabled = PLANKMacMediaReplyFeatures(launch, NO, NO, NO);
        for (NSString *name in @[@"clipboard", @"microphone", @"camera"]) CHECK(disabled[name] == NSNull.null);
        for (unsigned schema = 4; schema <= 6; ++schema) {
            NSMutableDictionary *old = [current mutableCopy]; old[@"schema_version"] = @(schema);
            CHECK(!PLANKMacNormalizeMediaLaunch(old));
        }
        for (NSString *name in PLANKMacMediaNames()) {
            NSMutableDictionary *changed = [offer mutableCopy], *features = [offer[@"features"] mutableCopy];
            features[name] = @[@{@"schema_version": @999}]; changed[@"features"] = features;
            NSDictionary *reply = PLANKMacNegotiateMedia(changed, &status);
            if ([@[@"desktop", @"audio", @"input"] containsObject:name]) CHECK(!reply && status == 426);
            else CHECK(reply && status == 200 && reply[@"features"][name] == NSNull.null);
            features[name] = @[@{@"schema_version": @YES}];
            CHECK(!PLANKMacNegotiateMedia(changed, &status) && status == 400);
        }
        NSMutableDictionary *additive = [offer mutableCopy], *features = [offer[@"features"] mutableCopy];
        additive[@"future_hint"] = @YES;
        features[@"future_optional"] = @[@{@"schema_version": @7}]; additive[@"features"] = features;
        CHECK([PLANKMacNegotiateMedia(additive, &status) isEqual:vector[@"response"]]);
        additive[@"required_features"] = @[@"desktop", @"audio", @"input", @"future_optional"];
        CHECK(!PLANKMacNegotiateMedia(additive, &status) && status == 426);
        for (id version in @[@YES, @1.5, @"1"]) {
            NSMutableDictionary *bad = [offer mutableCopy]; bad[@"schema_version"] = version;
            CHECK(!PLANKMacNegotiateMedia(bad, &status) && status == 400);
        }
        NSMutableDictionary *wrongTransport = [offer mutableCopy]; wrongTransport[@"transport"] = @"plank-native/1";
        CHECK(!PLANKMacNegotiateMedia(wrongTransport, &status) && status == 426);
        for (NSString *name in @[@"desktop", @"audio", @"input"]) {
            NSMutableDictionary *bad = [launch mutableCopy], *selected = [launch[@"features"] mutableCopy];
            selected[name] = NSNull.null; bad[@"features"] = selected;
            CHECK(!PLANKMacNormalizeMediaLaunch(bad));
        }
        NSMutableDictionary *bad = [launch mutableCopy], *selected = [launch[@"features"] mutableCopy];
        NSMutableDictionary *audio = [selected[@"audio"] mutableCopy]; audio[@"channels"] = @1;
        selected[@"audio"] = audio; bad[@"features"] = selected; CHECK(!PLANKMacNormalizeMediaLaunch(bad));
        bad = [launch mutableCopy]; bad[@"schema_version"] = @YES; CHECK(!PLANKMacNormalizeMediaLaunch(bad));
        NSMutableDictionary *timedOffer = [offer mutableCopy], *timedFeatures = [offer[@"features"] mutableCopy];
        NSDictionary *timed = vector[@"timed_microphone"];
        CHECK([PLANKMacMediaSelectedProfile(@"microphone", nil, timed) isEqual:timed]);
        timedFeatures[@"microphone"] = @[timed, PLANKMacMediaProfile(@"microphone", nil)];
        timedOffer[@"features"] = timedFeatures;
        CHECK([PLANKMacNegotiateMedia(timedOffer, &status)[@"features"][@"microphone"] isEqual:timed]);
        NSMutableDictionary *timedLaunch = [launch mutableCopy], *timedSelected = [launch[@"features"] mutableCopy];
        timedSelected[@"microphone"] = timed; timedLaunch[@"features"] = timedSelected;
        CHECK(PLANKMacMicrophoneSchema(timedLaunch) == 3 && PLANKMacNormalizeMediaLaunch(timedLaunch));
        CHECK([PLANKMacMediaReplyFeatures(timedLaunch, YES, YES, YES)[@"microphone"] isEqual:timed]);
        CHECK(PLANKMacMediaReplyFeatures(timedLaunch, YES, NO, YES)[@"microphone"] == NSNull.null);
        NSMutableDictionary *badClock = [timed mutableCopy]; badClock[@"capture_clock"] = @"wall-clock";
        timedSelected[@"microphone"] = badClock;
        CHECK(!PLANKMacNormalizeMediaLaunch(timedLaunch));
        timedFeatures[@"microphone"] = @[badClock, PLANKMacMediaProfile(@"microphone", nil)];
        CHECK([PLANKMacNegotiateMedia(timedOffer, &status)[@"features"][@"microphone"] isEqual:PLANKMacMediaProfile(@"microphone", nil)]);
        printf("Mac media features: %u checks passed\n", checks);
    }
}
