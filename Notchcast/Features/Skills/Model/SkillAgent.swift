import Foundation

/// An AI agent the Skills CLI installs global skills for, with where it reads them.
struct SkillAgent: Equatable, Hashable, Sendable, Identifiable {
    /// The CLI's `--agent` value.
    let id: String
    let displayName: String
    let globalSkillsDirectory: String
    /// Agents that read `~/.agents/skills` directly, so a canonical install is already theirs.
    let readsCanonicalSkills: Bool
    /// Any of these existing means the agent is installed on this Mac.
    let detectionPaths: [String]
}

/// The agents the Skills CLI knows, in its own order, with paths resolved against a home folder.
enum SkillAgentCatalog {
    /// Where the CLI keeps every global install before linking it into each agent.
    static func canonicalDirectory(home: String) -> String {
        (home as NSString).appendingPathComponent(".agents/skills")
    }

    private struct Bases {
        let home: String
        let config: String
        let environment: [String: String]
        /// OpenClaw keeps whichever of its homes exists, under its older names too.
        let openClaw: String

        func home(_ path: String) -> String { (home as NSString).appendingPathComponent(path) }
        func config(_ path: String) -> String { (config as NSString).appendingPathComponent(path) }

        /// An agent home its own variable can move, as `CODEX_HOME` moves Codex's.
        func variable(_ name: String, default fallback: String) -> String {
            let value = environment[name]?.trimmingCharacters(in: .whitespaces) ?? ""
            return value.isEmpty ? home(fallback) : value
        }
    }

    private struct Definition {
        let id: String
        let name: String
        let skills: (Bases) -> String
        let detect: (Bases) -> [String]
        var universal = false
        var readsCanonical = true
    }

    // swiftlint:disable:next function_body_length
    private static let openClawFolders = [".openclaw", ".clawdbot", ".moltbot"]

    private static func definitions() -> [Definition] {
        func simple(_ id: String, _ name: String, _ folder: String, universal: Bool = false) -> Definition {
            Definition(
                id: id, name: name, skills: { $0.home(folder + "/skills") }, detect: { [$0.home(folder)] },
                universal: universal)
        }
        return [
            simple("aider-desk", "AiderDesk", ".aider-desk"),
            Definition(
                id: "amp", name: "Amp", skills: { $0.config("agents/skills") },
                detect: { [$0.config("amp")] }, universal: true),
            Definition(
                id: "antigravity", name: "Antigravity", skills: { $0.home(".gemini/config/skills") },
                detect: { [$0.home(".gemini/antigravity")] }, universal: true, readsCanonical: false),
            Definition(
                id: "antigravity-cli", name: "Antigravity CLI",
                skills: { $0.home(".gemini/config/skills") },
                detect: { [$0.home(".gemini/antigravity-cli")] }, universal: true, readsCanonical: false),
            Definition(
                id: "astrbot", name: "AstrBot", skills: { $0.home(".astrbot/data/skills") },
                detect: { [$0.home(".astrbot")] }),
            Definition(
                id: "autohand-code", name: "Autohand Code CLI",
                skills: { ($0.variable("AUTOHAND_HOME", default: ".autohand") as NSString)
                    .appendingPathComponent("skills") },
                detect: { [$0.variable("AUTOHAND_HOME", default: ".autohand")] }),
            simple("augment", "Augment", ".augment"),
            simple("bob", "IBM Bob", ".bob"),
            Definition(
                id: "claude-code", name: "Claude Code",
                skills: { ($0.variable("CLAUDE_CONFIG_DIR", default: ".claude") as NSString)
                    .appendingPathComponent("skills") },
                detect: { [$0.variable("CLAUDE_CONFIG_DIR", default: ".claude")] }),
            Definition(
                id: "openclaw", name: "OpenClaw", skills: { $0.home($0.openClaw + "/skills") },
                detect: { b in openClawFolders.map { b.home($0) } }),
            Definition(
                id: "cline", name: "Cline", skills: { $0.home(".agents/skills") },
                detect: { [$0.home(".cline")] }, universal: true),
            simple("codearts-agent", "CodeArts Agent", ".codeartsdoer"),
            simple("codebuddy", "CodeBuddy", ".codebuddy"),
            simple("codemaker", "Codemaker", ".codemaker"),
            simple("codestudio", "Code Studio", ".codestudio"),
            Definition(
                id: "codex", name: "Codex", skills: { $0.home(".agents/skills") },
                detect: { [$0.variable("CODEX_HOME", default: ".codex"), "/etc/codex"] }, universal: true),
            simple("command-code", "Command Code", ".commandcode"),
            simple("continue", "Continue", ".continue"),
            Definition(
                id: "cortex", name: "Cortex Code", skills: { $0.home(".snowflake/cortex/skills") },
                detect: { [$0.home(".snowflake/cortex")] }),
            Definition(
                id: "crush", name: "Crush", skills: { $0.home(".config/crush/skills") },
                detect: { [$0.home(".config/crush")] }),
            Definition(
                id: "cursor", name: "Cursor", skills: { $0.home(".cursor/skills") },
                detect: { [$0.home(".cursor")] }, universal: true),
            Definition(
                id: "deepagents", name: "Deep Agents", skills: { $0.home(".deepagents/agent/skills") },
                detect: { [$0.home(".deepagents")] }, universal: true),
            Definition(
                id: "devin", name: "Devin for Terminal", skills: { $0.config("devin/skills") },
                detect: { [$0.config("devin")] }),
            Definition(
                id: "dexto", name: "Dexto", skills: { $0.home(".agents/skills") },
                detect: { [$0.home(".dexto")] }, universal: true),
            Definition(
                id: "droid", name: "Droid", skills: { $0.home(".factory/skills") },
                detect: { [$0.home(".factory")] }, universal: true),
            Definition(
                id: "firebender", name: "Firebender", skills: { $0.home(".firebender/skills") },
                detect: { [$0.home(".firebender")] }, universal: true),
            Definition(
                id: "forgecode", name: "ForgeCode", skills: { $0.home(".forge/skills") },
                detect: { [$0.home(".forge")] }),
            Definition(
                id: "fx", name: "fx", skills: { $0.home(".agents/skills") }, detect: { [$0.home(".fx")] },
                universal: true),
            Definition(
                id: "gemini-cli", name: "Gemini CLI", skills: { $0.home(".gemini/skills") },
                detect: { [$0.home(".gemini")] }, universal: true),
            Definition(
                id: "github-copilot", name: "GitHub Copilot", skills: { $0.home(".copilot/skills") },
                detect: { [$0.home(".copilot")] }, universal: true),
            Definition(
                id: "goose", name: "Goose", skills: { $0.config("goose/skills") },
                detect: { [$0.config("goose")] }),
            Definition(
                id: "grok", name: "Grok Build",
                skills: { ($0.variable("GROK_HOME", default: ".grok") as NSString)
                    .appendingPathComponent("skills") },
                detect: { [$0.variable("GROK_HOME", default: ".grok")] }),
            Definition(
                id: "hermes-agent", name: "Hermes Agent",
                skills: { ($0.variable("HERMES_HOME", default: ".hermes") as NSString)
                    .appendingPathComponent("skills") },
                detect: { [$0.variable("HERMES_HOME", default: ".hermes")] }),
            simple("inference-sh", "inference.sh", ".inferencesh"),
            simple("jazz", "Jazz", ".jazz"),
            simple("junie", "Junie", ".junie"),
            simple("iflow-cli", "iFlow CLI", ".iflow"),
            Definition(
                id: "kilo", name: "Kilo Code", skills: { $0.home(".kilo/skills") },
                detect: { [$0.home(".kilo"), $0.home(".kilocode")] }, universal: true),
            Definition(
                id: "kimchi", name: "Kimchi", skills: { $0.home(".config/kimchi/harness/skills") },
                detect: { [$0.home(".config/kimchi")] }),
            Definition(
                id: "kimi-code-cli", name: "Kimi Code CLI", skills: { $0.home(".agents/skills") },
                detect: { [$0.home(".kimi-code"), $0.home(".kimi")] }, universal: true),
            simple("kiro-cli", "Kiro CLI", ".kiro"),
            simple("kode", "Kode", ".kode"),
            simple("lingma", "Lingma", ".lingma"),
            Definition(
                id: "loaf", name: "Loaf", skills: { $0.home(".agents/skills") },
                detect: { [$0.home(".loaf")] }, universal: true),
            simple("mcpjam", "MCPJam", ".mcpjam"),
            Definition(
                id: "minimax-code", name: "MiniMax Code", skills: { $0.home(".minimax/skills") },
                detect: { [$0.home(".minimax"), "/Applications/MiniMax Code.app"] }),
            Definition(
                id: "mistral-vibe", name: "Mistral Vibe",
                skills: { ($0.variable("VIBE_HOME", default: ".vibe") as NSString)
                    .appendingPathComponent("skills") },
                detect: { [$0.variable("VIBE_HOME", default: ".vibe")] }),
            simple("moxby", "Moxby", ".moxby"),
            simple("mux", "Mux", ".mux"),
            Definition(
                id: "opencode", name: "OpenCode", skills: { $0.config("opencode/skills") },
                detect: { [$0.config("opencode")] }, universal: true),
            simple("openhands", "OpenHands", ".openhands"),
            simple("ona", "Ona", ".ona"),
            Definition(
                id: "pi", name: "Pi", skills: { $0.home(".agents/skills") },
                detect: { [$0.home(".pi/agent")] }, universal: true),
            Definition(
                id: "posit-assistant", name: "Posit Assistant",
                skills: { $0.home(".posit/assistant/skills") },
                detect: { [$0.home(".posit/assistant"), $0.home(".positai")] }),
            simple("qoder", "Qoder", ".qoder"),
            simple("qoder-cn", "Qoder CN", ".qoder-cn"),
            simple("qwen-code", "Qwen Code", ".qwen"),
            Definition(
                id: "replit", name: "Replit", skills: { $0.config("agents/skills") }, detect: { _ in [] },
                universal: true),
            Definition(
                id: "reasonix", name: "Reasonix",
                skills: { ($0.variable("REASONIX_HOME", default: ".reasonix") as NSString)
                    .appendingPathComponent("skills") },
                detect: { [$0.variable("REASONIX_HOME", default: ".reasonix")] }),
            simple("rovodev", "Rovo Dev", ".rovodev"),
            simple("roo", "Roo Code", ".roo"),
            Definition(
                id: "sarvam-code", name: "Sarvam Code", skills: { $0.home(".agents/skills") },
                detect: { [$0.variable("SARVAM_HOME", default: ".sarvam")] }, universal: true),
            Definition(
                id: "tabnine-cli", name: "Tabnine CLI", skills: { $0.home(".tabnine/agent/skills") },
                detect: { [$0.home(".tabnine")] }),
            simple("terramind", "Terramind", ".terramind"),
            simple("tinycloud", "Tinycloud", ".tinycloud"),
            simple("trae", "Trae", ".trae"),
            simple("trae-cn", "Trae CN", ".trae-cn"),
            Definition(
                id: "warp", name: "Warp", skills: { $0.home(".agents/skills") },
                detect: { [$0.home(".warp")] }, universal: true),
            Definition(
                id: "windsurf", name: "Windsurf", skills: { $0.home(".codeium/windsurf/skills") },
                detect: { [$0.home(".codeium/windsurf")] }),
            Definition(
                id: "zed", name: "Zed", skills: { $0.home(".agents/skills") },
                detect: { [$0.config("zed")] }, universal: true),
            Definition(
                id: "zcode", name: "ZCode", skills: { $0.home(".zcode/skills") },
                detect: { [$0.home(".zcode"), "/Applications/ZCode.app"] }),
            simple("zencoder", "Zencoder", ".zencoder"),
            Definition(
                id: "zenflow", name: "Zenflow", skills: { $0.home(".zencoder/skills") },
                detect: { [$0.home(".zencoder")] }),
            simple("neovate", "Neovate", ".neovate"),
            simple("pochi", "Pochi", ".pochi"),
            simple("adal", "AdaL", ".adal"),
            Definition(
                id: "universal", name: "Universal", skills: { $0.config("agents/skills") },
                detect: { _ in [] }, universal: true)
        ]
    }

    /// `exists` only settles OpenClaw's folder, which follows whichever of its homes is present.
    static func agents(
        home: String, environment: [String: String], exists: (String) -> Bool
    ) -> [SkillAgent] {
        let configValue = environment["XDG_CONFIG_HOME"]?.trimmingCharacters(in: .whitespaces) ?? ""
        let openClaw =
            openClawFolders.first { exists((home as NSString).appendingPathComponent($0)) } ?? ".openclaw"
        let bases = Bases(
            home: home,
            config: configValue.isEmpty ? (home as NSString).appendingPathComponent(".config") : configValue,
            environment: environment, openClaw: openClaw)
        return definitions().map { definition in
            SkillAgent(
                id: definition.id, displayName: definition.name,
                globalSkillsDirectory: definition.skills(bases),
                readsCanonicalSkills: definition.universal && definition.readsCanonical,
                detectionPaths: definition.detect(bases))
        }
    }

    /// Names the CLI might report that the table above lacks still get its default spelling.
    static func cliID(for displayName: String, in agents: [SkillAgent]) -> String {
        if let agent = agents.first(where: { $0.displayName == displayName }) { return agent.id }
        return displayName.lowercased().replacingOccurrences(
            of: "\\s+", with: "-", options: .regularExpression)
    }
}
