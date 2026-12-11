import SwiftUI

/// What the pane beside a list shows. A new page has a new id, which starts a new stack: the pages opened before are gone.
struct DetailPage: Identifiable {
    let id = UUID()
    let view: AnyView

    init(_ view: some View) { self.view = AnyView(view) }
}

extension EnvironmentValues {
    /// Set where a list has a pane beside it (a wide window). Nil: pages are pushed over the list, as on the iPhone.
    @Entry var detailPage: Binding<DetailPage?>? = nil
}

/// A row that opens a page: in the pane beside the list when there is one, pushed over the list when not.
struct PaneLink<Destination: View, Label: View>: View {
    @Environment(\.detailPage) private var pane
    @ViewBuilder let destination: Destination
    @ViewBuilder let label: Label

    var body: some View {
        if let pane {
            Button { pane.wrappedValue = DetailPage(destination) } label: { label.contentShape(.rect) }
                .buttonStyle(.plain)
        } else {
            NavigationLink { destination } label: { label }
        }
    }
}

/// A list and the page a row opens, side by side in a wide window; the list alone otherwise (docs/ATLAS-AND-ANDROID-TABLETS.md).
/// The window decides, never the device: a narrow window or Split View stays one column.
struct SplitPanes<Content: View>: View {
    @Binding var detail: DetailPage?
    @Binding var isWide: Bool
    @ViewBuilder let list: Content

    /// The same width as on Android.
    private static var minimumWidth: CGFloat { 840 }

    var body: some View {
        Group {
            if isWide {
                HStack(spacing: 0) {
                    list.environment(\.detailPage, $detail).frame(width: 400)
                    Divider()
                    NavigationStack {
                        if let detail {
                            detail.view
                        } else {
                            ContentUnavailableView(
                                "Nothing selected", systemImage: "rectangle.righthalf.inset.filled",
                                description: Text("Choose an item from the list.")
                            )
                        }
                    }
                    .id(detail?.id)
                }
            } else {
                list
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= Self.minimumWidth } action: { isWide = $0 }
    }
}
