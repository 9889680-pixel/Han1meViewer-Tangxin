import SwiftUI
import UIKit

/// Drives the visibility of the app's UIKit `UITabBarController` tab bar.
/// Pushed SwiftUI sub-pages call `acquireHidden()` on appear and `release()`
/// on disappear via `hidesTabBarOnAppear()`.
@MainActor
final class TabBarVisibilityController: ObservableObject {
    @Published private(set) var visibility: Visibility = .visible

    /// Reference count of pushed sub-pages currently asking the tab bar to
    /// stay hidden. Multiple-level pushes (e.g. detail → another detail) keep
    /// the tab bar hidden until the whole chain pops.
    private var hiddenRequesters: Int = 0
    private var isRequestingHidden = false

    func acquireHidden(animated: Bool = true) {
        hiddenRequesters += 1
        syncState(animated: animated)
    }

    func release(animated: Bool = true) {
        hiddenRequesters = max(0, hiddenRequesters - 1)
        syncState(animated: animated)
    }

    private func syncState(animated: Bool) {
        let requestingHidden = hiddenRequesters > 0
        let target: Visibility = requestingHidden ? .hidden : .visible
        if visibility != target {
            if animated {
                withAnimation(.easeInOut(duration: requestingHidden ? 0.25 : 0.3)) {
                    visibility = target
                }
            } else {
                visibility = target
            }
        }
        guard requestingHidden != isRequestingHidden else { return }
        isRequestingHidden = requestingHidden
        TabBarVisibilityBridge.shared.setHiddenRequest(requestingHidden, controller: self, animated: animated)
    }
}

/// Bridges SwiftUI-driven hide requests to the UIKit tab bar controller, using
/// the native `setTabBarHidden(_:animated:)` transition on iOS 18+.
@MainActor
final class TabBarVisibilityBridge {
    static let shared = TabBarVisibilityBridge()

    private weak var tabBarController: UITabBarController?
    private var hiddenControllers: Set<ObjectIdentifier> = []

    private init() {}

    func attach(_ controller: UITabBarController) {
        tabBarController = controller
        hiddenControllers.removeAll()
        apply(animated: false)
    }

    func setHiddenRequest(_ hidden: Bool, controller: AnyObject, animated: Bool) {
        let id = ObjectIdentifier(controller)
        if hidden {
            hiddenControllers.insert(id)
        } else {
            hiddenControllers.remove(id)
        }
        apply(animated: animated)
    }

    private func apply(animated: Bool) {
        guard let tabBarController else { return }
        let hidden = !hiddenControllers.isEmpty
        if #available(iOS 18.0, *) {
            guard tabBarController.isTabBarHidden != hidden else { return }
            tabBarController.setTabBarHidden(hidden, animated: animated)
        } else {
            guard tabBarController.tabBar.isHidden != hidden else { return }
            tabBarController.tabBar.isHidden = hidden
        }
    }
}

extension View {
    /// Sub-page convenience: hide the tab bar on appear and restore it on
    /// disappear. Uses the shared `TabBarVisibilityController` so the UIKit
    /// tab bar animates out/in.
    @MainActor
    func hidesTabBarOnAppear() -> some View {
        modifier(HidesTabBarModifier())
    }
}

private struct HidesTabBarModifier: ViewModifier {
    @Environment(\.tabBarVisibility) private var injected: TabBarVisibilityController?
    @StateObject private var fallback = TabBarVisibilityController()
    @State private var didAcquireHidden = false

    private var controller: TabBarVisibilityController { injected ?? fallback }

    func body(content: Content) -> some View {
        content
            // Guard with `didAcquireHidden` so a cancelled interactive
            // back-swipe (which re-fires `.onAppear` without `.onDisappear`)
            // never leaks `hiddenRequesters`.
            .onAppear {
                guard !didAcquireHidden else { return }
                didAcquireHidden = true
                controller.acquireHidden(animated: true)
            }
            .onDisappear {
                guard didAcquireHidden else { return }
                didAcquireHidden = false
                controller.release(animated: true)
            }
    }
}

/// Optional environment slot for the shared TabBarVisibilityController.
/// Optional + custom EnvironmentKey (instead of @EnvironmentObject) so modal
/// sheets without the injected controller degrade gracefully to a fallback.
private struct TabBarVisibilityKey: EnvironmentKey {
    static let defaultValue: TabBarVisibilityController? = nil
}

extension EnvironmentValues {
    var tabBarVisibility: TabBarVisibilityController? {
        get { self[TabBarVisibilityKey.self] }
        set { self[TabBarVisibilityKey.self] = newValue }
    }
}
