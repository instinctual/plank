import SwiftUI

/// Apple reports AutoFill through field edits. Observe only emptiness and
/// destination, never the credential strings. Separate edits require Sign In.
struct PlankCredentialAutoFill {
    struct Update: Equatable {
        let bookmarkID: UUID
        let endpoint: String
        let hasUsername: Bool
        let hasPassword: Bool
        let phase: ScenePhase

        init(_ host: HostBookmark, hasUsername: Bool, hasPassword: Bool, phase: ScenePhase) {
            bookmarkID = host.id
            endpoint = host.endpoint
            self.hasUsername = hasUsername
            self.hasPassword = hasPassword
            self.phase = phase
        }
    }

    private var waitingForActivation = false

    mutating func shouldSubmit(from old: Update, to new: Update) -> Bool {
        let pending = waitingForActivation
        waitingForActivation = false
        guard old.bookmarkID == new.bookmarkID, old.endpoint == new.endpoint,
              old.phase != .background, new.phase != .background,
              new.hasUsername && new.hasPassword else { return false }
        // Unlocking the password manager can momentarily make the scene inactive.
        guard (!old.hasUsername && !old.hasPassword) ||
                (pending && old.phase == .inactive && old.hasUsername && old.hasPassword) else { return false }
        waitingForActivation = new.phase == .inactive
        return new.phase == .active
    }
}

private struct PlankAutoFillSubmission: ViewModifier {
    let host: HostBookmark
    let hasUsername: Bool
    let hasPassword: Bool
    let submit: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var fill = PlankCredentialAutoFill()

    func body(content: Content) -> some View {
        let update = PlankCredentialAutoFill.Update(host, hasUsername: hasUsername,
                                                    hasPassword: hasPassword, phase: phase)
        content
            .textContentType(.password)
            .onChange(of: update) { old, new in
                if fill.shouldSubmit(from: old, to: new) { submit() }
            }
    }
}

extension View {
    func plankPasswordField(for host: HostBookmark, username: String, password: String,
                            submit: @escaping () -> Void) -> some View {
        modifier(PlankAutoFillSubmission(host: host, hasUsername: !username.isEmpty,
                                         hasPassword: !password.isEmpty, submit: submit))
    }
}
