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
        Toggle("Use Wacom tablet", isOn: $draft.host.useWacomRelay)
            .accessibilityHint("Connect the selected tablet relay when opening this bookmark.")
            .accessibilityIdentifier("plank.bookmark.useWacomRelay")
#endif
    }
}
