import AppKit
import StoreKit

/// Real tips. macOS talks to the App Store on Hark's behalf, so Hark still needs
/// no network entitlement.
@MainActor
final class StoreKitTips: TipBackend {
    enum Failure: Error { case unknownTip, noWindow, unverified }

    private var products: [String: Product] = [:]

    func load(_ ids: [String]) async throws -> [Tip] {
        let loaded = try await Product.products(for: ids)
        products = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        return loaded.map { Tip(id: $0.id, name: $0.displayName, displayPrice: $0.displayPrice, price: $0.price) }
    }

    func buy(_ id: String, in window: NSWindow?) async throws -> TipOutcome {
        guard let product = products[id] else { throw Failure.unknownTip }
        guard let window = window ?? NSApp.keyWindow else { throw Failure.noWindow }
        switch try await product.purchase(confirmIn: window) {
        case .success(.verified(let transaction)):
            await transaction.finish()
            return .success
        case .success(.unverified): throw Failure.unverified
        case .pending: return .pending
        case .userCancelled: return .cancelled
        @unknown default: return .cancelled
        }
    }

    func updates() -> AsyncStream<String> {
        AsyncStream { continuation in
            let task = Task {
                for await result in Transaction.updates {
                    guard case .verified(let transaction) = result else { continue }
                    await transaction.finish()
                    continuation.yield(transaction.productID)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
