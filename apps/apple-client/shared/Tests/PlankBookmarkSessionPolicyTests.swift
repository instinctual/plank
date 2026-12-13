import Foundation
import SwiftUI

// Run with the bookmark editor sources in scripts/apple-native/test.sh.
@main
struct PlankBookmarkSessionPolicyTests {
    static func main() {
        var count = 0
        func check(_ condition: Bool, _ message: String) {
            precondition(condition, message)
            count += 1
        }
        var fields = PlankBookmarkDraft()
        check(!fields.host.useWacomRelay, "new bookmarks do not wait for Wacom")
        check(fields.name.isEmpty && fields.parsedPort == 28989, "empty new bookmark")
        fields.host.address = "Edit-01"
        check(fields.name == "Edit-01", "suggest the single hostname as typed")
        fields.host.address = "  Edit-02.example.org.  "
        check(fields.name == "Edit-02" && fields.trimmedAddress == "Edit-02.example.org.",
              "suggest only the first label and retain the full address")
        check(fields.validated?.name == "Edit-02" && fields.validated?.address == "Edit-02.example.org.",
              "save a suggestion without opening the name field")
        var withTablet = fields
        withTablet.host.useWacomRelay = true
        let encoded = try! JSONEncoder().encode(withTablet.validated!)
        let reopened = try! JSONDecoder().decode(HostBookmark.self, from: encoded)
        check(PlankBookmarkDraft(reopened).validated?.useWacomRelay == true, "relay preference survives editing")
        var old = try! JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        old.removeValue(forKey: "useWacomRelay")
        let upgraded = try! JSONDecoder().decode(HostBookmark.self, from: JSONSerialization.data(withJSONObject: old))
        check(!upgraded.useWacomRelay && upgraded.id == reopened.id, "old bookmarks opt out without losing identity")
        for literal in ["", "  ", "192.0.2.42", "192.0.2.42:28989", "[2001:db8::1]", "2001:db8::1"] {
            fields.host.address = literal
            check(fields.name.isEmpty && fields.validated == nil, "empty and numeric addresses need a name")
        }
        var byAddress = PlankBookmarkDraft(defaultSize: .fullHD)
        byAddress.host.address = "192.0.2.42"
        byAddress.name = "Review"
        check(byAddress.validated?.name == "Review" && byAddress.validated?.spatialDisplaySize == .fullHD,
              "manual IP bookmark preserves the app's default display size")
        fields.host.address = "edit.example.org"
        fields.name = "  Color suite  "
        fields.host.address = "new.example.org"
        fields.port = "29000"
        check(fields.validated?.name == "Color suite" && fields.parsedPort == 29000,
              "changing the destination preserves a custom name")
        check(fields.validated?.address == "new.example.org" && fields.validated?.port == 29000,
              "save keeps the full destination and port")
        var profiles = fields
        profiles.detectedMac = false
        profiles.video = PlankVideoSelection(.native10)
        profiles.setTarget(75_000)
        check(profiles.validated?.video?.profile == .nvenc10, "Native defaults to HEVC 444")
        profiles.video = PlankVideoSelection(.nvfbc, .h264)
        profiles.setTarget(42_000)
        profiles.video = PlankVideoSelection(.native10)
        check(profiles.validated?.videoBitrateKbps == 75_000, "bitrate follows the profile")
        profiles.detectedMac = true
        check(profiles.validated == nil, "do not silently substitute capture sources")
        profiles.video = PlankVideoSelection(.screenCaptureKit, .apple420)
        profiles.frameRateSelection = 30
        profiles.useSecondDisplay = true
        check(profiles.validated?.secondDisplaySize == nil && profiles.validated?.streamFrameRate == 60,
              "a Mac Host always requests one display at 60 fps")
        profiles.detectedMac = false
        profiles.video = PlankVideoSelection(.nvfbc)
        check(profiles.selectedSecondDisplay != nil && profiles.parsedFrameRate == 30, "retain the Linux draft")
        fields.name = ""
        fields.host.address = "third.example.org"
        check(fields.name.isEmpty && fields.validated == nil, "a deliberate clear is a manual edit")
        let connected = HostBookmark(name: "Workstation", address: "workstation.example",
                                     spatialDisplaySize: .wide3840, streamFrameRate: 60)
        let available = PlankBookmarkSessionPolicy(bookmark: connected, liveID: nil, closing: false)
        check(available == .noDesktop && available.allowsRemoval, "idle bookmark can connect or be removed")
        let live = PlankBookmarkSessionPolicy(bookmark: connected, liveID: connected.id, closing: false)
        check(live == .currentDesktop && !live.allowsRemoval, "only the live bookmark controls its desktop")
        var duplicate = connected
        duplicate.id = UUID()
        let other = PlankBookmarkSessionPolicy(bookmark: duplicate, liveID: connected.id, closing: false)
        check(other == .otherDesktop && other.allowsRemoval, "same endpoint does not grant session controls")
        for id in [connected.id, duplicate.id, nil] {
            let closing = PlankBookmarkSessionPolicy(bookmark: connected, liveID: id, closing: true)
            check(closing == .closing && !closing.allowsRemoval, "no actions while disconnecting")
        }

        func requires(_ edited: HostBookmark, authenticated: Bool = true) -> Bool {
            PlankBookmarkSessionPolicy.requiresClosure(edited: edited, connected: connected,
                                                       authenticated: authenticated)
        }
        check(!requires(connected), "same mode reconnect retains login")
        var saved = PlankBookmarkDraft(connected)
        saved.host.address = "elsewhere.example.org"
        check(saved.name == connected.name, "editing a saved address keeps the stored name")
        saved.name = "Review"
        check(saved.name == "Review", "the existing name remains editable")
        check(saved.validated?.id == connected.id && saved.validated?.spatialDisplaySize == .wide3840,
              "preserve the bookmark identity and platform display settings")
        for invalid in ["0", "65536", "invalid", ""] {
            saved.port = invalid
            check(saved.validated == nil, "invalid port cannot be saved")
        }
        var edited = connected
        edited.useWacomRelay = true
        check(requires(edited), "re-evaluate the tablet preference before sign-in")
        edited = connected
        edited.spatialDisplaySize = .fullHD
        check(requires(edited), "resolution change closes retained login")
        check(!requires(edited, authenticated: false), "logged-out bookmark needs no closure")
        check(!PlankBookmarkSessionPolicy.requiresClosure(edited: edited, connected: nil,
              authenticated: true), "no connected workstation needs no closure")
        edited = connected
        edited.streamFrameRate = 120
        check(requires(edited), "frame-rate change alone closes retained login")
        edited.streamFrameRate = 0
        check(!requires(edited), "invalid frame rate uses the existing normalized default")
        edited = connected
        edited.name = "Renamed workstation"
        check(!requires(edited), "name edit preserves login")
        edited.videoBitrateKbps = 100_000
        check(!requires(edited), "bitrate does not change the display session")
        edited = connected
        edited.video = PlankVideoSelection(.native10)
        check(requires(edited), "capture changes need a new launch")
        var nvfbc = connected
        nvfbc.video = PlankVideoSelection(.nvfbc)
        edited.video = PlankVideoSelection(.nvfbc, .nvenc8)
        check(PlankBookmarkSessionPolicy.requiresClosure(edited: edited, connected: nvfbc, authenticated: true),
              "profile changes need a new launch")
        edited = connected
        edited.address = "other.example"
        check(requires(edited), "address change cannot retain credentials for old endpoint")
        edited = connected
        edited.port += 1
        check(requires(edited), "port change cannot retain old endpoint login")
        edited = connected
        edited.id = UUID()
        edited.spatialDisplaySize = .fullHD
        check(!requires(edited), "editing another bookmark cannot close this workstation")
        // Compare with the actual retained login, even if a saved editor snapshot
        // already carries new settings following an earlier bookmark edit.
        edited = connected
        edited.spatialDisplaySize = .fullHD
        let editorSnapshot = edited
        check(requires(editorSnapshot), "already-saved new mode still differs from retained login")
        // Only a single joint fill on a fresh form may start a connection.
        var fill = PlankCredentialAutoFill()
        func form(_ user: Bool, _ password: Bool, _ phase: ScenePhase = .active,
                  _ host: HostBookmark? = nil) -> PlankCredentialAutoFill.Update {
            .init(host ?? connected, hasUsername: user, hasPassword: password, phase: phase)
        }
        let empty = form(false, false)
        let both = form(true, true)
        check(fill.shouldSubmit(from: empty, to: both), "paired AutoFill")
        check(!fill.shouldSubmit(from: both, to: both), "no second submit")
        for partial in [form(true, false), form(false, true)] {
            check(!fill.shouldSubmit(from: empty, to: partial), "typing or pasting one field")
            check(!fill.shouldSubmit(from: partial, to: both), "manual credentials still need Sign In")
        }
        var otherHost = connected
        otherHost.id = UUID()
        check(!fill.shouldSubmit(from: empty, to: form(true, true, .active, otherHost)), "different bookmark")
        otherHost = connected
        otherHost.address = "changed.example.org"
        check(!fill.shouldSubmit(from: empty, to: form(true, true, .active, otherHost)), "address changed")
        let unlocking = form(true, true, .inactive)
        check(!fill.shouldSubmit(from: empty, to: unlocking), "wait for the password manager to return")
        check(fill.shouldSubmit(from: unlocking, to: both), "submit once on activation")
        check(!fill.shouldSubmit(from: unlocking, to: both), "ordinary focus changes never resubmit")
        check(!fill.shouldSubmit(from: empty, to: unlocking), "second unlock")
        check(!fill.shouldSubmit(from: unlocking, to: form(true, true, .background)), "discard when backgrounded")
        check(!fill.shouldSubmit(from: form(true, true, .background), to: both), "no submission on wake")
        check(!fill.shouldSubmit(from: empty, to: unlocking), "new pending approval")
        check(!fill.shouldSubmit(from: unlocking, to: form(true, true, .active, otherHost)), "retarget while away")
        print("PlankBookmarkSessionPolicyTests: \(count) checks passed")
    }
}
