import SwiftUI

/// Reconnect to verify both keys again before applying a replacement decision.
private struct PlankHostIdentityPrompt: ViewModifier {
    @ObservedObject var client: PlankCoreClient
    let selection: HostBookmark?
    let clearCredentials: () -> Void

    private var pending: Binding<PlankHostTrust.Change?> {
        Binding {
            guard let selection, client.matchesDestination(selection) else { return nil }
            return client.identityChange
        } set: { value in
            if value == nil, let selection, client.matchesDestination(selection) {
                client.identityChange = nil
            }
        }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: selection) { previous, current in
                guard let previous, !previous.sameDestination(as: current) else { return }
                clearCredentials()
                client.cancelPendingSignIn(for: previous)
            }
            .alert(item: pending) { change in
                Alert(title: Text("Workstation identity changed"),
                      message: Text(verbatim: change.message),
                      primaryButton: .cancel(),
                      secondaryButton: .destructive(Text("Trust New Key")) {
                          guard let selection, selection.endpoint == change.endpoint,
                                client.matchesDestination(selection) else { return }
                          clearCredentials()
                          Task { await client.connect(to: selection, approving: change) }
                      })
            }
    }
}

extension View {
    func plankHostIdentity(_ client: PlankCoreClient, selection: HostBookmark?,
                           clearCredentials: @escaping () -> Void = {}) -> some View {
        modifier(PlankHostIdentityPrompt(client: client, selection: selection,
                                         clearCredentials: clearCredentials))
    }
}
