#if os(iOS)
    import UIKit
#endif

struct PriceRefreshBackgroundTime {
    typealias End = @MainActor () -> Void
    typealias Expiration = @MainActor @Sendable () -> Void

    let begin: @MainActor (@escaping Expiration) -> End?

    static var system: Self {
        Self { onExpiration in
            #if os(iOS)
                let application = UIApplication.shared
                let identifier = application.beginBackgroundTask(
                    withName: "Finish owned card price refresh",
                    expirationHandler: onExpiration
                )
                guard identifier != .invalid else { return nil }
                return { application.endBackgroundTask(identifier) }
            #else
                return nil
            #endif
        }
    }
}
