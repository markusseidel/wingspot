import SwiftUI

/// The large title at the top of a tab, drawn right under the status bar so all four tabs look the same.
/// The navigation bar is hidden on these screens. Screens that are pushed on top still get their own bar.
struct TabHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    /// The width of the screen's content on a wide screen, so the title lines up with it. Nil: the full width.
    var width: CGFloat?
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack {
            Text(title)
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer()
            // Evenly spaced, whatever the icons are: each trailing control is its own item.
            HStack(spacing: 16) {
                Group(subviews: trailing) { items in
                    ForEach(items) { $0.hoverEffect() }
                }
            }
            .font(.title3)
        }
        .padding(.horizontal, 20)
        // On the whole row, which can give up width. On the title alone it shrank to "…".
        .clearOfWindowControls()
        .frame(maxWidth: width ?? .infinity)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}

private extension View {
    /// A windowed iPad app has its close and resize buttons in the top left corner (iPadOS 26).
    @ViewBuilder func clearOfWindowControls() -> some View {
        if #available(iOS 26, *) {
            containerCornerOffset(.leading, sizeToFit: true)
        } else {
            self
        }
    }
}

extension TabHeader where Trailing == EmptyView {
    init(_ title: LocalizedStringKey) {
        self.title = title
        self.trailing = EmptyView()
    }
}

extension View {
    /// Puts the tab's large title above this view and hides the navigation bar.
    func tabHeader<Trailing: View>(
        _ title: LocalizedStringKey, width: CGFloat? = nil, @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        VStack(spacing: 0) {
            TabHeader(title: title, width: width, trailing: trailing)
            self.frame(maxHeight: .infinity)
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    func tabHeader(_ title: LocalizedStringKey, width: CGFloat? = nil) -> some View {
        tabHeader(title, width: width) { EmptyView() }
    }
}

extension EnvironmentValues {
    /// Goes up each time the bar button of the tab that is already shown is tapped.
    @Entry var scrollToTopRequest = 0
}

extension View {
    /// For the list at the root of a tab: tapping the tab's button again scrolls it back to the top.
    func scrollsToTopOnTabTap() -> some View {
        modifier(ScrollsToTopOnTabTap())
    }
}

private struct ScrollsToTopOnTabTap: ViewModifier {
    @Environment(\.scrollToTopRequest) private var request
    /// Not while a page covers the list: that tap goes back to the list, which keeps its place. The next one scrolls.
    @State private var isShown = false
    /// The request to scroll for. It only moves on while the list is shown.
    @State private var scrollRequest = 0

    func body(content: Content) -> some View {
        content
            .background(ScrollToTop(request: scrollRequest))
            .onAppear { isShown = true }
            .onDisappear { isShown = false }
            .onChange(of: request) {
                if isShown { scrollRequest += 1 }
            }
    }
}

/// Scrolls the list in front of it to the very top. This goes through UIKit because SwiftUI's `ScrollPosition` has no
/// effect on a `List`, and `ScrollViewReader` needs a first row to aim at and stops short of the top.
private struct ScrollToTop: UIViewRepresentable {
    let request: Int

    final class Coordinator {
        var done = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        context.coordinator.done = request
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        guard request != context.coordinator.done else { return }
        context.coordinator.done = request
        guard let scrollView = Self.scrollView(behind: view) else { return }
        let top = CGPoint(x: scrollView.contentOffset.x, y: -scrollView.adjustedContentInset.top)
        scrollView.setContentOffset(top, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// The closest scroll view that covers this view, which lies behind the list and has its size.
    private static func scrollView(behind view: UIView) -> UIScrollView? {
        let area = view.convert(view.bounds, to: nil)
        let middle = CGPoint(x: area.midX, y: area.midY)
        var ancestor = view.superview
        while let current = ancestor {
            var queue = [current]
            while !queue.isEmpty {
                let next = queue.removeFirst()
                if let scrollView = next as? UIScrollView, !scrollView.isHidden,
                   scrollView.convert(scrollView.bounds, to: nil).contains(middle),
                   scrollView.bounds.height > area.height / 2 {
                    return scrollView
                }
                queue.append(contentsOf: next.subviews)
            }
            ancestor = current.superview
        }
        return nil
    }
}

extension View {
    /// A form's main button, pinned to the bottom so it stays in reach while the fields scroll. The bar keeps one height:
    /// if it grew while typing, it would cover the field.
    func pinnedButton(
        _ title: LocalizedStringKey, shown: Bool = true, disabled: Bool, action: @escaping () -> Void
    ) -> some View {
        safeAreaInset(edge: .bottom) {
            if shown {
                Button(action: action) {
                    Text(title).frame(maxWidth: .infinity)
                }
                .buttonStyle(PinnedButtonStyle())
                .disabled(disabled)
                .readableWidth()
                .padding()
                .background(.regularMaterial)
            }
        }
    }
}

/// The look of the pinned button. Disabled, it is a grey pill with grey text: the system look turns almost black on the dark bar (#498).
private struct PinnedButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(isEnabled ? Color.white : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(isEnabled ? Color.accentColor : Color(.tertiarySystemFill), in: Capsule())
            .contentShape(.hoverEffect, Capsule())
            .hoverEffect()
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

extension View {
    /// Keeps buttons and text at a readable width in the middle of a wide screen (iPad). No effect on an iPhone.
    func readableWidth(_ width: CGFloat = 500) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }

    /// The same for a list or form: the rows stay at a readable width, and the whole screen still scrolls.
    func readableList(_ width: CGFloat = 700) -> some View {
        modifier(ReadableList(width: width))
    }
}

private struct ReadableList: ViewModifier {
    let width: CGFloat
    @State private var margin: CGFloat = 0

    func body(content: Content) -> some View {
        content
            // Safe area, not content margins: those are counted from under the iPad sidebar.
            .safeAreaPadding(.horizontal, margin)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { margin = max(0, ($0 - width) / 2) }
    }
}
