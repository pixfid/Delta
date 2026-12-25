import Network
import Observation

@MainActor @Observable
final class Reachability {
    private(set) var isOnline = true
    private(set) var isExpensive = false
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let monitor = NWPathMonitor()

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            let expensive = path.isExpensive || path.isConstrained
            Task { @MainActor in self?.update(online: online, expensive: expensive) }
        }
        monitor.start(queue: DispatchQueue(label: "app.projectdelta.reachability", qos: .utility))
    }

    private func update(online: Bool, expensive: Bool) {
        guard online != isOnline || expensive != isExpensive else { return }
        isOnline = online
        isExpensive = expensive
        onChange?()
    }
}
