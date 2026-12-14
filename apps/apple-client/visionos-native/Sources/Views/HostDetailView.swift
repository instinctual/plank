import SwiftUI

struct HostDetailView: View {
    @EnvironmentObject private var sessions: PlankVisionSessions
    let host: HostBookmark
    @ObservedObject var store: HostStore
    @ObservedObject var client: PlankCoreClient
    let onEdit: (HostBookmark) -> Void
    @Environment(\.openWindow) private var openWindow
    @State private var username = ""
    @State private var password = ""

    private var session: PlankBookmarkSessionPolicy { client.sessionPolicy(for: host) }

    var body: some View {
        ScrollView {
            connectionPanel
                .padding(20)
                .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .navigationTitle(host.name)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if session == .currentDesktop {
                    Button("Show Desktop", systemImage: "macwindow.on.rectangle") {
                        showDesktop()
                    }
                    .labelStyle(.titleAndIcon)
                }
                Menu {
                    PlankBookmarkManagement(host: host) { onEdit(host) }
                } label: {
                    Label("Bookmark Actions", systemImage: "ellipsis")
                        .labelStyle(.iconOnly)
                }
                .menuIndicator(.hidden)
            }
        }
    }

    private var connectionPanel: some View {
        VStack(spacing: 20) {
            Image(systemName: "display.2")
                .font(.system(size: 48, weight: .light))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.cyan)

            VStack(spacing: 8) {
                Text(host.name)
                    .font(.largeTitle.weight(.semibold))
                Text(verbatim: "\(host.address):\(host.port)")
                    .font(.title3.monospaced())
                    .foregroundStyle(.secondary)
                VStack(spacing: 5) {
                    let size = host.desktopDimensions
                    Text("\(size.width) × \(size.height) · \(host.streamFrameRate) fps · \(StreamBitrate.megabitsLabel(host.videoBitrateKbps))")
                    if let second = host.secondDisplaySize {
                        Text("Left \(host.spatialDisplaySize.title)    Right \(second.title)")
                    }
                    if let video = host.video {
                        Text("\(video.capture.title) · \(video.profile.title)")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }

            sessionControls
        }
        .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private var sessionControls: some View {
        switch session {
        case .closing:
            ProgressView("Disconnecting…")
        case .currentDesktop:
            if client.takeoverRequest != nil {
                Text("Confirm takeover in the desktop window.")
            } else if client.waitingForWorkstation {
                ProgressView(client.workstationStatus)
            } else if case let .streaming(identity, _, _) = client.phase {
                Label("Live video from \(identity.name)", systemImage: "dot.radiowaves.left.and.right")
                    .foregroundStyle(.green)
            } else {
                ProgressView("Starting secure stream…")
            }

            Button {
                guard session == .currentDesktop else { return }
                client.disconnectSession()
            } label: {
                Label {
                    Text("Disconnect")
                } icon: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                }
                .font(.headline)
                .frame(minWidth: 190)
            }
            .controlSize(.large)
            .buttonStyle(.bordered)
        case .noDesktop, .otherDesktop:
            if let other = store.hosts.first(where: {
                $0.id != host.id && $0.endpoint == host.endpoint && sessions.live.contains($0.id)
            }) {
                Text("Already connected using “\(other.name)”.")
                primaryButton("Show Desktop", systemImage: "macwindow.on.rectangle") {
                    sessions.activate(other.id)
                    openWindow(id: "plank-desktop", value: other.id)
                }
            } else {
                connectionControls
                PlankWakeButton(host: host)
            }
        }
    }

    @ViewBuilder
    private var connectionControls: some View {
        if client.activeHostID == host.id {
            switch client.phase {
            case .idle:
                readyToConnect
            case .probing:
                PlankConnectionProgress(client: client)
            case let .needsCredentials(identity):
                Label("Connected securely to \(identity.name)", systemImage: "lock.shield.fill")
                    .foregroundStyle(.green)
                if client.matchesDestination(host) {
                    signInForm.onAppear {
                        // A USB keyboard attached to the relay belongs to the
                        // remote desktop. Never leave it live during local login.
                        if let current = sessions.selected { sessions.resign(current) }
                    }
                }
            case let .authenticating(identity):
                ProgressView("Signing in to \(identity.name)…")
            case .authenticated, .startingSession, .streaming:
                ProgressView("Opening desktop…")
            case let .failed(message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                if client.canResumeDesktop(for: host) {
                    primaryButton("Retry Session", systemImage: "arrow.clockwise") {
                        client.resumeDesktop(for: host)
                        if session == .currentDesktop { showDesktop() }
                    }
                } else {
                    primaryButton("Try Again", systemImage: "arrow.clockwise", action: connect)
                }
            }
        } else {
            readyToConnect
        }
    }

    @ViewBuilder private var readyToConnect: some View {
        PlankBookmarkStatusLabel(host: host, showVersion: true)
        primaryButton("Connect", systemImage: "play.fill", action: connect)
    }

    private var signInForm: some View {
        VStack(spacing: 14) {
            TextField("Username", text: $username)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Password", text: $password)
                .plankPasswordField(for: host, username: username, password: password, submit: signIn)
                .submitLabel(.go)
                .onSubmit(signIn)

            primaryButton("Sign In", systemImage: "person.badge.key.fill", action: signIn)
                .disabled(username.isEmpty || password.isEmpty)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: 420)
    }

    private func primaryButton(_ title: LocalizedStringKey, systemImage: String,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .frame(minWidth: 190)
        }
        .controlSize(.large)
        .buttonStyle(.borderedProminent)
        .tint(.blue)
    }

    private func showDesktop() {
        sessions.activate(host.id)
        openWindow(id: "plank-desktop", value: host.id)
    }

    private func connect() {
        Task { await client.connect(to: host) }
    }

    private func signIn() {
        guard !username.isEmpty, !password.isEmpty, client.matchesDestination(host),
              case .needsCredentials = client.phase else { return }
        let suppliedUsername = username
        let suppliedPassword = password
        password = ""
        Task {
            await client.signInAndStart(username: suppliedUsername, password: suppliedPassword, for: host,
                                        store: store, stillSelected: { client.matchesDestination(host) }) {
                username = ""
                showDesktop()
            }
        }
    }
}
