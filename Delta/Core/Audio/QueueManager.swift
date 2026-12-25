import Foundation

enum RepeatMode: String, Codable, Sendable { case off, all, one }

/// One place in the queue: the same song may be queued twice.
struct QueueItem: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let song: Song
    init(_ song: Song) { id = UUID(); self.song = song }
}

/// The order of playback. A plain value without audio or UI, so every rule is testable.
struct QueueManager: Codable, Hashable, Sendable {
    private(set) var items: [QueueItem] = []
    private(set) var index: Int?
    private(set) var isShuffled = false
    var repeatMode: RepeatMode = .off
    /// Item ids in their unshuffled order; kept only while shuffled.
    private var originalOrder: [UUID] = []

    var current: QueueItem? { index.map { items[$0] } }
    var isEmpty: Bool { items.isEmpty }
    var upcoming: ArraySlice<QueueItem> { index.map { items[($0 + 1)...] } ?? items[...] }

    init() {}

    init(songs: [Song], startAt start: Int?, shuffled: Bool = false, repeatMode: RepeatMode = .off) {
        self.repeatMode = repeatMode
        items = songs.map(QueueItem.init)
        guard !items.isEmpty else { return }
        if shuffled {
            // Without a chosen song a shuffled album starts anywhere.
            index = start ?? items.indices.randomElement()
            setShuffled(true)
        } else {
            index = min(max(start ?? 0, 0), items.count - 1)
        }
    }

    /// - Parameter automatic: the song ended by itself, so "repeat one" applies.
    func nextIndex(automatic: Bool) -> Int? {
        guard let index else { return nil }
        if automatic, repeatMode == .one { return index }
        if index + 1 < items.count { return index + 1 }
        return repeatMode == .off ? nil : 0
    }

    func previousIndex() -> Int? {
        guard let index else { return nil }
        if index > 0 { return index - 1 }
        return repeatMode == .all && items.count > 1 ? items.count - 1 : nil
    }

    func position(of id: UUID) -> Int? { items.firstIndex { $0.id == id } }

    mutating func select(_ newIndex: Int) {
        guard items.indices.contains(newIndex) else { return }
        index = newIndex
    }

    mutating func playNext(_ songs: [Song]) {
        let new = songs.map(QueueItem.init)
        guard let index, let current else { return start(new) }
        if isShuffled {
            let place = originalOrder.firstIndex(of: current.id).map { $0 + 1 } ?? originalOrder.count
            originalOrder.insert(contentsOf: new.map(\.id), at: place)
        }
        items.insert(contentsOf: new, at: index + 1)
    }

    mutating func append(_ songs: [Song]) {
        let new = songs.map(QueueItem.init)
        guard index != nil else { return start(new) }
        if isShuffled { originalOrder += new.map(\.id) }
        items += new
    }

    private mutating func start(_ new: [QueueItem]) {
        guard !new.isEmpty else { return }
        items = new
        index = 0
        originalOrder = isShuffled ? new.map(\.id) : []
    }

    /// Removes a song that isn't playing now.
    mutating func remove(_ id: UUID) {
        guard let position = position(of: id), position != index else { return }
        items.remove(at: position)
        originalOrder.removeAll { $0 == id }
        if let index, position < index { self.index = index - 1 }
    }

    /// Offsets are those of `upcoming`, as a list reports a drag.
    mutating func moveUpcoming(from source: IndexSet, to destination: Int) {
        guard let index else { return }
        let base = index + 1
        guard source.allSatisfy({ items.indices.contains($0 + base) }), (0...items.count - base).contains(destination) else { return }
        let moved = source.map { items[$0 + base] }
        let before = source.count { $0 < destination }
        for offset in source.reversed() { items.remove(at: offset + base) }
        items.insert(contentsOf: moved, at: base + destination - before)
    }

    mutating func clearUpcoming() {
        guard let index else { return }
        items.removeSubrange((index + 1)...)
        let left = Set(items.map(\.id))
        originalOrder.removeAll { !left.contains($0) }
    }

    /// Shuffling keeps the current song playing and puts the rest after it;
    /// turning it off returns the original order around the current song.
    mutating func setShuffled(_ on: Bool) {
        guard on != isShuffled else { return }
        isShuffled = on
        guard let index, let current else { originalOrder = []; return }
        if on {
            originalOrder = items.map(\.id)
            items.remove(at: index)
            items.shuffle()
            items.insert(current, at: 0)
            self.index = 0
        } else {
            let places = Dictionary(uniqueKeysWithValues: originalOrder.enumerated().map { ($1, $0) })
            items.sort { places[$0.id, default: .max] < places[$1.id, default: .max] }
            self.index = position(of: current.id)
            originalOrder = []
        }
    }
}
