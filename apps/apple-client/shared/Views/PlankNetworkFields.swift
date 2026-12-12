import SwiftUI

struct PlankNetworkFields: View {
    @AppStorage(PlankNetwork.automaticKey) private var automaticMTU = true
    @AppStorage(PlankNetwork.manualKey) private var manualPayload = PlankNetwork.manualDefault

    var body: some View {
        Section {
            Toggle("Determine QUIC MTU automatically", isOn: $automaticMTU)
            if !automaticMTU {
                LabeledContent("Maximum QUIC UDP payload") {
                    TextField("Bytes", text: $manualPayload)
#if !os(macOS)
                        .keyboardType(.numberPad)
#endif
                        .multilineTextAlignment(.trailing)
                        .frame(width: 120)
                        .accessibilityLabel("Maximum QUIC UDP payload in bytes")
                    Text("bytes")
                }
                if PlankNetwork.manualPayload(manualPayload) == nil {
                    Text(PlankNetwork.manualHint).foregroundStyle(.orange)
                }
            }
        } header: { Text("Packet size") } footer: {
            Text(automaticMTU
                 ? "PLANK checks the active network interface each time you connect."
                 : "Enter the payload without IP or UDP headers. PLANK reserves 20 bytes of headroom.")
        }
    }
}
