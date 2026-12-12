import SwiftUI

struct AddHostView: View {
    private enum Page: String, CaseIterable { case connection = "Connection", displays = "Displays", video = "Video" }
    @State private var page: Page = .connection
    @State private var detectedMac: Bool?
    @State private var video: PlankVideoSelection?
    @State private var targets: [String: Int] = [:]
    private enum Field: Hashable { case name, address, port, frameRate }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: HostStore
    @ObservedObject var client: PlankCoreClient
    let editingHost: HostBookmark?
    @FocusState private var focusedField: Field?
    @State private var showingRemoveConfirmation = false
    @State private var pendingEdit: HostBookmark?
    @State private var showingSessionCloseConfirmation = false
    @State private var saving = false

    @State private var name = ""
    @State private var address = ""
    @State private var port = "28989"
    @State private var displaySize: SpatialDisplaySize = .standard
    @State private var useSecondDisplay = false
    @State private var secondDisplaySize: SpatialDisplaySize = .standard
    @State private var frameRateSelection = StreamFrameRate.defaultValue
    @State private var customFrameRate = ""

    init(store: HostStore, client: PlankCoreClient, host: HostBookmark? = nil) {
        self.store = store
        self.client = client
        editingHost = host
        _name = State(initialValue: host?.name ?? "")
        _address = State(initialValue: host?.address ?? "")
        _port = State(initialValue: host.map { String($0.port) } ?? "28989")
        _displaySize = State(initialValue: host?.spatialDisplaySize ?? .standard)
        _useSecondDisplay = State(initialValue: host?.secondDisplaySize != nil)
        _secondDisplaySize = State(initialValue: host?.secondDisplaySize ?? .standard)
        _video = State(initialValue: host?.video)
        var rates = host?.profileTargets ?? [:]
        if let host, let choice = host.video { rates[choice.profile.rawValue] = host.videoBitrateKbps }
        _targets = State(initialValue: rates)
        let savedRate = host?.streamFrameRate ?? StreamFrameRate.defaultValue
        _frameRateSelection = State(initialValue:
            StreamFrameRate.presets.contains(savedRate) ? savedRate : 0)
        _customFrameRate = State(initialValue:
            StreamFrameRate.presets.contains(savedRate) ? "" : String(savedRate))
    }

    private var endpoint: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var parsedPort: UInt16? { UInt16(port) }
    private var selection: PlankVideoSelection? {
        video ?? detectedMac.map { .standard(mac: $0) }
    }
    private var isMac: Bool { selection?.capture == .screenCaptureKit }
    private var target: Int {
        if let saved = targets[(selection?.profile ?? .nvenc10).rawValue] { return saved }
        if editingHost?.video == nil, let host = editingHost,
           selection?.profile == nil || selection?.profile == .nvenc10 || selection?.profile == .apple444 {
            return host.videoBitrateKbps
        }
        return selection?.profile.defaultBitrate ?? StreamBitrate.defaultKbps
    }
    private var videoProblem: String? {
        selection?.problem(mac: detectedMac, dimensions: desktopDimensions,
                           dual: selectedSecondDisplay != nil, fps: parsedFrameRate ?? 0)
    }
    private var sources: [PlankCaptureSource] {
        PlankCaptureSource.allCases.filter { source in
            guard let detectedMac else { return true }
            return source == video?.capture || (source == .screenCaptureKit) == detectedMac
        }
    }
    private var parsedFrameRate: Int? {
        if isMac { return 60 }
        let value = frameRateSelection == 0 ? Int(customFrameRate) : frameRateSelection
        guard let value, (1...240).contains(value) else { return nil }
        return value
    }
    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !endpoint.isEmpty && parsedPort.map { $0 > 0 } == true &&
        parsedFrameRate != nil && validCanvas && videoProblem == nil
    }

    private var selectedSecondDisplay: SpatialDisplaySize? {
        !isMac && useSecondDisplay ? secondDisplaySize : nil
    }
    private var validCanvas: Bool {
        PlankTopology.validCanvas(first: displaySize, second: selectedSecondDisplay)
    }
    private var desktopDimensions: PlankFrameDimensions {
        PlankTopology.canvas(first: displaySize, second: selectedSecondDisplay)
    }

    private var isSessionActive: Bool {
        client.isClosingSession || client.hasActiveDesktopSession
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Picker("Bookmark", selection: $page) {
                    ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 26)
                .onChange(of: page) { _, _ in focusedField = nil }
                Form {
                    switch page {
                    case .connection: connectionSection
                    case .displays: displaySection
                    case .video: videoSection
                    }
                }
                .id(page)
                if let videoProblem {
                    Label(videoProblem, systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange).padding(.bottom, 12)
                }
            }
            .navigationTitle(editingHost == nil ? "Add Workstation" : "Edit Workstation")
            .task(id: [endpoint, port]) {
                detectedMac = nil
                guard !endpoint.isEmpty, let parsedPort, parsedPort > 0 else { return }
                let candidate = HostBookmark(name: name, address: endpoint, port: parsedPort)
                do {
                    try await Task.sleep(for: .milliseconds(500))
                    let mac = try await PlankHTTPClient.discoverMac(candidate)
                    try Task.checkCancellation()
                    detectedMac = mac
                } catch {
                    // Offline editing keeps all choices. Never replace a manual selection.
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editingHost == nil ? "Add" : "Save") { requestSave() }
                    .disabled(!canSave || saving)
                }
            }
            .disabled(saving)
            .interactiveDismissDisabled()
            .overlay {
                if saving {
                    ProgressView("Closing workstation session…")
                        .padding(24)
                        .glassBackgroundEffect()
                }
            }
            .alert("Close the logged-in session?", isPresented: $showingSessionCloseConfirmation) {
                Button("Cancel", role: .cancel) { pendingEdit = nil }
                Button("Close Session and Save", role: .destructive) {
                    guard let pendingEdit else { return }
                    saveEditedHost(pendingEdit)
                }
            } message: {
                Text("These changes require a new workstation session. PLANK will close this connection before saving. Sign in again to reconnect.")
            }
            .confirmationDialog(
                "Remove Workstation?",
                isPresented: $showingRemoveConfirmation,
                titleVisibility: .visible
            ) {
                Button("Remove Workstation", role: .destructive) {
                    guard let editingHost, !isSessionActive else { return }
                    client.invalidateBookmark(editingHost)
                    PlankWindowSize.reset(editingHost.id)
                    store.remove(editingHost)
                    dismiss()
                }
            } message: {
                Text("This removes the saved workstation from PLANK.")
            }
        }
        .frame(minWidth: 660, idealWidth: 740, minHeight: 510, idealHeight: 610)
    }

    @ViewBuilder private var connectionSection: some View {
        Section {
            TextField("Name", text: $name)
                .focused($focusedField, equals: .name)
            TextField("Address or hostname", text: $address)
                .focused($focusedField, equals: .address)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            LabeledContent("Port") {
                TextField("28989", text: $port)
                    .multilineTextAlignment(.trailing)
                    .focused($focusedField, equals: .port)
                    .keyboardType(.numberPad)
                    .frame(width: 130)
            }
            if let detectedMac {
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
            if isMac {
                LabeledContent("Layout", value: "One virtual display")
            } else {
                Picker("Layout", selection: $useSecondDisplay) {
                    Text("One display").tag(false)
                    Text("Two displays").tag(true)
                }.pickerStyle(.segmented)
            }
            resolution(selectedSecondDisplay == nil ? "Resolution" : "Display 1 · Left", $displaySize)
            if selectedSecondDisplay != nil { resolution("Display 2 · Right", $secondDisplaySize) }
        }
        Section {
            displayPreview
                .listRowBackground(Color.clear)
                .accessibilityHidden(true)
            LabeledContent("Desktop", value: "\(desktopDimensions.width) × \(desktopDimensions.height)")
                .monospacedDigit()
        } footer: {
            if !validCanvas {
                Text("The two displays can be up to 8192 pixels wide together.").foregroundStyle(.orange)
            } else if isMac {
                Text("ScreenCaptureKit uses one display at 60 fps.")
            } else if selectedSecondDisplay != nil {
                Text("Both displays share one window, aligned along the top.")
            }
        }
    }

    private func resolution(_ label: String, _ size: Binding<SpatialDisplaySize>) -> some View {
        Picker(label, selection: size) {
            ForEach(SpatialDisplaySize.allCases) { Text($0.title).tag($0) }
        }.pickerStyle(.menu)
    }

    private var displayPreview: some View {
        GeometryReader { geometry in
            let sizes = [displaySize] + (selectedSecondDisplay.map { [$0] } ?? [])
            let gap: CGFloat = sizes.count == 1 ? 0 : 5
            let scale = min(max(0, geometry.size.width - gap) / CGFloat(desktopDimensions.width),
                            geometry.size.height / CGFloat(desktopDimensions.height))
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
        .frame(height: 128)
        .padding(.vertical, 8)
    }

    @ViewBuilder private var videoSection: some View {
        Section {
            Picker("Capture source", selection: Binding(
                get: { selection?.capture },
                set: { video = $0.map { PlankVideoSelection($0) } }
            )) {
                if detectedMac == nil { Text("Automatic").tag(PlankCaptureSource?.none) }
                ForEach(sources, id: \.self) { Text($0.title).tag(Optional($0)) }
            }.pickerStyle(.menu)
            if let selection {
                if selection.capture.profiles.count > 1 {
                    Picker("Encoding profile", selection: Binding(
                        get: { selection.profile },
                        set: { video = PlankVideoSelection(selection.capture, $0) }
                    )) {
                        ForEach(selection.capture.profiles, id: \.self) { Text($0.title).tag($0) }
                    }.pickerStyle(.menu)
                } else {
                    LabeledContent("Encoding profile", value: selection.profile.title)
                }
            } else {
                LabeledContent("Encoding profile", value: PlankVideoProfile.nvenc10.title)
            }
            if isMac {
                LabeledContent("Frame rate", value: "60 fps")
            } else {
                Picker("Frame rate", selection: $frameRateSelection) {
                    ForEach(StreamFrameRate.presets, id: \.self) { Text("\($0) fps").tag($0) }
                    Text("Custom…").tag(0)
                }.pickerStyle(.menu)
                if frameRateSelection == 0 {
                    TextField("Custom frame rate (1–240 fps)", text: $customFrameRate)
                        .focused($focusedField, equals: .frameRate)
                        .keyboardType(.numberPad)
                }
            }
        } footer: {
            if let profile = selection?.profile {
                Text("\(profile.encoder) · \(profile.apple ? "Full-range BT.709" : "Full-range RGB identity")")
            } else {
                Text("Automatic uses NvFBC on Linux and ScreenCaptureKit on Mac.")
            }
        }
        Section {
            LabeledContent("Encoder target", value: StreamBitrate.megabitsLabel(target))
                .monospacedDigit()
            Slider(value: Binding(get: { Double(target) }, set: { value in
                let kbps = StreamBitrate.normalized(Int(value))
                if let selection {
                    targets[selection.profile.rawValue] = kbps
                } else {
                    targets[PlankVideoProfile.nvenc10.rawValue] = kbps
                    targets[PlankVideoProfile.apple444.rawValue] = kbps
                }
            }), in: Double(StreamBitrate.minimumKbps)...Double(StreamBitrate.maximumKbps),
               step: Double(StreamBitrate.stepKbps))
            .accessibilityLabel("Encoder target")
            .accessibilityValue(StreamBitrate.megabitsLabel(target))
        } footer: {
            Text("Adjustments during a session apply until you disconnect.")
        }
    }

    private func requestSave() {
        guard !saving, canSave, let parsedPort, let parsedFrameRate else { return }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var edited = editingHost ?? HostBookmark(name: cleanName, address: endpoint)
        edited.name = cleanName
        edited.address = endpoint
        edited.port = parsedPort
        edited.spatialDisplaySize = displaySize
        edited.secondDisplaySize = selectedSecondDisplay
        edited.streamFrameRate = parsedFrameRate
        // Discovery is a hint. Editing a label on an older automatic bookmark
        // must not change the video choice or tear down an active stream.
        edited.video = editingHost == nil ? selection : video
        edited.videoBitrateKbps = target
        edited.profileTargets = targets
        if let editingHost {
            if client.requiresSessionCloseForBookmark(edited) {
                pendingEdit = edited
                showingSessionCloseConfirmation = true
                return
            }
            client.invalidateBookmark(editingHost, replacingWith: edited)
            store.update(edited)
        } else {
            store.add(edited)
        }
        dismiss()
    }

    private func saveEditedHost(_ edited: HostBookmark) {
        guard !saving else { return }
        saving = true
        Task { @MainActor in
            await client.closeSessionForBookmarkChange(edited)
            store.update(edited)
            pendingEdit = nil
            saving = false
            dismiss()
        }
    }

}
