import AppKit
import Observation
import os

/// One tip as the page shows it. A plain value, because StoreKit's `Product`
/// can't be made in tests.
struct Tip: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let displayPrice: String
    let price: Decimal
}

enum TipOutcome: Equatable, Sendable {
    case success, cancelled
    /// Ask to Buy: the approval arrives later through `updates()`.
    case pending
}

/// What `TipStore` needs from StoreKit.
@MainActor
protocol TipBackend: AnyObject {
    func load(_ ids: [String]) async throws -> [Tip]
    /// Buys and finishes the transaction. `window` holds the system sheet.
    func buy(_ id: String, in window: NSWindow?) async throws -> TipOutcome
    /// Tips that went through outside `buy`, already finished.
    func updates() -> AsyncStream<String>
}

/// Runs the Support page. Tips unlock nothing, so no record of them is kept.
@MainActor @Observable
final class TipStore {
    enum Phase: Equatable { case idle, loading, ready, unavailable, buying(String), pending }

    /// Permanent once created in App Store Connect. Keep in step with Tips.storekit.
    static let ids = ["small", "medium", "large"].map { "com.chaninlaw.Hark.tip.\($0)" }

    private(set) var tips: [Tip] = []
    private(set) var phase = Phase.idle
    private(set) var showsThanks = false
    private(set) var didFail = false

    /// The popover's window, and a way to keep it open under the system sheet.
    @ObservationIgnored var window: () -> NSWindow? = { nil }
    @ObservationIgnored var keepOpen: (Bool) -> Void = { _ in }

    @ObservationIgnored private let backend: any TipBackend
    @ObservationIgnored private var listener: Task<Void, Never>?
    private let log = Logger(subsystem: "com.chaninlaw.Hark", category: "Tips")

    init(backend: any TipBackend) { self.backend = backend }

    var isBuying: Bool { if case .buying = phase { true } else { false } }

    /// Asks for prices when the page opens. A failed load is tried again next time.
    func load() async {
        guard phase == .idle || phase == .unavailable else { return }
        phase = .loading
        do {
            tips = try await backend.load(Self.ids).sorted { $0.price < $1.price }
        } catch {
            log.error("Tips did not load: \(error.localizedDescription, privacy: .public)")
        }
        phase = tips.isEmpty ? .unavailable : .ready
    }

    func buy(_ tip: Tip) async {
        guard phase == .ready || phase == .pending else { return }
        phase = .buying(tip.id)
        clearNotes()
        keepOpen(true)
        defer { keepOpen(false) }
        do {
            let outcome = try await backend.buy(tip.id, in: window())
            phase = outcome == .pending ? .pending : .ready
            if outcome == .success { showsThanks = true }
        } catch {
            log.error("Tip failed: \(error.localizedDescription, privacy: .public)")
            phase = .ready
            didFail = true
        }
    }

    /// Call once at launch, so approvals and unfinished tips are never missed.
    func listen() {
        guard listener == nil else { return }
        let updates = backend.updates()
        listener = Task { [weak self] in
            for await _ in updates {
                guard let self else { return }
                if phase == .pending { phase = .ready }
                showsThanks = true
            }
        }
    }

    func clearNotes() {
        showsThanks = false
        didFail = false
    }
}
