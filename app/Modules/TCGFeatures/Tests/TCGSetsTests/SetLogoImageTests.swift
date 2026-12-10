#if os(iOS)
    import SwiftUI
    import TCGClient
    import TCGDesignSystem
    import Testing
    import UIKit

    @testable import TCGSets

    @MainActor
    struct SetLogoImageTests {
        @Test(.timeLimit(.minutes(1)))
        func `The set row logo and checklist symbol use persistent storage`() async throws {
            let logo = try #require(URL(string: "https://images.example.com/set-logo.png"))
            let symbol = try #require(URL(string: "https://images.example.com/set-symbol.png"))
            let progress = CatalogSetProgress(collected: 0, total: 2)
            let (requests, received) = AsyncStream<SetImageLoader.Request>.makeStream()
            defer { received.finish() }
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
            let controller = UIHostingController(
                rootView: VStack {
                    CatalogSetRow(
                        summary: .init(
                            set: .init(id: "with-logo", name: "Set with logo"),
                            logo: logo,
                            symbol: symbol,
                            language: "en",
                            releaseDate: nil,
                            progress: progress
                        )
                    )
                    SetChecklistHeader(
                        summary: .init(
                            set: .init(id: "with-symbol", name: "Set with symbol"),
                            logo: nil,
                            symbol: symbol,
                            language: "en",
                            releaseDate: nil,
                            progress: progress
                        ),
                        game: .pokemon,
                        filter: .constant(.all),
                        order: .constant(.collectorNumberAscending),
                        availableRarities: [],
                        rarity: .constant(.init(labels: [])),
                        availableIllustrators: [],
                        illustrators: .constant([])
                    )
                }
                .cardArtworkCachePolicy(.search)
                .cardImageLoader(SetImageLoader(received: received))
            )
            window.rootViewController = controller
            window.isHidden = false
            controller.beginAppearanceTransition(true, animated: false)
            controller.endAppearanceTransition()
            window.layoutIfNeeded()
            defer { window.isHidden = true }

            var requested = requests.makeAsyncIterator()
            let first = try #require(await requested.next())
            let second = try #require(await requested.next())
            #expect(Set([first.url, second.url]) == Set([logo, symbol]))
            #expect(first.isPersistent)
            #expect(second.isPersistent)
        }
    }

    private struct SetImageLoader: CardImageLoader {
        struct Request {
            let url: URL
            let isPersistent: Bool
        }

        let received: AsyncStream<Request>.Continuation

        func cachedImage(for url: URL) -> Image? { nil }

        func image(for url: URL) async -> Image? {
            await image(for: url, policy: .search)
        }

        func image(for url: URL, policy: CardArtworkCachePolicy) async -> Image? {
            received.yield(.init(url: url, isPersistent: policy == .collection))
            return Image(systemName: "photo")
        }
    }
#endif
