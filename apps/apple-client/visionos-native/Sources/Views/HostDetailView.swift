import SwiftUI

struct HostDetailView: View {
    let host: HostBookmark
    @ObservedObject var store: HostStore
    @ObservedObject var client: PlankCoreClient
    let availability: PlankBookmarkStatus
    let onWake: (() -> Void)?
    let wakingID: HostBookmark.ID?
    let onEdit: (HostBookmark) -> Void
    @Environment(\.openWindow) private var openWindow
    @State private var username = ""
    @State private var password = ""

    var body: some View {
        ScrollView {
            connectionPanel
                .padding(20)
                .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .navigationTitle(host.name)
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

            status

            HStack(spacing: 16) {
                if wakingID == host.id {
                    ProgressView("Requesting wake…")
                } else if let onWake {
                    Button("Wake PC", systemImage: "power", action: onWake)
                        .disabled(wakingID != nil)
                }
                Button {
                    onEdit(host)
                } label: {
                    Label("Edit Workstation", systemImage: "pencil")
                }
            }
            .buttonStyle(.bordered)
            if isAnySessionActive {
                Text("Bookmark changes take effect on the next connection.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if activeSessionElsewhere {
                Label("Disconnect the current desktop before starting another session.",
                      systemImage: "display.trianglebadge.exclamationmark")
                    .foregroundStyle(.secondary)
            }

            if isSessionActive {
                HStack(spacing: 16) {
                    Button {
                        openWindow(id: "plank-desktop")
                    } label: {
                        Label("Show Desktop", systemImage: "macwindow.on.rectangle")
                    }
                    .buttonStyle(.borderedProminent)

                    Button(role: .destructive) {
                        client.disconnectSession()
                    } label: {
                        Label("Disconnect", systemImage: "xmark.circle.fill")
                    }
                }
            }

            if client.matchesDestination(host), case .needsCredentials = client.phase {
                VStack(spacing: 14) {
                    TextField("Username", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .onSubmit(signIn)

                    Button(action: signIn) {
                        Label("Sign In", systemImage: "person.badge.key.fill")
                            .frame(minWidth: 140)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(username.isEmpty || password.isEmpty)
                }
                .frame(maxWidth: 420)
            } else {
                HStack(spacing: 16) {
                    if !activeSessionElsewhere {
                        switch client.phase {
                        case .idle:
                            connectButton("Connect", systemImage: "play.fill")
                        case .failed:
                            if client.activeHostID == host.id && client.canRetrySession {
                                Button {
                                    openWindow(id: "plank-desktop")
                                    client.resumeDesktop(for: host)
                                } label: {
                                    Label("Retry Session", systemImage: "arrow.clockwise")
                                        .frame(minWidth: 120)
                                }
                                .buttonStyle(.borderedProminent)
                            } else {
                                connectButton("Try Again", systemImage: "arrow.clockwise")
                            }
                        case .authenticated, .needsCredentials:
                            if client.activeHostID != host.id {
                                connectButton("Connect", systemImage: "play.fill")
                            }
                        default:
                            EmptyView()
                        }
                    }
                }
            }
        }
    }

    private func signIn() {
        guard !username.isEmpty, !password.isEmpty, client.matchesDestination(host),
              case .needsCredentials = client.phase else { return }
        let suppliedUsername = username
        let suppliedPassword = password
        password = ""
        Task {
            await client.authenticate(username: suppliedUsername, password: suppliedPassword, for: host) {
                guard let current = store.hosts.first(where: { $0.id == host.id }),
                      client.canResumeDesktop(for: current) else { return }
                client.resumeDesktop(for: current)
                guard client.hasActiveDesktopSession else { return }
                store.markConnected(current)
                openWindow(id: "plank-desktop")
            }
        }
    }

    private var isSessionActive: Bool {
        client.activeHostID == host.id && client.hasActiveDesktopSession
    }

    private var activeSessionElsewhere: Bool {
        client.activeHostID != host.id && isAnySessionActive
    }

    private var isAnySessionActive: Bool {
        client.isClosingSession || client.hasActiveDesktopSession
    }

    private var bookmarkStatus: some View {
        HStack(spacing: 12) {
            PlankBookmarkStatusLabel(status: availability)
            if let version = availability.version {
                Text(verbatim: "Host \(version)").foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if client.isClosingSession && client.activeHostID == host.id {
            ProgressView("Closing previous desktop session…")
        } else if activeSessionElsewhere {
            Text("Another workstation is active")
                .foregroundStyle(.secondary)
        } else if client.activeHostID != host.id {
            bookmarkStatus
        } else {
        switch client.phase {
        case .idle:
            bookmarkStatus
        case .probing:
            ProgressView("Contacting workstation…")
        case let .needsCredentials(identity):
            Label("Connected securely to \(identity.name)", systemImage: "lock.shield.fill")
                .foregroundStyle(.green)
        case let .authenticating(identity):
            ProgressView("Signing in to \(identity.name)…")
        case .authenticated:
            ProgressView("Opening desktop…")
        case let .startingSession(identity, _):
            if client.waitingForWorkstation {
                ProgressView("Waiting for Workstation")
            } else {
                ProgressView("Starting secure stream from \(identity.name)…")
            }
        case let .streaming(identity, _, _):
            Label("Live video from \(identity.name)", systemImage: "dot.radiowaves.left.and.right")
                .foregroundStyle(.green)
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        }
        }
    }

    private func connectButton(_ title: String, systemImage: String) -> some View {
        Button {
            Task { await client.connect(to: host) }
        } label: {
            Label(title, systemImage: systemImage)
                .frame(minWidth: 120)
        }
        .buttonStyle(.borderedProminent)
    }

}
