import SwiftUI
import UIKit
import Han1meShared

/// Cross-page navigation state shared by SwiftUI and the UIKit tab bar.
@MainActor
final class AppNavigationModel: ObservableObject {
    @Published var searchLaunchRequest: SearchLaunchRequest?
    weak var tabBarController: MainTabBarController?

    func openSearch(keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchLaunchRequest = SearchLaunchRequest(
            sectionKey: "keyword",
            sectionTitle: trimmed,
            keyword: trimmed
        )
        tabBarController?.selectSearchTab(activateSearchField: true)
    }
}

/// UINavigationController subclass that preserves its tab bar item when
/// hosting SwiftUI content (workaround mirrored from Aidoku's NavigationController).
final class TabBarNavigationController: UINavigationController {
    private var storedTabBarItem: UITabBarItem?
    override var tabBarItem: UITabBarItem! {
        get { storedTabBarItem ?? super.tabBarItem }
        set { storedTabBarItem = newValue }
    }
}

/// Root tab bar controller modeled after Aidoku's `TabBarController`:
/// - iOS 26: `UITab` fixed tabs + `UISearchTab` whose `automaticallyActivatesSearch = true`
///   lets the system expand the tab bar search field and focus it immediately.
/// - The search tab's root view controller owns a `UISearchController` in
///   `navigationItem.searchController` (required for the native search-tab behavior).
final class MainTabBarController: UITabBarController, UITabBarControllerDelegate {
    private let environment: SharedAppEnvironment
    private let navigationModel: AppNavigationModel

    private let homeVisibility = TabBarVisibilityController()
    private let historyVisibility = TabBarVisibilityController()
    private let favoritesVisibility = TabBarVisibilityController()
    private let mineVisibility = TabBarVisibilityController()
    private let searchVisibility = TabBarVisibilityController()

    private var homeHosting: UIViewController!
    private var historyHosting: UIViewController!
    private var favoritesHosting: UIViewController!
    private var mineHosting: UIViewController!
    private var searchNavigationController: TabBarNavigationController!
    private var searchHostController: SearchHostController!
    private var searchTab: AnyObject?

    init(environment: SharedAppEnvironment, navigationModel: AppNavigationModel) {
        self.environment = environment
        self.navigationModel = navigationModel
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        view.backgroundColor = .systemBackground
        view.tintColor = .systemRed
        tabBar.tintColor = .systemRed
        tabBar.unselectedItemTintColor = .label
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior = .never
        }

        let searchFeature = environment.searchFeature()

        let homeRoot = AnyView(
            HomeView(environment: environment)
                .environment(\.tabBarVisibility, homeVisibility)
                .environment(\.searchFeature, searchFeature)
                .tint(.red)
        )
        let historyRoot = AnyView(
            HistoryTabView(environment: environment)
                .environment(\.tabBarVisibility, historyVisibility)
                .environment(\.searchFeature, searchFeature)
                .tint(.red)
        )
        let favoritesRoot = AnyView(
            FavoritesTabView(environment: environment)
                .environment(\.tabBarVisibility, favoritesVisibility)
                .environment(\.searchFeature, searchFeature)
                .tint(.red)
        )
        let mineRoot = AnyView(
            MineView(environment: environment)
                .environment(\.tabBarVisibility, mineVisibility)
                .environment(\.searchFeature, searchFeature)
                .tint(.red)
        )

        let homeController = makeHostingController(homeRoot)
        let historyController = makeHostingController(historyRoot)
        let favoritesController = makeHostingController(favoritesRoot)
        let mineController = makeHostingController(mineRoot)
        homeHosting = homeController
        historyHosting = historyController
        favoritesHosting = favoritesController
        mineHosting = mineController

        let searchHost = SearchHostController(
            environment: environment,
            navigationModel: navigationModel,
            tabBarVisibility: searchVisibility
        )
        searchHostController = searchHost
        let searchNav = TabBarNavigationController(rootViewController: searchHost)
        searchNav.navigationBar.prefersLargeTitles = true
        searchNav.navigationBar.tintColor = .systemRed
        searchNavigationController = searchNav

        if #available(iOS 26.0, *) {
            let homeTab = UITab(
                title: "首页",
                image: UIImage(systemName: "house.fill"),
                identifier: "home"
            ) { _ in homeController }
            let historyTab = UITab(
                title: "历史",
                image: UIImage(systemName: "clock.fill"),
                identifier: "history"
            ) { _ in historyController }
            let favoritesTab = UITab(
                title: "收藏",
                image: UIImage(systemName: "heart.fill"),
                identifier: "favorites"
            ) { _ in favoritesController }
            let mineTab = UITab(
                title: "我的",
                image: UIImage(systemName: "person.crop.circle.fill"),
                identifier: "mine"
            ) { _ in mineController }

            let fixedTabs = [homeTab, historyTab, favoritesTab, mineTab]
            fixedTabs.forEach {
                $0.allowsHiding = false
                $0.preferredPlacement = .fixed
            }

            // Aidoku 同款：UISearchTab + automaticallyActivatesSearch = true，
            // 点底栏搜索按钮时由系统展开搜索框并自动聚焦弹出键盘。
            let tab = UISearchTab { _ in searchNav }
            tab.automaticallyActivatesSearch = true
            searchTab = tab
            var allTabs = fixedTabs
            allTabs.append(tab)
            tabs = allTabs
        } else {
            homeHosting.tabBarItem = UITabBarItem(title: "首页", image: UIImage(systemName: "house.fill"), tag: 0)
            historyHosting.tabBarItem = UITabBarItem(title: "历史", image: UIImage(systemName: "clock.fill"), tag: 1)
            favoritesHosting.tabBarItem = UITabBarItem(title: "收藏", image: UIImage(systemName: "heart.fill"), tag: 2)
            mineHosting.tabBarItem = UITabBarItem(title: "我的", image: UIImage(systemName: "person.crop.circle.fill"), tag: 3)
            searchNav.tabBarItem = UITabBarItem(tabBarSystemItem: .search, tag: 4)
            setViewControllers(
                [homeHosting, historyHosting, favoritesHosting, mineHosting, searchNav],
                animated: false
            )
        }

        navigationModel.tabBarController = self
        TabBarVisibilityBridge.shared.attach(self)
    }

    private func makeHostingController(_ rootView: AnyView) -> UIHostingController<AnyView> {
        let controller = UIHostingController(rootView: rootView)
        controller.view.backgroundColor = .systemBackground
        return controller
    }

    // MARK: - Programmatic tab selection

    func selectSearchTab(activateSearchField: Bool) {
        let alreadySelected = selectedViewController === searchNavigationController
        if #available(iOS 26.0, *), let searchTab = searchTab as? UITab {
            if selectedTab !== searchTab {
                selectedTab = searchTab
            }
        } else if selectedViewController !== searchNavigationController {
            selectedViewController = searchNavigationController
        }
        if activateSearchField || alreadySelected {
            if alreadySelected {
                searchHostController?.popToRoot()
            }
            searchHostController?.activateSearchField()
        }
    }

    // MARK: - UITabBarControllerDelegate

    @available(iOS 18.0, *)
    func tabBarController(_ tabBarController: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
        guard tab === tabBarController.selectedTab else { return true }
        if let searchTab = self.searchTab as? UITab, tab === searchTab {
            searchHostController?.activateSearchField()
        }
        popToRoot(in: tab.viewController)
        return false
    }

    @available(iOS 18.0, *)
    func tabBarController(
        _ tabBarController: UITabBarController,
        didSelectTab selectedTab: UITab,
        previousTab: UITab?
    ) {
        popToRoot(in: selectedTab.viewController)
    }

    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        if #available(iOS 18.0, *) {
            return true
        }
        guard viewController === selectedViewController else { return true }
        if viewController === searchNavigationController {
            searchHostController?.activateSearchField()
        }
        popToRoot(in: viewController)
        return false
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        if #available(iOS 18.0, *) {
            return
        }
        popToRoot(in: viewController)
    }

    /// Returns the selected tab to its root page (same behavior as the old
    /// SwiftUI tab-selection signal implementation).
    private func popToRoot(in root: UIViewController?) {
        guard let root else { return }
        var queue: [UIViewController] = [root]
        while !queue.isEmpty {
            let current = queue.removeFirst()
            if current === searchNavigationController || current === searchHostController {
                searchHostController?.popToRoot()
                return
            }
            if let nav = current as? UINavigationController, nav.viewControllers.count > 1 {
                nav.popToRootViewController(animated: true)
                return
            }
            queue.append(contentsOf: current.children)
        }
    }
}

/// Hosts the UIKit tab bar controller as the SwiftUI app's root view.
struct AppTabBarHost: UIViewControllerRepresentable {
    let environment: SharedAppEnvironment
    @ObservedObject var navigationModel: AppNavigationModel

    func makeUIViewController(context: Context) -> MainTabBarController {
        let controller = MainTabBarController(environment: environment, navigationModel: navigationModel)
        navigationModel.tabBarController = controller
        return controller
    }

    func updateUIViewController(_ uiViewController: MainTabBarController, context: Context) {}
}
