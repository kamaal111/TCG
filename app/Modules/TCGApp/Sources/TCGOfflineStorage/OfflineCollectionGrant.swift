import Foundation
import LocalAuthentication
import Security

@MainActor
package protocol OfflineCollectionAccess {
    var isAvailable: Bool { get }

    func create(owner: String) throws

    func unlock(using context: LAContext, reason: String?) async throws -> String

    func remove() throws
}

package struct OfflineCollectionGrant: OfflineCollectionAccess {
    package enum Failure: Error {
        case keychain(OSStatus)
        case unavailable
    }

    package let namespace: String

    package init(namespace: String) { self.namespace = namespace }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "OfflineCollection.\(namespace)",
            kSecAttrAccount as String: "download",
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    package var isAvailable: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    package func create(owner: String) throws {
        guard isAvailable,
            let access = SecAccessControlCreateWithFlags(
                nil,
                kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                .userPresence,
                nil
            )
        else { throw Failure.unavailable }
        var item = query
        item[kSecAttrAccessControl as String] = access
        item[kSecValueData as String] = Data(owner.utf8)
        let result = SecItemAdd(item as CFDictionary, nil)
        guard result == errSecSuccess || result == errSecDuplicateItem else { throw Failure.keychain(result) }
    }

    package func unlock(using context: LAContext, reason: String?) async throws -> String {
        if let reason, try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) == false {
            throw Failure.unavailable
        }
        var request = query
        request[kSecUseAuthenticationContext as String] = context
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        guard let data = result as? Data, let owner = String(data: data, encoding: .utf8) else {
            throw Failure.unavailable
        }
        return owner
    }

    package func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
    }
}
