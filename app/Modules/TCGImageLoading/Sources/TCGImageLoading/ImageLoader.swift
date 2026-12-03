import CoreGraphics
import CryptoKit
import Foundation
import KamaalLogger
import TCGCache
import TCGUtils

/// Controls how an image request competes for download capacity.
public enum ImageRequestPriority: Equatable, Sendable {
    /// Ordinary artwork that continues loading when its caller leaves.
    case standard
    /// The first image shown for a visible search result.
    case searchLead
    /// Additional artwork for a result that has already requested its lead image.
    case searchSupplemental
}

/// Loads remote images from memory, persistent storage, or the network.
public final class ImageLoader: Sendable {
    public static let shared = ImageLoader()
    private static let defaultDecodedImageCapacity = 128

    // Keep the existing source label for App Logs filters.
    static let logger = TCGLogging.logger(label: "URLSessionCardImageLoader")

    private let memory: BoundedMemoryCache<String, LoadedImage>
    private let storage: ImageRequestCoordinator
    private let retryDelay: @Sendable (Int, HTTPURLResponse?) async -> Void
    let transport: Transport
    private let now: @Sendable () -> Date

    #if os(iOS)
        let backgroundCompletion = BackgroundEventCompletion()
    #endif

    private convenience init() {
        let root = URL.applicationSupportDirectory.appending(path: "CardArtwork", directoryHint: .isDirectory)
        #if os(iOS)
            let configuration = BackgroundImageTransfer.configuration()
        #else
            let configuration = URLSessionConfiguration.default
        #endif
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        let transport: Transport
        #if os(iOS)
            let directory =
                root
                .deletingLastPathComponent()
                .appending(
                    path: "RemoteImageTransfers",
                    directoryHint: .isDirectory
                )
            transport = .background(BackgroundImageTransfer(directory: directory, configuration: configuration))
        #else
            transport = .foreground(URLSession(configuration: configuration))
        #endif
        self.init(
            transport: transport,
            root: root,
            maximumConcurrentLoads: 2,
            maximumDecodedImageCount: Self.defaultDecodedImageCapacity,
            now: Date.init,
            retryDelay: Self.waitBeforeRetry
        )
    }

    convenience init(
        session: URLSession,
        root: URL,
        maximumConcurrentLoads: Int,
        maximumDecodedImageCount: Int,
        now: @escaping @Sendable () -> Date,
        retryDelay: @escaping @Sendable (Int, HTTPURLResponse?) async -> Void
    ) {
        self.init(
            transport: .foreground(session),
            root: root,
            maximumConcurrentLoads: maximumConcurrentLoads,
            maximumDecodedImageCount: maximumDecodedImageCount,
            now: now,
            retryDelay: retryDelay
        )
    }

    #if os(iOS)
        convenience init(
            background: any BackgroundImageTransferring,
            root: URL,
            maximumConcurrentLoads: Int,
            now: @escaping @Sendable () -> Date,
            retryDelay: @escaping @Sendable (Int, HTTPURLResponse?) async -> Void
        ) {
            self.init(
                transport: .background(background),
                root: root,
                maximumConcurrentLoads: maximumConcurrentLoads,
                maximumDecodedImageCount: Self.defaultDecodedImageCapacity,
                now: now,
                retryDelay: retryDelay
            )
        }

        /// Reconnects the shared session when the application delegate receives background events.
        @MainActor
        public static func handleBackgroundEvents(identifier: String, completion: @escaping () -> Void) {
            guard identifier == BackgroundImageTransfer.identifier else {
                completion()
                return
            }
            let loader = shared
            loader.backgroundCompletion.register(completion)
            Task { await loader.prepareBackgroundTransfers() }
        }

        func prepareBackgroundTransfers() async {
            guard case .background(let background) = transport else { return }
            await storage.prepareBackground(background, loader: self)
        }
    #endif

    private init(
        transport: Transport,
        root: URL,
        maximumConcurrentLoads: Int,
        maximumDecodedImageCount: Int,
        now: @escaping @Sendable () -> Date,
        retryDelay: @escaping @Sendable (Int, HTTPURLResponse?) async -> Void
    ) {
        precondition(maximumConcurrentLoads > 0, "maximumConcurrentLoads must be positive")
        self.transport = transport
        self.now = now
        self.storage = ImageRequestCoordinator(
            root: root,
            now: now,
            maximumConcurrentLoads: maximumConcurrentLoads
        )
        memory = BoundedMemoryCache(capacity: maximumDecodedImageCount)
        self.retryDelay = retryDelay
    }

    func cachedImage(for url: URL) -> LoadedImage? {
        cachedImage(for: url, policy: .persistent)
    }

    public func cachedImage(for url: URL, policy: ImageCachePolicy) -> LoadedImage? {
        cachedImage(forKey: Self.key(for: url), policy: policy)
    }

    func image(for url: URL) async -> LoadedImage? {
        await image(for: url, policy: .persistent)
    }

    public func image(for url: URL, policy: ImageCachePolicy) async -> LoadedImage? {
        await image(for: url, policy: policy, priority: .standard)
    }

    public func image(for url: URL, policy: ImageCachePolicy, priority: ImageRequestPriority) async -> LoadedImage? {
        #if os(iOS)
            await prepareBackgroundTransfers()
        #endif
        return await storage.image(for: Self.key(for: url), loader: self, url: url, policy: policy, priority: priority)
    }

    /// Reads encoded artwork already on disk without scheduling a network request.
    public func cachedData(for url: URL) async -> Data? {
        await storage.cachedData(for: Self.key(for: url))
    }

    var waitingAttemptCount: Int {
        get async { await storage.waitingAttemptCount }
    }

    public func removeExpiredImages() async {
        #if os(iOS)
            await prepareBackgroundTransfers()
        #endif
        await storage.removeExpiredImages()
    }

    public func inventory() async throws -> [CachedImage] {
        try await storage.inventory()
    }

    public func changes() async -> AsyncStream<Void> {
        await storage.changes()
    }

    public func thumbnail(for artwork: CachedImage) async -> CGImage? {
        await storage.thumbnail(for: artwork)
    }

    public func delete(_ artwork: CachedImage?) async throws {
        #if os(iOS)
            await prepareBackgroundTransfers()
        #endif
        try await storage.delete(artwork, loader: self)
    }

    func cachedImage(forKey key: String, policy: ImageCachePolicy) -> LoadedImage? {
        guard let entry = memory.read(key, at: now()) else { return nil }
        return entry.expiresAt == nil || policy == .temporary ? entry.value : nil
    }

    func cache(_ image: LoadedImage, for key: String, expiresAt: Date?) {
        memory.write(image, for: key, expiresAt: expiresAt)
    }

    func invalidate(_ key: String?) {
        if let key {
            memory.remove(key)
        } else {
            memory.removeAll()
        }
    }

    enum Transport {
        case foreground(URLSession)
        #if os(iOS)
            case background(any BackgroundImageTransferring)
        #endif
    }

    func download(
        _ url: URL,
        attempt: Int,
        fetch: @Sendable (Int) async throws -> (Data, URLResponse?),
        prepareRetry: @Sendable () async -> Bool
    ) async -> DownloadedImage? {
        let diagnostics = DownloadDiagnostics(url: url)
        return await withTaskGroup(of: Void.self) { group in
            group.addTask {
                guard (try? await Task.sleep(for: DownloadDiagnostics.slowThreshold)) != nil,
                    !Task.isCancelled
                else { return }
                Self.logger.warning("artwork.download.waiting", fields: diagnostics.fields)
            }
            defer { group.cancelAll() }
            return await Self.loadImage(
                diagnostics: diagnostics,
                retryDelay: retryDelay,
                attempt: attempt,
                fetch: fetch,
                prepareRetry: prepareRetry
            )
        }
    }

    static func key(for url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private static func loadImage(
        diagnostics: DownloadDiagnostics,
        retryDelay: @Sendable (Int, HTTPURLResponse?) async -> Void,
        attempt: Int,
        fetch: @Sendable (Int) async throws -> (Data, URLResponse?),
        prepareRetry: @Sendable () async -> Bool
    ) async -> DownloadedImage? {
        guard !Task.isCancelled else { return nil }
        let maximumAttempts = 10
        let responseData: (Data, URLResponse?)
        do {
            responseData = try await fetch(attempt)
        } catch is CancellationError {
            return nil
        } catch let error as URLError where error.code == .cancelled {
            return nil
        } catch let error as URLError where error.code == .timedOut && attempt < maximumAttempts {
            guard await prepareRetry() else { return nil }
            diagnostics.retrying(attempt: attempt, reason: "timeout", status: nil)
            await retryDelay(attempt, nil)
            return await loadImage(
                diagnostics: diagnostics,
                retryDelay: retryDelay,
                attempt: attempt + 1,
                fetch: fetch,
                prepareRetry: prepareRetry
            )
        } catch {
            logger.error(
                "Card image load failed",
                fields: diagnostics.fields + [
                    .init("reason", (error as? URLError)?.code == .timedOut ? "timeout" : "network", privacy: .public),
                    .init("attempts", object: attempt, privacy: .public),
                    .init("description", error.localizedDescription),
                    .init("error", String(describing: error)),
                ]
            )
            return nil
        }

        let (data, response) = responseData
        guard let response = response as? HTTPURLResponse else {
            logger.warning(
                "Card image load failed",
                fields: diagnostics.fields + [
                    .init("reason", "invalid_response", privacy: .public),
                    .init("attempts", object: attempt, privacy: .public),
                ]
            )
            return nil
        }
        if (200..<300).contains(response.statusCode) {
            guard let image = LoadedImage.decode(data) else {
                logger.warning(
                    "Card image load failed",
                    fields: diagnostics.fields + [
                        .init("reason", "decode", privacy: .public),
                        .init("attempts", object: attempt, privacy: .public),
                    ]
                )
                return nil
            }
            if attempt > 1 || diagnostics.elapsed >= DownloadDiagnostics.slowThreshold {
                logger.info(
                    "artwork.download.completed",
                    fields: diagnostics.fields + [.init("attempts", object: attempt, privacy: .public)]
                )
            }
            return DownloadedImage(image: image, data: data)
        }
        let isRetryable = response.statusCode == 429 || response.statusCode == 503
        if isRetryable, attempt < maximumAttempts {
            guard await prepareRetry() else { return nil }
            diagnostics.retrying(attempt: attempt, reason: "http_status", status: response.statusCode)
            await retryDelay(attempt, response)
            return await loadImage(
                diagnostics: diagnostics,
                retryDelay: retryDelay,
                attempt: attempt + 1,
                fetch: fetch,
                prepareRetry: prepareRetry
            )
        }
        logger.warning(
            "Card image load failed",
            fields: diagnostics.fields + [
                .init("reason", "http_status", privacy: .public),
                .init("status", "\(response.statusCode)", privacy: .public),
                .init("attempts", object: attempt, privacy: .public),
            ]
        )
        return nil
    }

    private struct DownloadDiagnostics: Sendable {
        static let slowThreshold: Duration = .seconds(5)

        let url: URL
        private let id = UUID()
        private let started = ContinuousClock.now

        var elapsed: Duration { started.duration(to: .now) }

        var fields: [LogField] {
            let duration = elapsed.components
            return [
                .init("download_id", id.uuidString, privacy: .public),
                .init(
                    "duration_ms",
                    object: duration.seconds * 1_000 + duration.attoseconds / 1_000_000_000_000_000,
                    privacy: .public
                ),
                .init("url", url.absoluteString),
            ]
        }

        func retrying(attempt: Int, reason: String, status: Int?) {
            guard attempt == 1 else { return }
            let statusFields: [LogField] = status.map { [.init("status", object: $0, privacy: .public)] } ?? []
            ImageLoader.logger.warning(
                "artwork.download.retrying",
                fields: fields + [
                    .init("reason", reason, privacy: .public),
                    .init("attempts", object: attempt, privacy: .public),
                ] + statusFields
            )
        }
    }

    private static func waitBeforeRetry(attempt: Int, response: HTTPURLResponse?) async {
        let retryAfter = response?.value(forHTTPHeaderField: "Retry-After")
        try? await Task.sleep(for: retryDuration(attempt: attempt, retryAfter: retryAfter))
    }

    static func retryDuration(attempt: Int, retryAfter: String?) -> Duration {
        let delay =
            if let seconds = retryAfter.flatMap(Double.init), seconds.isFinite, seconds >= 0 {
                seconds
            } else {
                pow(2, Double(attempt) - 1)
            }
        return .milliseconds(Int64(min(delay, 5) * 1_000))
    }
}

struct DownloadedImage: Sendable {
    let image: LoadedImage
    let data: Data
}
