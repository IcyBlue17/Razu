#if os(iOS)
import RazuCore
import UIKit

/// Placeholder search across every source that supports it.
final class SearchViewController: UITableViewController, UISearchResultsUpdating {
    private let context: AppContext
    private var results: [(source: Source, track: RemoteTrack)] = []
    private var searchTask: Task<Void, Never>?

    init(context: AppContext) {
        self.context = context
        super.init(style: .plain)
        title = "搜索"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        let search = UISearchController(searchResultsController: nil)
        search.searchResultsUpdater = self
        navigationItem.searchController = search
    }

    func updateSearchResults(for searchController: UISearchController) {
        let query = searchController.searchBar.text ?? ""
        searchTask?.cancel()
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, !query.isEmpty else { return }
            var found: [(Source, RemoteTrack)] = []
            for case let searcher as any Searching in context.registry.all {
                let tracks = await (try? searcher.search(query, limit: 20)) ?? []
                found += tracks.map { (searcher.source, $0) }
            }
            guard !Task.isCancelled else { return }
            results = found
            tableView.reloadData()
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        results.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let result = results[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var content = UIListContentConfiguration.subtitleCell()
        content.text = result.track.title
        content.secondaryText = "\(result.track.artist) · \(result.source.displayName)"
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let result = results[indexPath.row]
        Task {
            guard let variant = try? await context.store.ingest(result.track, from: result.source.id),
                  let track = try? await context.store.track(variant.trackID)
            else { return }
            context.player.play([QueueItem(track: track, candidates: [variant])])
        }
    }
}
#endif
