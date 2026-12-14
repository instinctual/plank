// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RelaySetupKit

struct USBInputTestView: View {
    @ObservedObject var setup: SetupCoordinator
    let kind: RelayUSBKind
    @ObservedObject var readings: RelayUSBTestReadings
    @Environment(\.scenePhase) private var scenePhase

    private var devices: [RelayUSBDevice] {
        (setup.usbStatus?.devices ?? []).filter { $0.kind == kind.rawValue }
    }
    private var testing: Bool { setup.testingUSB == kind }
    private var device: RelayUSBDevice? { devices.count == 1 ? devices.first : nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(kind.title).font(.largeTitle.bold())
                    Spacer()
                    if testing {
                        Button("Stop Test", role: .destructive) { setup.stopUSBTest() }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button("Refresh", systemImage: "arrow.clockwise") { setup.usbDevices() }
                            .disabled(!setup.canUseUSBInput || setup.state.busy)
                        Button("Test \(kind.title)") {
                            if let device { setup.startUSBTest(kind, device: device) }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!setup.canUseUSBInput || setup.state.busy || device?.active != false ||
                                  setup.usbStatus?.previewVersion != 1 || scenePhase != .active)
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
                            ProgressView("Starting…")
                        } else {
                            Label(testing ? "Testing" : device.active ? "In use" : "Connected",
                                  systemImage: "circle.fill")
                                .foregroundStyle(testing ? Color.cyan : Color.green)
                                .fixedSize()
                        }
                    }
                    if device.active {
                        Text("Disconnect the Vision desktop, then refresh to test this device.")
                    } else if setup.usbStatus?.previewVersion != 1 {
                        Text("Update the Linux relay to 1.7.12 or later to run live tests.")
                    }
                } else if setup.state.busy {
                    ProgressView("Checking USB devices…")
                } else if setup.usbStatus != nil {
                    Label(devices.isEmpty ? "Connect a USB \(kind.rawValue) to the relay, then refresh." :
                            "Connect only one USB \(kind.rawValue) for the test.",
                          systemImage: kind.symbol)
                }
                if !setup.usbMessage.isEmpty {
                    Text(setup.usbMessage).foregroundStyle(.secondary)
                }
                if device != nil, setup.canUseUSBInput {
                    if kind == .keyboard {
                        KeyboardTestDisplay(display: readings.display, live: testing && readings.live)
                            .privacySensitive()
                        Text("Try individual keys or shortcuts. Keys light up briefly and aren’t saved. Avoid typing passwords.")
                            .font(.callout).foregroundStyle(.secondary)
                    } else {
                        MouseTestDisplay(display: readings.display, live: testing && readings.live,
                                         center: readings.center)
                    }
                    Text(testing ? "Test ends after one minute or when you leave this tab." :
                            "Enable this device in Vision → Edit Bookmark → Connection.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        }
        .onDisappear { if testing { setup.stopUSBTest() } }
    }
}

struct KeyboardTestDisplay: View {
    let display: USBTestDisplay
    let live: Bool

    // Key positions are HID usages. The prominent readout also covers
    // extended keyboards, navigation keys and the separate number pad.
    private static let rows: [[Int]] = [
        [41,58,59,60,61,62,63,64,65,66,67,68,69],
        [53,30,31,32,33,34,35,36,37,38,39,45,46,42],
        [43,20,26,8,21,23,28,24,12,18,19,47,48,49],
        [57,4,22,7,9,10,11,13,14,15,51,52,40],
        [225,29,27,6,25,5,17,16,54,55,56,229],
        [224,227,226,44,230,231,228,80,82,81,79]
    ]
    private static func width(_ key: Int) -> CGFloat {
        switch key {
        case 44: 4.8
        case 225,229: 2.35
        case 40,42,57: 1.85
        case 43,49,224,228: 1.4
        default: 1
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if live && !display.chord.isEmpty {
                    Text(verbatim: display.chord.prefix(8).map(USBKeyLabel.name).joined(separator: "  +  "))
                        .font(.title2.bold()).foregroundStyle(.cyan)
                } else {
                    Text(live ? "Press a key or shortcut" : "Keyboard test")
                        .font(.headline).foregroundStyle(.secondary)
                }
            }
            .lineLimit(2).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .accessibilityIdentifier("usb-keyboard-chord")
            ForEach(Self.rows.indices, id: \.self) { index in
                let row = Self.rows[index]
                GeometryReader { proxy in
                    let units = row.reduce(CGFloat.zero) { $0 + Self.width($1) }
                    let unit = (proxy.size.width - 4 * CGFloat(row.count - 1)) / units
                    HStack(spacing: 4) {
                        ForEach(row, id: \.self) { key in
                            let highlighted = live && display.keys.contains(key)
                            Text(verbatim: USBKeyLabel.keycap(key))
                                .font(.system(size: index == 0 ? 13 : 16, weight: .semibold, design: .rounded))
                                .lineLimit(1).minimumScaleFactor(0.72)
                                .frame(width: max(0, Self.width(key) * unit), height: proxy.size.height)
                                .foregroundStyle(highlighted ? Color.black : Color.primary)
                                .background(highlighted ? Color.cyan : Color.primary.opacity(0.11),
                                            in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .frame(height: index == 0 ? 32 : 40)
                .accessibilityHidden(true)
            }
        }
        .padding(14)
        .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct MouseTestDisplay: View {
    let display: USBTestDisplay
    let live: Bool
    let center: () -> Void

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
                            Text("Mouse test").font(.headline).foregroundStyle(.secondary)
                        }
                    }
                }
                VStack(spacing: 12) {
                    Text("Scroll wheel").font(.headline)
                    wheel
                    Text(display.wheelLabel).font(.callout.monospacedDigit())
                    if display.horizontal != 0 {
                        Text(display.horizontalLabel).font(.caption.monospacedDigit())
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
                Button("Recenter", systemImage: "scope", action: center).disabled(!live)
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

    private var wheel: some View {
        ZStack {
            Capsule().fill(.black.opacity(0.38))
            WheelGrooves(ticks: Double(display.wheel))
            .animation(.linear(duration: 0.09), value: display.wheel)
        }
        .frame(width: 48, height: 102)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(display.buttons & 2 == 0 ? Color.white.opacity(0.25) : .cyan, lineWidth: 2))
        .accessibilityHidden(true)
    }
}

/// Interpolate the full wheel distance before wrapping the repeating
/// pattern, so crossing a revolution never reverses visual direction.
nonisolated private struct WheelGrooves: View, Animatable {
    var ticks: Double
    var animatableData: Double {
        get { ticks }
        set { ticks = newValue }
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(-10...10, id: \.self) { index in
                Capsule().fill(index.isMultiple(of: 4) ? Color.cyan : Color.white.opacity(0.45))
                    .frame(width: 30, height: 3)
            }
        }
        .fixedSize()
        .offset(y: -ticks.truncatingRemainder(dividingBy: 480) * 11 / 120)
    }
}
