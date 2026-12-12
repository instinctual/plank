import SwiftUI

struct PlankVideoFields: View {
    @Binding var draft: PlankBookmarkDraft

    var body: some View {
        Section {
            Picker("Capture source", selection: Binding(
                get: { draft.selection?.capture },
                set: { draft.video = $0.map { PlankVideoSelection($0) } }
            )) {
                if draft.detectedMac == nil { Text("Automatic").tag(PlankCaptureSource?.none) }
                ForEach(draft.sources, id: \.self) { Text($0.title).tag(Optional($0)) }
            }.pickerStyle(.menu)
            if let selection = draft.selection {
                if selection.capture.profiles.count > 1 {
                    Picker("Encoding profile", selection: Binding(
                        get: { selection.profile },
                        set: { draft.video = PlankVideoSelection(selection.capture, $0) }
                    )) {
                        ForEach(selection.capture.profiles, id: \.self) { Text($0.title).tag($0) }
                    }.pickerStyle(.menu)
                } else {
                    LabeledContent("Encoding profile", value: selection.profile.title)
                }
            } else {
                LabeledContent("Encoding profile", value: PlankVideoProfile.nvenc10.title)
            }
            if draft.isMac {
                LabeledContent("Frame rate", value: "60 fps")
            } else {
                Picker("Frame rate", selection: $draft.frameRateSelection) {
                    ForEach(StreamFrameRate.presets, id: \.self) { Text("\($0) fps").tag($0) }
                    Text("Custom…").tag(0)
                }.pickerStyle(.menu)
                if draft.frameRateSelection == 0 {
                    TextField("Custom frame rate (1–\(StreamFrameRate.supported.upperBound) fps)", text: $draft.customFrameRate)
#if !os(macOS)
                        .keyboardType(.numberPad)
#endif
                }
            }
        } footer: {
            if let profile = draft.selection?.profile {
                Text("\(profile.encoder) · \(profile.apple ? "Full-range BT.709" : "Full-range RGB identity")")
            } else {
                Text("Automatic uses NvFBC on Linux and ScreenCaptureKit on Mac.")
            }
        }
        Section {
            LabeledContent("Encoder target", value: StreamBitrate.megabitsLabel(draft.target))
                .monospacedDigit()
            Slider(value: Binding(get: { Double(draft.target) }, set: { value in
                draft.setTarget(Int(value))
            }), in: Double(StreamBitrate.minimumKbps)...Double(StreamBitrate.maximumKbps),
               step: Double(StreamBitrate.stepKbps))
            .tint(.cyan)
            .accessibilityLabel("Encoder target")
            .accessibilityValue(StreamBitrate.megabitsLabel(draft.target))
            .accessibilityHint("Adjustments during a session apply until you disconnect.")
#if !os(visionOS)
            if let problem = draft.videoProblem { Text(problem).foregroundStyle(.orange) }
#endif
        }
    }
}

extension View {
    // Keep detection on the whole editor so switching tabs cannot cancel a probe.
    func plankDetectHost(_ binding: Binding<PlankBookmarkDraft>) -> some View {
        let draft = binding.wrappedValue
        return task(id: [draft.trimmedAddress, draft.port]) { @MainActor in
            binding.wrappedValue.detectedMac = nil
            guard !draft.trimmedAddress.isEmpty, let port = draft.parsedPort else { return }
            let host = HostBookmark(name: draft.name, address: draft.trimmedAddress, port: port)
            do {
                try await Task.sleep(for: .milliseconds(500))
                let mac = try await PlankHTTPClient.discoverMac(host)
                try Task.checkCancellation()
                binding.wrappedValue.detectedMac = mac
            } catch {
                // Offline editing keeps all choices. Never change a manual selection.
            }
        }
    }
}
