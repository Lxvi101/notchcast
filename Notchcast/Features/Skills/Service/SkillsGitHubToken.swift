import Foundation

/// The optional GitHub token that lifts the API's rate limit. Keychain only: never in defaults,
/// `settings.json` or a backup.
enum SkillsGitHubToken {
    /// One fixed account, since there is only ever one token.
    private static let account = UUID(uuidString: "5D1A3E6B-2C4F-4B8E-9A71-0C6E2F9B7D10")!

    static func read() -> String? {
        guard let token = try? KeychainSecretStore.skillsGitHubToken.secret(for: account), !token.isEmpty else {
            return nil
        }
        return token
    }

    static func isStored() -> Bool {
        (try? KeychainSecretStore.skillsGitHubToken.hasSecret(for: account)) ?? false
    }

    static func store(_ token: String) throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try KeychainSecretStore.skillsGitHubToken.removeSecret(for: account)
        } else {
            try KeychainSecretStore.skillsGitHubToken.setSecret(trimmed, for: account)
        }
    }
}
