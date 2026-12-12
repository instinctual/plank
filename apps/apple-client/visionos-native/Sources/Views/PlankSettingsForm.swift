import SwiftUI

/// Both sheets keep the system navigation bar and section picker in place.
/// Only the active form scrolls. Switching tabs starts at the first row.
struct PlankSettingsForm<Page: Hashable & RawRepresentable, Rows: View>: View where Page.RawValue == String {
    let title: LocalizedStringKey
    let pages: [Page]
    @Binding var selection: Page
    let warning: String?
    let rows: Rows

    init(title: LocalizedStringKey, pages: [Page], selection: Binding<Page>,
         warning: String? = nil, @ViewBuilder rows: () -> Rows) {
        self.title = title
        self.pages = pages
        _selection = selection
        self.warning = warning
        self.rows = rows()
    }

    var body: some View {
        VStack(spacing: 8) {
            Picker(title, selection: $selection) {
                ForEach(pages, id: \.self) { page in
                    Text(page.rawValue).tag(page)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 26)
            Form { rows }
                .id(selection)
                .scrollBounceBehavior(.basedOnSize)
            if let warning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
            }
        }
        .frame(minWidth: 740, idealWidth: 800, minHeight: 550, idealHeight: 610)
    }
}
