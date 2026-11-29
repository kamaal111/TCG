import Foundation

public enum CacheFreshness {
    public static func isFresh(_ writtenAt: Date?, at now: Date, lifetime: TimeInterval) -> Bool {
        guard let writtenAt else { return false }
        let age = now.timeIntervalSince(writtenAt)
        return age >= 0 && age < lifetime
    }

    public static func isUnexpired(_ expiration: Date, at now: Date) -> Bool { now < expiration }
}
