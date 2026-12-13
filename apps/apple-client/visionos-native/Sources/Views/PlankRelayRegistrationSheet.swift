import SwiftUI

/// Present on top of Settings when it launched Setup. A bookmark edit
/// instead keeps the approval pending until the editor closes.
struct PlankRelayApprovalPresenter: ViewModifier {
    var enabled = true
    @ObservedObject private var inbox = PlankRelayHandoffInbox.shared

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(
            get: { enabled && inbox.registration.pending != nil },
            set: { if enabled && !$0 && inbox.registration.pending != nil { inbox.cancelRegistration() } }
        )) {
            PlankRelayRegistrationSheet(inbox: inbox)
        }
    }
}

/// Approval belongs to Setup. A matched offer needs no second confirmation here.
struct PlankRelayRegistrationSheet: View {
    @ObservedObject var inbox: PlankRelayHandoffInbox
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var opening = true
    @State private var showRetry = false

    private func openSetup(_ url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            openURL(url) { continuation.resume(returning: $0) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Set up \(inbox.registration.pending?.displayName ?? "Relay")").font(.title2.bold())
            Text(inbox.enrollmentStatus.isEmpty ? "AVP Relay will ask you to approve drawing once." : inbox.enrollmentStatus)
                .foregroundStyle(.secondary)
            HStack {
                Button("Cancel", role: .cancel) { inbox.cancelRegistration() }
                Spacer()
                if opening || inbox.registration.approving || (inbox.awaitingSetup && !showRetry) {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Open AVP Relay") {
                        opening = true
                        Task {
                            await inbox.requestSetupRegistration(open: openSetup)
                            opening = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(28)
        .frame(width: 560)
        .interactiveDismissDisabled(inbox.registration.approving)
        .task(id: inbox.registration.pending?.requestID) {
            opening = true
            await inbox.continueFromSetup(open: openSetup)
            opening = false
        }
        .task(id: inbox.awaitingSetup) {
            showRetry = false
            guard inbox.awaitingSetup else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            inbox.checkForDeclinedRegistration()
            showRetry = true
        }
        .onChange(of: phase) { _, next in
            if next == .active { inbox.checkForDeclinedRegistration() }
        }
    }
}
