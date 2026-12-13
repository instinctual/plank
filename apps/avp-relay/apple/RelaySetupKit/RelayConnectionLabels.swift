// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// A Setup → Relay management exchange that actually completed.
public struct RelayVerifiedConnection: Equatable, Sendable {
    public let transport: String
    public let at: Date

    public init(transport: String, at: Date) {
        self.transport = transport
        self.at = at
    }
}

/// Labels for the three Setup and testing connections. Each is derived from
/// what actually happened, never from what was requested or last selected:
///
/// - Setup connection: this app's management link to the Relay.
/// - Tablet → Relay: how the Wacom is attached to the Relay.
/// - Preview transport: the link that delivered the tablet test's samples.
public enum RelayConnectionLabels {
    public static let setupConnectionTitle = "Setup connection"
    public static let tabletToRelayTitle = "Tablet → Relay"
    public static let previewTransportTitle = "Preview transport"
    public static let requestedPreviewTitle = "Requested preview transport"

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// Never claims a live link while idle: only an operation in progress on a
    /// verified connection is "Connected".
    public static func setupConnection(selectedTransport: String?,
                                       lastVerified: RelayVerifiedConnection?,
                                       operationConnected: Bool) -> String {
        if operationConnected, let lastVerified {
            return "Connected over \(lastVerified.transport)"
        }
        if let lastVerified {
            return "Last verified over \(lastVerified.transport) at \(time(lastVerified.at))"
        }
        if let selectedTransport {
            return "\(selectedTransport) · not verified yet"
        }
        return "No relay selected"
    }

    public static func tabletToRelay(usb: Bool, bluetoothSelected: Bool) -> String {
        if usb { return "USB" }
        if bluetoothSelected { return "Bluetooth" }
        return "No tablet selected"
    }

    /// Available drawing routes, independent of how the tablet was paired.
    public static func drawingOptions(bluetooth: Bool, network: Bool) -> String {
        switch (bluetooth, network) {
        case (true, true): "Bluetooth or network"
        case (false, true): "Network"
        case (true, false): "Bluetooth"
        case (false, false): "No drawing route"
        }
    }

    /// The transport of the connection that supplied the samples on screen.
    public static func previewTransport(active: String?, observing: Bool) -> String {
        if let active { return active }
        return observing ? "Connecting…" : "Not running"
    }

    /// A completed diagnostic is a previous result, stated with its context.
    public static func lastResultTitle(_ kind: String, transport: String?, finished: Date) -> String {
        [kind, transport, time(finished)].compactMap { $0 }.joined(separator: " · ")
    }
}
