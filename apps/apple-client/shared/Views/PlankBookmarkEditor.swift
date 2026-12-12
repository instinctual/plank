import SwiftUI

/// Each platform supplies its display and video controls. Both Return and
/// the confirmation button submit the same validated bookmark.
struct PlankBookmarkEditor<Content: View>: View {
    @ObservedObject var store: HostStore
    @ObservedObject var client: PlankCoreClient
    let isNew: Bool
    let proposed: HostBookmark?
    @ViewBuilder var content: (@escaping () -> Void) -> Content

    @Environment(\.dismiss) private var dismiss
    @State private var pendingEdit: HostBookmark?
    @State private var saving = false

    private var title: String { isNew ? "Add Workstation" : "Edit Workstation" }
    private var confirm: some View {
        Button(isNew ? "Add" : "Save", action: requestSave)
            .disabled(proposed == nil || saving)
            .buttonStyle(.borderedProminent)
    }

    var body: some View {
        Group {
#if os(macOS)
            VStack(spacing: 18) {
                Text(title).font(.title2)
                content(requestSave)
                HStack {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    confirm.keyboardShortcut(.defaultAction)
                }
            }
            .padding(24).frame(width: 480)
#else
            NavigationStack {
                content(requestSave)
                    .navigationTitle(title)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { dismiss() }.disabled(saving)
                        }
                        ToolbarItem(placement: .confirmationAction) { confirm }
                    }
            }
#endif
        }
#if os(visionOS)
        .interactiveDismissDisabled()
#else
        .interactiveDismissDisabled(saving)
#endif
        .disabled(saving)
        .overlay {
            if saving { ProgressView("Closing workstation session…").padding(24) }
        }
        .alert(item: $pendingEdit) { edited in
            Alert(title: Text("Close the workstation session?"),
                  message: Text("These changes require closing the session and signing in again."),
                  primaryButton: .cancel(),
                  secondaryButton: .destructive(Text("Close Session and Save")) {
                      saving = true
                      Task {
                          await client.closeSessionForBookmarkChange(edited)
                          store.update(edited)
                          dismiss()
                      }
                  })
        }
    }

    private func requestSave() {
        guard !saving, pendingEdit == nil, let proposed else { return }
        if isNew {
            store.add(proposed)
        } else if client.requiresSessionCloseForBookmark(proposed) {
            pendingEdit = proposed
            return
        } else {
            if let original = store.hosts.first(where: { $0.id == proposed.id }) {
                client.invalidateBookmark(original, replacingWith: proposed)
            }
            store.update(proposed)
        }
        dismiss()
    }
}
