import Foundation
import Observation
import Security

enum AccessCodeStore {
    private static let service = "com.mumoyi.teleprompter.backend"
    private static let account = "access-code"
    static func read() -> String {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: account,
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func save(_ value: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: account]
        if value.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status) }
            return
        }
        let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let result = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
            guard result == errSecSuccess else { throw KeychainError(result) }
        } else if status != errSecSuccess { throw KeychainError(status) }
    }

    struct KeychainError: LocalizedError {
        let status: OSStatus
        init(_ status: OSStatus) { self.status = status }
        var errorDescription: String? { "无法安全保存访问码，请重试（\(status)）。" }
    }
}

struct ServiceConfiguration: Decodable {
    let baseURL: String
    let accessCode: String

    static func decode(_ data: Data) throws -> Self {
        let configuration = try JSONDecoder().decode(Self.self, from: data)
        _ = try BackendConnection(baseURL: configuration.baseURL, accessCode: configuration.accessCode).url(path: "api/v1/writing")
        guard configuration.accessCode.count >= 24,
              configuration.accessCode.trimmingCharacters(in: .whitespacesAndNewlines) == configuration.accessCode else {
            throw APIError.configuration
        }
        return configuration
    }

    static func bundled() -> Self? {
        guard let url = Bundle.main.url(forResource: "ServiceConfiguration.private", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? decode(data)
    }
}

@MainActor @Observable
final class AppSettings {
    let connection: BackendConnection
    var quality: CaptureQuality { didSet { defaults.set(quality.rawValue, forKey: "quality") } }
    var fontSize: Double { didSet { defaults.set(fontSize, forKey: "fontSize") } }
    var speed: Double { didSet { defaults.set(speed, forKey: "speed") } }
    var panelHeight: Double { didSet { defaults.set(panelHeight, forKey: "panelHeight") } }
    var panelOpacity: Double { didSet { defaults.set(panelOpacity, forKey: "panelOpacity") } }
    @ObservationIgnored private let defaults: UserDefaults

    init(testing: Bool = false) {
        defaults = testing ? UserDefaults(suiteName: "Teleprompter.UITests")! : .standard
        let service = testing ? nil : ServiceConfiguration.bundled()
        let savedCode = testing ? "" : AccessCodeStore.read()
        let code = service?.accessCode ?? savedCode
        connection = BackendConnection(baseURL: service?.baseURL ?? "https://weeksir.xin/teleprompter", accessCode: code)
        if !testing, !code.isEmpty, code != savedCode { try? AccessCodeStore.save(code) }
        quality = CaptureQuality(rawValue: defaults.string(forKey: "quality") ?? "") ?? .ultra
        fontSize = defaults.object(forKey: "fontSize") as? Double ?? 32
        speed = defaults.object(forKey: "speed") as? Double ?? 35
        panelHeight = defaults.object(forKey: "panelHeight") as? Double ?? 0.35
        panelOpacity = defaults.object(forKey: "panelOpacity") as? Double ?? 0.65
    }
}
