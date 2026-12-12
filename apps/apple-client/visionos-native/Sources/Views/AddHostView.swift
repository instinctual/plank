import SwiftUI

struct AddHostView: View {
    private enum Page: String, CaseIterable { case connection = "Connection", displays = "Displays", video = "Video" }
    @State private var page: Page = .connection

    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: HostStore
    @ObservedObject var client: PlankCoreClient
    let editingHost: HostBookmark?
    @State private var showingRemoveConfirmation = false

    @State private var draft: PlankBookmarkDraft

    init(store: HostStore, client: PlankCoreClient, host: HostBookmark? = nil) {
        self.store = store
        self.client = client
        editingHost = host
        _draft = State(initialValue: PlankBookmarkDraft(host))
    }

    private var isSessionActive: Bool {
        client.isClosingSession || client.hasActiveDesktopSession
    }

    var body: some View {
        PlankBookmarkEditor(store: store, client: client, isNew: draft.isNew, proposed: draft.validated) { submit in
            PlankSettingsForm(title: "Bookmark", pages: Page.allCases, selection: $page,
                              warning: draft.videoProblem) {
                switch page {
                case .connection: connectionSection(submit)
                case .displays: displaySection
                case .video: PlankVideoFields(draft: $draft)
                }
            }
            .plankDetectHost($draft)
            .confirmationDialog(
                "Remove Workstation?",
                isPresented: $showingRemoveConfirmation,
                titleVisibility: .visible
            ) {
                Button("Remove Workstation", role: .destructive) {
                    guard let editingHost, !isSessionActive else { return }
                    client.invalidateBookmark(editingHost)
                    PlankWindowSize.forgetBookmark(editingHost.id)
                    store.remove(editingHost)
                    dismiss()
                }
            } message: {
                Text("This removes the saved workstation from PLANK.")
            }
        }
    }

    @ViewBuilder private func connectionSection(_ submit: @escaping () -> Void) -> some View {
        Section {
            PlankBookmarkFields(draft: $draft, submit: submit)
            if let detectedMac = draft.detectedMac {
                LabeledContent("Host", value: detectedMac ? "macOS" : "Linux")
            }
        }
        if editingHost != nil {
            Section {
                Button("Remove Workstation", role: .destructive) { showingRemoveConfirmation = true }
                    .disabled(isSessionActive)
            }
        }
    }

    @ViewBuilder private var displaySection: some View {
        Section {
            if draft.isMac {
                LabeledContent("Layout", value: "One virtual display")
            } else {
                Picker("Layout", selection: $draft.useSecondDisplay) {
                    Text("One display").tag(false)
                    Text("Two displays").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowBackground(Color.clear)
            }
            resolution(draft.selectedSecondDisplay == nil ? "Resolution" : "Display 1 · Left", $draft.host.spatialDisplaySize)
            if draft.selectedSecondDisplay != nil { resolution("Display 2 · Right", $draft.secondDisplaySize) }
        }
        Section {
            displayPreview
                .listRowBackground(Color.clear)
                .accessibilityHidden(true)
            LabeledContent("Desktop", value: "\(draft.desktopDimensions.width) × \(draft.desktopDimensions.height)")
                .monospacedDigit()
        } footer: {
            if !draft.validCanvas {
                Text("The two displays can be up to 8192 pixels wide together.").foregroundStyle(.orange)
            } else if draft.isMac {
                Text("ScreenCaptureKit uses one display at 60 fps.")
            }
        }
    }

    private func resolution(_ label: String, _ size: Binding<SpatialDisplaySize>) -> some View {
        Picker(label, selection: size) {
            ForEach(SpatialDisplaySize.allCases) { Text($0.title).tag($0) }
        }.pickerStyle(.menu)
    }

    private var displayPreview: some View {
        let dual = draft.selectedSecondDisplay != nil
        return GeometryReader { geometry in
            let sizes = [draft.host.spatialDisplaySize] + (draft.selectedSecondDisplay.map { [$0] } ?? [])
            let gap: CGFloat = sizes.count == 1 ? 0 : 5
            let scale = min(max(0, geometry.size.width - gap) / CGFloat(draft.desktopDimensions.width),
                            geometry.size.height / CGFloat(draft.desktopDimensions.height))
            HStack(alignment: .top, spacing: gap) {
                ForEach(sizes.indices, id: \.self) { index in
                    let dimensions = sizes[index].pixelSize
                    RoundedRectangle(cornerRadius: 8)
                        .fill(.cyan.opacity(index == 0 ? 0.24 : 0.14))
                        .stroke(.cyan.opacity(0.8), lineWidth: 1.5)
                        .overlay { Text("\(index + 1)").font(.title3.weight(.medium)) }
                        .frame(width: CGFloat(dimensions.width) * scale, height: CGFloat(dimensions.height) * scale)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Make room for the second resolution picker and the Desktop total.
        .frame(height: dual ? 120 : 166)
        .padding(.vertical, dual ? 0 : 8)
    }
}
