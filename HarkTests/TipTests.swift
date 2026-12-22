import AppKit
import StoreKit
import StoreKitTest
import Testing
@testable import Hark

@MainActor
final class FakeTips: TipBackend {
    struct Failure: Error {}
    var tips = [("large", 349), ("small", 35), ("medium", 99)].map { name, price in
        Tip(id: "com.chaninlaw.Hark.tip.\(name)", name: "\(name.capitalized) tip", displayPrice: "฿\(price)", price: Decimal(price))
    }
    var outcome: Result<TipOutcome, any Error> = .success(.success)
    private(set) var bought: [String] = []
    private let stream = AsyncStream<String>.makeStream()

    func load(_ ids: [String]) async throws -> [Tip] { tips }
    func buy(_ id: String, in window: NSWindow?) async throws -> TipOutcome {
        bought.append(id)
        return try outcome.get()
    }
    func updates() -> AsyncStream<String> { stream.stream }
    func approve(_ id: String) { stream.continuation.yield(id) }
}

@MainActor @Suite struct TipStoreTests {
    private func loaded() async -> (TipStore, FakeTips) {
        let backend = FakeTips()
        let store = TipStore(backend: backend)
        await store.load()
        return (store, backend)
    }

    @Test func cheapestFirst() async {
        let (store, _) = await loaded()
        #expect(store.tips.map(\.id) == TipStore.ids)
    }

    @Test func anEmptyLoadIsTriedAgain() async {
        let backend = FakeTips()
        let tips = backend.tips
        backend.tips = []
        let store = TipStore(backend: backend)
        await store.load()
        #expect(store.phase == .unavailable)
        backend.tips = tips
        await store.load()
        #expect(store.phase == .ready)
    }

    @Test func thanksOnlyAfterATip() async {
        let (store, backend) = await loaded()
        var open: [Bool] = []
        store.keepOpen = { open.append($0) }
        backend.outcome = .success(.cancelled)
        await store.buy(store.tips[0])
        #expect(!store.showsThanks && !store.didFail && store.phase == .ready)
        backend.outcome = .failure(FakeTips.Failure())
        await store.buy(store.tips[0])
        #expect(store.didFail && store.phase == .ready)
        backend.outcome = .success(.success)
        await store.buy(store.tips[0])
        #expect(store.showsThanks && !store.didFail)
        #expect(open == [true, false, true, false, true, false])
        #expect(backend.bought.count == 3)
    }

    @Test func approvalArrivesLater() async throws {
        let (store, backend) = await loaded()
        store.listen()
        backend.outcome = .success(.pending)
        await store.buy(store.tips[1])
        #expect(store.phase == .pending && !store.showsThanks)
        backend.approve(store.tips[1].id)
        for _ in 0..<100 where !store.showsThanks { try await Task.sleep(for: .milliseconds(10)) }
        #expect(store.phase == .ready && store.showsThanks)
    }
}

/// Buys through the real StoreKit code against Tips.storekit, with no App Store.
@MainActor @Suite(.serialized) struct StoreKitTipsTests {
    @Test func buysATip() async throws {
        let session = try SKTestSession(configurationFileNamed: "Tips")
        session.disableDialogs = true
        session.clearTransactions()
        defer {
            // The system keeps these for the next run from Xcode.
            session.clearTransactions()
            session.disableDialogs = false
        }
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 200, height: 200), styleMask: .titled,
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let backend = StoreKitTips()
        let tips = try await backend.load(TipStore.ids)
        #expect(Set(tips.map(\.id)) == Set(TipStore.ids))
        #expect(try await backend.buy(TipStore.ids[0], in: window) == .success)
        #expect(session.allTransactions().contains { $0.productIdentifier == TipStore.ids[0] })
    }
}
