import Foundation
import KamaalLogger
import LocalAuthentication
import Observation
import TCGCards
import TCGClient
import TCGUtils

@MainActor
@Observable
final class StartupCollection {
    struct Preview {
        enum Source: String {
            case cache, download
        }

        let account: String
        let saved: SavedCollection
        let source: Source
        let isPartial: Bool

        var cards: [CardWithPrice] { saved.cards }
        var collections: [CardBinderCollection] { saved.layouts }

        init(account: String, cards: [CardWithPrice], collections: [CardBinderCollection], source: Source) {
            var saved = SavedCollection()
            saved.include(cards: cards, layouts: collections)
            self.init(account: account, saved: saved, source: source, isPartial: source == .cache)
        }

        init(account: String, saved: SavedCollection, source: Source, isPartial: Bool) {
            self.account = account
            self.saved = saved
            self.source = source
            self.isPartial = isPartial
        }
    }

    private let logger: KamaalLogger

    convenience init() {
        self.init(logger: TCGLogging.logger(from: StartupCollection.self))
    }

    init(logger: KamaalLogger) {
        self.logger = logger
    }

    private(set) var account: String?
    private(set) var preview: Preview?
    private(set) var needsUnlockHelp = false
    private(set) var didOffer = false
    var isCollectionsTabSelected = true
    private var context: LAContext?

    var isUnlocking: Bool { context != nil }

    func offer(for account: String) -> Bool {
        guard !didOffer else { return false }

        didOffer = true
        self.account = account
        return true
    }

    func prepareOffline(for account: String) {
        guard self.account != account else { return }
        dismiss()
        self.account = account
    }

    func show(_ preview: Preview) {
        guard account == preview.account else { return }
        cancelUnlock()
        self.preview = preview
    }

    func unlock(
        load: (LAContext, String) async throws -> Preview?,
        canReveal: (String) -> Bool
    ) async {
        guard let account, context == nil, preview == nil, canReveal(account) else { return }

        let attempt = LAContext()
        let fields: [LogField] = [.init("attempt_id", UUID().uuidString, privacy: .public)]
        logger.info("startup.unlock.started", fields: fields)
        context = attempt
        needsUnlockHelp = false
        defer { if context === attempt { context = nil } }

        do {
            let unlocked = try await load(attempt, account)
            guard context === attempt, !Task.isCancelled, canReveal(account) else {
                logger.info("startup.unlock.cancelled", fields: fields)
                return
            }

            preview = unlocked
            if let unlocked {
                logger.info(
                    "startup.unlock.completed",
                    fields: fields + [
                        .init("source", unlocked.source.rawValue, privacy: .public),
                        .init("result_count", object: unlocked.cards.count, privacy: .public),
                    ]
                )
            } else {
                self.account = nil
                logger.info("startup.unlock.unavailable", fields: fields)
            }
        } catch {
            guard context === attempt, !Task.isCancelled, canReveal(account) else {
                logger.info("startup.unlock.cancelled", fields: fields)
                return
            }

            let code = (error as? LAError)?.code
            needsUnlockHelp = code != .userCancel && code != .systemCancel && code != .appCancel
            if needsUnlockHelp {
                logger.warning("startup.unlock.failed", fields: fields)
            } else {
                logger.info("startup.unlock.cancelled", fields: fields)
            }
        }
    }

    func cancelUnlock() {
        context?.invalidate()
        context = nil
    }

    func dismiss() {
        cancelUnlock()
        account = nil
        preview = nil
        needsUnlockHelp = false
    }
}
