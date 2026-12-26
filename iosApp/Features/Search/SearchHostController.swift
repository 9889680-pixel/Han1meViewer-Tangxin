import Combine
import SwiftUI
import UIKit
import Han1meShared

/// Shared state between the UIKit `UISearchController` search bar and the
/// SwiftUI search results/history content.
@MainActor
final class SearchPageModel: ObservableObject {
    /// Mirrored into `UISearchBar.text`. SwiftUI only writes this when it
    /// needs to change the field programmatically (history tap, clear, deep link).
    @Published var keyword: String = ""
    /// 仅外部程序化改写输入框（历史点击、清空、Deep Link）时变化；
    /// UISearchBar 自身打字只更新 keyword，不发布它，避免回写打断中文拼音组字。
    @Published private(set) var programmaticEditID = UUID()
    /// Bumped when the user submits a keyword from the keyboard search button
    /// or selects a search-history row.
    @Published private(set) var submitToken = UUID()
    /// Bumped when the page should return to the history / idle state.
    @Published private(set) var historyToken = UUID()
    /// Bumped when the tab is re-selected and the pushed detail page needs to pop.
    @Published private(set) var popToken = UUID()

    /// Programmatic update (history selection / clear / deep link): syncs into UISearchBar.
    func setKeyword(_ value: String) {
        if keyword != value {
            keyword = value
        }
        programmaticEditID = UUID()
    }

    /// Typing from UISearchBar. Never echo back into the field so IME marked
    /// text (Chinese pinyin composition) stays intact.
    func setKeywordFromSearchBar(_ value: String) {
        guard keyword != value else { return }
        keyword = value
    }

    func submit() {
        submitToken = UUID()
    }

    func showHistory() {
        historyToken = UUID()
    }

    func requestPopToRoot() {
        popToken = UUID()
    }
}

/// UIKit host for the search tab. Mirrors Aidoku's setup: the search tab's
/// view controller owns a `UISearchController` in `navigationItem.searchController`,
/// which iOS 26's `UISearchTab.automaticallyActivatesSearch` integrates into
/// the expanded tab-bar search field and focuses automatically on tap.
@MainActor
final class SearchHostController: UIViewController, UISearchBarDelegate {
    private let environment: SharedAppEnvironment
    private let navigationModel: AppNavigationModel
    private let tabBarVisibility: TabBarVisibilityController
    private let pageModel = SearchPageModel()
    private let searchController = UISearchController(searchResultsController: nil)
    private var cancellables = Set<AnyCancellable>()
    private var lastSyncedProgrammaticEditID: UUID?

    init(
        environment: SharedAppEnvironment,
        navigationModel: AppNavigationModel,
        tabBarVisibility: TabBarVisibilityController
    ) {
        self.environment = environment
        self.navigationModel = navigationModel
        self.tabBarVisibility = tabBarVisibility
        super.init(nibName: nil, bundle: nil)
        // Must be attached in init (before viewDidLoad); otherwise the iOS 26
        // UISearchTab search field fails to activate on the first tap.
        navigationItem.searchController = searchController
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "搜索"
        view.backgroundColor = .systemBackground

        navigationItem.largeTitleDisplayMode = .always
        navigationItem.preferredSearchBarPlacement = .stacked
        navigationItem.hidesSearchBarWhenScrolling = false

        searchController.hidesNavigationBarDuringPresentation = true
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.delegate = self
        searchController.searchBar.placeholder = "搜索影片、标签或作者"
        searchController.searchBar.autocapitalizationType = .none
        searchController.searchBar.autocorrectionType = .no
        searchController.searchBar.searchTextField.clearButtonMode = .whileEditing

        let root = SearchContentView(
            environment: environment,
            pageModel: pageModel,
            navigationModel: navigationModel,
            onNavigationDepthChange: { [weak self] isPushed in
                Task { @MainActor [weak self] in
                    self?.setOuterNavigationBarHidden(isPushed)
                }
            }
        )
        .environment(\.searchFeature, environment.searchFeature())
        .environment(\.tabBarVisibility, tabBarVisibility)

        let hosting = UIHostingController(rootView: AnyView(root))
        hosting.view.backgroundColor = .systemBackground
        addChild(hosting)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        hosting.didMove(toParent: self)

        lastSyncedProgrammaticEditID = pageModel.programmaticEditID
        pageModel.$programmaticEditID
            .receive(on: RunLoop.main)
            .sink { [weak self] editID in
                guard let self, editID != self.lastSyncedProgrammaticEditID else { return }
                self.lastSyncedProgrammaticEditID = editID
                let text = self.pageModel.keyword
                let searchBar = self.searchController.searchBar
                guard searchBar.text != text else { return }
                searchBar.text = text
            }
            .store(in: &cancellables)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Returning to the search tab should always show its navigation bar
        // (it may have been hidden while a result's detail page was pushed).
        if let navigationController, navigationController.isNavigationBarHidden {
            navigationController.setNavigationBarHidden(false, animated: false)
        }
    }

    /// Focus the search field (used for re-tapping the already selected search tab
    /// and after programmatic navigation to the search tab).
    func activateSearchField() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.view.window != nil else { return }
            let searchBar = self.searchController.searchBar
            if !searchBar.isFirstResponder {
                searchBar.becomeFirstResponder()
            }
        }
    }

    func popToRoot() {
        pageModel.requestPopToRoot()
    }

    /// Pushed result detail pages live in an inner SwiftUI NavigationStack;
    /// hide the outer UIKit navigation bar/search bar while they are on screen.
    func setOuterNavigationBarHidden(_ hidden: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let navigationController = self.navigationController else { return }
            guard navigationController.isNavigationBarHidden != hidden else { return }
            navigationController.setNavigationBarHidden(hidden, animated: true)
            if hidden {
                self.view.endEditing(true)
            }
        }
    }

    // MARK: - UISearchBarDelegate

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        pageModel.setKeywordFromSearchBar(searchText)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        pageModel.setKeywordFromSearchBar(searchBar.text ?? "")
        pageModel.submit()
        searchBar.resignFirstResponder()
    }

    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        searchBar.text = ""
        pageModel.setKeywordFromSearchBar("")
        pageModel.showHistory()
        searchBar.resignFirstResponder()
    }
}
