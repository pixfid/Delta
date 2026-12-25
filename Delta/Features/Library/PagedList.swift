import Observation
import SwiftUI

/// A list that grows page by page as it is scrolled.
@MainActor @Observable
final class PagedList<Element: Identifiable & Sendable> where Element.ID: Sendable {
    typealias Load = @Sendable (_ offset: Int) async throws -> [Element]

    private(set) var items: [Element] = []
    private(set) var isComplete = false
    private(set) var failure: (any Error)?
    @ObservationIgnored private let pageSize: Int
    @ObservationIgnored private var load: Load
    @ObservationIgnored private var seen: Set<Element.ID> = []
    /// Rows asked for, repeats included: the server's offset.
    @ObservationIgnored private var offset = 0
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    init(pageSize: Int, load: @escaping Load) {
        self.pageSize = pageSize
        self.load = load
    }

    func reset(_ newLoad: Load? = nil) async {
        generation += 1
        loading?.cancel()
        loading = nil
        if let newLoad { load = newLoad }
        offset = 0
        isComplete = false
        failure = nil
        await more(replacing: true)
    }

    /// Call when `item` appears: loads the next page near the end.
    func reached(_ item: Element) {
        guard !isComplete, failure == nil, loading == nil, let index = items.suffix(pageSize / 2).firstIndex(where: { $0.id == item.id }),
              index >= items.count - pageSize / 2 else { return }
        Task { await more() }
    }

    func more(replacing: Bool = false) async {
        guard loading == nil, !isComplete else { return }
        let current = generation
        failure = nil
        let task = Task { [load, offset] in
            let result: Result<[Element], any Error>
            do { result = .success(try await load(offset)) } catch { result = .failure(error) }
            guard current == generation else { return }
            loading = nil
            switch result {
            case .success(let page):
                if replacing { items = []; seen = [] }
                self.offset += page.count
                isComplete = page.count < pageSize
                // A library that changes between pages may repeat a row.
                items += page.filter { seen.insert($0.id).inserted }
            case .failure(let error):
                if !(error is CancellationError) { failure = error }
            }
        }
        loading = task
        await task.value
    }
}

/// The last row of a paged list: progress, or a way to go on after a failure.
struct PageFooter<Element: Identifiable & Sendable>: View where Element.ID: Sendable {
    let list: PagedList<Element>

    var body: some View {
        if let failure = list.failure {
            FailureState(error: failure) { Task { await list.more() } }
        } else if !list.isComplete {
            LoadingState()
        }
    }
}
