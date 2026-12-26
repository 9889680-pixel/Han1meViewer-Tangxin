import SwiftUI

struct CompatibleNavigationStack<Content: View>: View {
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        if #available(iOS 17.0, *) {
            let stack = NavigationStack {
                content()
            }
            if #available(iOS 26.0, *) {
                stack.scrollEdgeEffectStyle(.soft, for: .top)
            } else {
                stack
            }
        } else if #available(iOS 16.0, *) {
            NavigationStack {
                content()
            }
        } else {
            NavigationView {
                content()
            }
            .navigationViewStyle(.stack)
        }
    }
}
