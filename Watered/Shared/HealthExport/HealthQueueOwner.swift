import Foundation
import Security

/// Local evidence only. Never copy this identity into drink history or Health metadata.
nonisolated enum HealthQueueOwner: Equatable, Sendable {
    case unavailable
    case isolated
    case installation(UUID)

    var id: UUID? {
        if case .installation(let id) = self { return id }
        return nil
    }

    func owns(_ stored: UUID?) -> Bool {
        self != .unavailable && stored == id
    }

    /// The sandbox marker separates reinstalls. The device-only Keychain value separates
    /// devices even if an entire application directory is copied. Never adopt a queue's ID.
    @concurrent static func load() async throws -> Self {
        var folder = URL.applicationSupportDirectory.appending(path: "HealthInstallation", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let marker = folder.appending(path: "installation")
        let account: String
        do {
            account = try String(contentsOf: marker, encoding: .utf8)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            account = UUID().uuidString
            try Data(account.utf8).write(to: marker, options: .withoutOverwriting)
        }
        guard UUID(uuidString: account) != nil else { throw Failure.unavailable }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Watered.HealthInstallation",
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false
        ]
        var read = query
        read[kSecReturnData as String] = true
        var item: CFTypeRef?
        let result = SecItemCopyMatching(read as CFDictionary, &item)
        if result == errSecItemNotFound {
            let id = UUID()
            var add = query
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            add[kSecValueData as String] = Data(id.uuidString.utf8)
            guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { throw Failure.unavailable }
            return .installation(id)
        }
        guard result == errSecSuccess, let data = item as? Data,
              let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else { throw Failure.unavailable }
        return .installation(id)
    }

    enum Failure: Error { case unavailable }
}
