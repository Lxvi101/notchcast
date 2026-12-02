import Foundation

enum SkillAuditStatus: String, Sendable {
    case pass, warn, fail, unknown

    var title: String {
        switch self {
        case .pass: String(localized: "Pass")
        case .warn: String(localized: "Warn")
        case .fail: String(localized: "Fail")
        case .unknown: String(localized: "Unknown")
        }
    }
}

struct SkillAudit: Equatable, Sendable, Identifiable {
    let provider: String
    let providerLabel: String?
    let status: SkillAuditStatus
    let url: URL?

    var id: String { provider }

    private static let knownLabels = [
        "agent-trust-hub": "Gen Agent Trust Hub", "socket": "Socket", "snyk": "Snyk"
    ]

    var displayName: String {
        if let providerLabel { return providerLabel }
        if let known = Self.knownLabels[provider] { return known }
        return provider.split(whereSeparator: { $0 == "-" || $0 == "_" })
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }
}

/// What the audit API answered for one skill; an empty list is "pending", not "safe".
struct SkillAuditReport: Equatable, Sendable {
    enum Availability: Equatable, Sendable {
        case available
        case notAvailable
        case fetchFailed(String)
        case unreadable(String)
    }

    let audits: [SkillAudit]
    let availability: Availability

    static func fetchFailed(_ reason: String) -> Self {
        SkillAuditReport(audits: [], availability: .fetchFailed(reason))
    }

    var couldNotVerify: Bool {
        switch availability {
        case .fetchFailed, .unreadable: true
        case .available, .notAvailable: false
        }
    }
}

enum SkillAuditParser {
    static func apiURL(for skill: RegistrySkill) -> URL? {
        let path = skill.source.split(separator: "/").map { encode(String($0)) }.joined(separator: "/")
        return URL(string: "https://skills.sh/api/v1/skills/audit/\(path)/\(encode(skill.skillId))")
    }

    private static func encode(_ part: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return part.addingPercentEncoding(withAllowedCharacters: allowed) ?? part
    }

    /// A later entry for the same provider replaces the earlier one, as the site shows it.
    static func parse(_ data: Data, skill: RegistrySkill) -> SkillAuditReport {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return SkillAuditReport(
                audits: [], availability: .unreadable(String(localized: "The response was not JSON.")))
        }
        guard let entries = object["audits"] as? [Any] else {
            return SkillAuditReport(
                audits: [],
                availability: .unreadable(String(localized: "The response held no audit list.")))
        }
        var audits: [SkillAudit] = []
        for case let entry as [String: Any] in entries {
            guard let audit = audit(from: entry, skill: skill) else { continue }
            if let existing = audits.firstIndex(where: { $0.provider == audit.provider }) {
                audits[existing] = audit
            } else {
                audits.append(audit)
            }
        }
        return SkillAuditReport(audits: audits, availability: audits.isEmpty ? .notAvailable : .available)
    }

    private static func audit(from entry: [String: Any], skill: RegistrySkill) -> SkillAudit? {
        let label = (entry["provider"] as? String)?.trimmingCharacters(in: .whitespaces)
        let slug = (entry["slug"] as? String)?.trimmingCharacters(in: .whitespaces).lowercased()
        let provider = (slug?.isEmpty == false ? slug : nil) ?? label.map(slugify)
        guard let provider, !provider.isEmpty else { return nil }
        let status = SkillAuditStatus(rawValue: ((entry["status"] as? String) ?? "").lowercased())
        let url = ["url", "href", "auditUrl"].lazy.compactMap { normalizedURL(entry[$0]) }.first
        return SkillAudit(
            provider: provider, providerLabel: label?.isEmpty == false ? label : nil,
            status: status ?? .unknown,
            url: url ?? skill.pageURL.appendingPathComponent("security").appendingPathComponent(provider))
    }

    private static func normalizedURL(_ value: Any?) -> URL? {
        guard let text = value as? String else { return nil }
        if text.hasPrefix("https://") || text.hasPrefix("http://") { return URL(string: text) }
        if text.hasPrefix("/") { return URL(string: "https://skills.sh" + text) }
        return nil
    }

    private static func slugify(_ label: String) -> String {
        label.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
}

/// How much an install should warn, read from the audits; failing beats unverified beats pending.
enum SkillInstallRisk: Equatable, Sendable {
    case failed(providers: [String])
    case unverified
    case pending
    case none

    init(_ report: SkillAuditReport) {
        let failed = report.audits.filter { $0.status == .fail }.map(\.displayName)
        if !failed.isEmpty {
            self = .failed(providers: failed)
        } else if report.couldNotVerify {
            self = .unverified
        } else if report.audits.isEmpty {
            self = .pending
        } else {
            self = .none
        }
    }

    var isRisky: Bool { self != .none }

    func title(skillName name: String, replacing: Bool) -> String {
        switch (self, replacing) {
        case (.failed, false): String(localized: "Install “\(name)” despite failed security audits?")
        case (.failed, true): String(localized: "Replace “\(name)” despite failed security audits?")
        case (.unverified, false):
            String(localized: "Install “\(name)” without verified security audits?")
        case (.unverified, true):
            String(localized: "Replace “\(name)” without verified security audits?")
        case (.pending, false): String(localized: "Install “\(name)” despite pending security audits?")
        case (.pending, true): String(localized: "Replace “\(name)” despite pending security audits?")
        case (.none, false): String(localized: "Install “\(name)”?")
        case (.none, true): String(localized: "Replace “\(name)”?")
        }
    }

    /// The audit warning when there is one, otherwise who the skill lands for.
    func message(agents: [String], replacingAgents: [String], source: String) -> String {
        let reason: String
        switch self {
        case .failed(let providers):
            let names = providers.formatted(.list(type: .and))
            reason = String(
                localized: "Security audits by \(names) failed for this skill. Review its details first.")
        case .unverified:
            reason = String(
                localized: "Security audit data could not be verified for this skill. Review its details first.")
        case .pending:
            reason = String(
                localized: """
                    Security audits are pending for this skill, so its safety cannot be verified. \
                    Review its details first.
                    """)
        case .none:
            reason = Self.audienceMessage(agents: agents, replacingAgents: replacingAgents)
        }
        return reason + "\n\n" + String(localized: "Source: \(source)")
    }

    private static func audienceMessage(agents: [String], replacingAgents: [String]) -> String {
        let summary = { (names: [String]) -> String in
            names.count <= 3 ? names.formatted(.list(type: .and)) : String(localized: "\(names.count) agents")
        }
        guard !replacingAgents.isEmpty else {
            return String(localized: "This installs the skill for \(summary(agents)).")
        }
        let added = agents.filter { !replacingAgents.contains($0) }
        let replaced = String(localized: "This replaces the installed skill for \(summary(replacingAgents)).")
        guard !added.isEmpty else { return replaced }
        return replaced + " " + String(localized: "It also installs it for \(summary(added)).")
    }
}
