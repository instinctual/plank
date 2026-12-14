import SwiftUI

struct PlankBookmarkFields: View {
    @Binding var draft: PlankBookmarkDraft
    let submit: () -> Void
    private enum Field { case address, name }
    @FocusState private var focus: Field?

    var body: some View {
        TextField("Address or hostname", text: $draft.host.address)
            .focused($focus, equals: .address)
            .autocorrectionDisabled()
#if !os(macOS)
            .textInputAutocapitalization(.never)
            .submitLabel(.next)
#endif
            .onAppear { if draft.isNew { focus = .address } }
            .onSubmit { focus = .name }
        TextField("Bookmark name", text: $draft.name)
            .focused($focus, equals: .name)
            .autocorrectionDisabled()
#if !os(macOS)
            .submitLabel(.done)
#endif
            .onSubmit(submit)
#if os(macOS)
        TextField("Port", text: $draft.port)
#else
        LabeledContent("Port") {
            TextField("28989", text: $draft.port)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numberPad)
                .frame(width: 130)
        }
#endif
#if PLANK_TABLET_RELAY
#if os(visionOS)
        Text("Relay Devices").font(.headline)
#endif
        Toggle("Use Wacom tablet", isOn: $draft.host.useWacomRelay)
            .accessibilityHint("Connect the selected tablet relay when opening this bookmark.")
            .accessibilityIdentifier("plank.bookmark.useWacomRelay")
#if os(visionOS)
        // Only Vision can share its drawing identity with Setup on this headset.
        Toggle("USB Keyboard", isOn: $draft.host.useRelayKeyboard)
            .accessibilityIdentifier("plank.bookmark.useRelayKeyboard")
        Toggle("USB Mouse", isOn: $draft.host.useRelayMouse)
            .accessibilityIdentifier("plank.bookmark.useRelayMouse")
        if draft.host.usbInputMask != 0 {
            Text("Connected USB devices control the selected desktop. Relay Setup can stay closed.")
                .font(.footnote).foregroundStyle(.secondary)
        }
#endif
#endif
    }
}
