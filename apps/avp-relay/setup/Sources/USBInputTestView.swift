// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RelaySetupKit

struct USBInputTestView: View {
    @ObservedObject var setup: SetupCoordinator
    let kind: RelayUSBKind
    @ObservedObject var readings: RelayUSBTestReadings
    let selected: Bool
    @State private var checked = false
    @State private var attempted = false
    @State private var field = RelayTypingField()
    @State private var fieldVisible = false
    @ScaledMetric(relativeTo: .largeTitle) private var typeSize: CGFloat = 42

    private var devices: [RelayUSBDevice] {
        (setup.usbStatus?.devices ?? []).filter { $0.kind == kind.rawValue }
    }
    private var testing: Bool { setup.testingUSB == kind }
    private var device: RelayUSBDevice? { devices.count == 1 ? devices.first : nil }
    private var active: Bool { selected && setup.canUseUSBInput && setup.automaticRegistration == nil }
    private var ready: Bool {
        active && checked && setup.usbStatus?.supportsLivePreview == true &&
            device?.active == false && setup.usbMessage.isEmpty
    }
    private var wantsInput: Bool { ready && (kind == .mouse || fieldVisible) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(kind.title).font(.largeTitle.bold())
                    Spacer()
                    if !testing {
                        Button("Refresh", systemImage: "arrow.clockwise") {
                            attempted = false
                            checked = false
                        }
                        .disabled(!active || setup.state.busy)
                    }
                }
                if !setup.canUseUSBInput {
                    Label("Use the original Setup app or connect the headset directly to the relay by USB.",
                          systemImage: "cable.connector")
                } else if let device {
                    HStack(spacing: 12) {
                        Label(device.name, systemImage: kind.symbol).font(.headline)
                        Spacer()
                        if testing && !readings.live {
                            ProgressView("Connecting…")
                        } else {
                            let live = testing && readings.live
                            HStack(spacing: 8) {
                                Circle().fill(device.active ? Color.orange : Color.green)
                                    .frame(width: 10, height: 10)
                                Text(live ? "Live" : device.active ? "In use" : "Connected")
                            }
                            .fixedSize()
                            .accessibilityElement(children: .combine)
                        }
                    }
                    if device.active {
                        Text("Disconnect the Vision desktop, then refresh to preview this device.")
                    } else if setup.usbStatus?.supportsLivePreview != true {
                        Text("Update the Linux relay to 1.7.13 or later for live previews.")
                    } else if ready {
                        if kind == .keyboard {
                            typingField
                        } else {
                            MouseTestDisplay(display: readings.display, live: testing && readings.live)
                        }
                    }
                } else if setup.state.busy {
                    ProgressView("Checking USB devices…")
                } else if setup.usbStatus != nil {
                    Label(devices.isEmpty ? "Connect a USB \(kind.rawValue) to the relay, then refresh." :
                            "Connect only one USB \(kind.rawValue) for the preview.",
                          systemImage: kind.symbol)
                }
                if !setup.usbMessage.isEmpty {
                    Text(setup.usbMessage).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
            .background {
                if kind == .mouse {
                    RoundedRectangle(cornerRadius: 22).fill(.regularMaterial)
                }
            }
        }
        // TabView can keep an unselected view alive. Wait for the previous
        // connection to unwind and refresh the device identity on entry.
        .onChange(of: active && !checked && !setup.state.busy, initial: true) { _, refresh in
            if refresh {
                checked = true
                setup.usbDevices()
            }
        }
        .onChange(of: wantsInput && !attempted && !setup.state.busy, initial: true) { _, start in
            if start, let device {
                attempted = true
                setup.startUSBTest(kind, device: device)
            }
        }
        .onChange(of: wantsInput) { _, wanted in
            if !wanted { stopPreview() }
        }
        .onChange(of: active) { _, visible in
            if !visible { leaveTab() }
        }
        .onDisappear { leaveTab() }
    }

    // The selected tab directs relay input here. A system text responder
    // would also invite dictation and the visionOS software keyboard.
    private var typingField: some View {
        VStack(alignment: .leading, spacing: 20) {
            Divider()
            ScrollView {
                Text(typingPreview)
                    .font(.system(size: typeSize, weight: .medium))
                    .lineSpacing(6)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .privacySensitive()
                    .accessibilityLabel("Relay keyboard preview")
            }
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .frame(height: 244)
            .padding(.vertical, 20)
            .onAppear { fieldVisible = true }
            .onDisappear { fieldVisible = false }
            .onReceive(readings.typing) { strokes in
                if wantsInput && testing { field.type(strokes) }
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("US keyboard layout")
                    Text("Text clears when you leave this tab.").foregroundStyle(.secondary)
                }
                .font(.callout)
                Spacer()
                Button("Clear", systemImage: "eraser") { field = RelayTypingField() }
                    .buttonStyle(.bordered)
                    .disabled(field.text.isEmpty)
            }
        }
    }

    private var typingPreview: AttributedString {
        var result = AttributedString(String(field.text.prefix(field.caret)))
        var caret = AttributedString("▏")
        caret.foregroundColor = Color.cyan
        result.append(caret)
        if field.text.isEmpty {
            var prompt = AttributedString("Type on the USB keyboard")
            prompt.foregroundColor = Color.secondary
            result.append(prompt)
        } else {
            result.append(AttributedString(String(field.text.dropFirst(field.caret))))
        }
        return result
    }

    private func stopPreview() {
        if testing { setup.stopUSBTest() }
        field = RelayTypingField()
        attempted = false
    }

    private func leaveTab() {
        checked = false
        fieldVisible = false
        stopPreview()
    }
}

struct MouseTestDisplay: View {
    let display: USBTestDisplay
    let live: Bool

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                GeometryReader { proxy in
                    ZStack {
                        RoundedRectangle(cornerRadius: 18).fill(.black.opacity(0.18))
                        Canvas { context, size in
                            var grid = Path()
                            for x in stride(from: 18.0, to: size.width, by: 22) {
                                for y in stride(from: 18.0, to: size.height, by: 22) {
                                    grid.addEllipse(in: CGRect(x: x, y: y, width: 2, height: 2))
                                }
                            }
                            context.fill(grid, with: .color(.white.opacity(0.18)))
                        }
                        if live {
                            Image(systemName: "cursorarrow")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(.white)
                                .shadow(color: .black, radius: 3, y: 2)
                                .position(x: 18 + display.x * max(0, proxy.size.width - 36),
                                          y: 20 + display.y * max(0, proxy.size.height - 40))
                                .accessibilityLabel("Test cursor")
                        } else {
                            Text("Move the mouse").font(.headline).foregroundStyle(.secondary)
                        }
                    }
                }
                VStack(spacing: 12) {
                    Text("Scroll wheel").font(.headline)
                    wheel
                    HStack(spacing: 10) {
                        direction("left", active: display.horizontal < 0)
                        direction("up", active: display.wheel > 0)
                        direction("down", active: display.wheel < 0)
                        direction("right", active: display.horizontal > 0)
                    }
                }
                .frame(width: 148)
                .frame(maxHeight: .infinity)
                .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 18))
            }
            .frame(height: 238)
            HStack(spacing: 8) {
                button("Left", bit: 1)
                button("Middle", bit: 2)
                button("Right", bit: 4)
            }
        }
    }

    private func button(_ title: String, bit: Int) -> some View {
        let down = live && display.buttons & bit != 0
        return Text(title)
            .font(.callout.weight(.medium))
            .foregroundStyle(down ? Color.black : .primary)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(down ? Color.cyan : Color.primary.opacity(0.1), in: Capsule())
            .accessibilityValue(down ? "Pressed" : "Released")
    }

    private func direction(_ name: String, active: Bool) -> some View {
        Image(systemName: "arrow." + name)
            .foregroundStyle(active ? Color.cyan : Color.secondary.opacity(0.45))
    }

    private var wheel: some View {
        ZStack {
            Capsule().fill(.black.opacity(0.38))
            // Animate only while moving. The wheel has no position or totals.
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: display.wheel == 0)) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.4)
                VStack(spacing: 8) {
                    ForEach(-10...10, id: \.self) { index in
                        Capsule().fill(index.isMultiple(of: 4) ? Color.cyan : Color.white.opacity(0.45))
                            .frame(width: 30, height: 3)
                    }
                }
                .fixedSize()
                .offset(y: -Double(display.wheel) * phase * 110)
            }
        }
        .frame(width: 48, height: 102)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(display.buttons & 2 == 0 ? Color.white.opacity(0.25) : .cyan, lineWidth: 2))
        .accessibilityHidden(true)
    }
}
