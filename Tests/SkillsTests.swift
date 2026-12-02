import Foundation

@main
struct SkillsTests {
    nonisolated(unsafe) static var failures = 0
    nonisolated(unsafe) static var passes = 0

    static func expect<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
        if actual == expected {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)\n  got  \(actual)\n  want \(expected)")
        }
    }

    static func check(_ condition: Bool, _ message: String) {
        expect(condition, true, message)
    }

    static func main() {
        yaml()
        documents()
        registry()
        audits()
        agents()
        lock()
        treeHash()
        scanner()
        matching()
        updates()
        contentLocator()
        plugins()
        commandLine()
        packageInspector()
        print("SkillsTests: \(passes) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }

    // MARK: - Fixtures

    /// Every fixture lives under its own temporary folder, never under the real home.
    static func withTemporaryFolder(_ body: (String) throws -> Void) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SkillsTests-\(UUID().uuidString)").path
        try? FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: root) }
        do {
            try body(InstalledSkillScanner.realPath(root) ?? root)
        } catch {
            failures += 1
            print("FAIL: fixture threw \(error)")
        }
    }

    static func write(_ text: String, to path: String) throws {
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    static func mkdir(_ path: String) throws {
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }

    static func symlink(_ target: String, at path: String) throws {
        try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: target)
    }

    static func json(_ object: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return "" }
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    // MARK: - YAML

    static func parse(_ text: String) -> SkillYAMLValue? { try? SkillYAMLParser.parse(text) }

    static func yaml() {
        let folded = parse("description: >\n  First line\n  continues here.\n\n  New paragraph.\nname: demo\n")
        expect(folded?["description"]?.string, "First line continues here.\nNew paragraph.\n", "folded scalar")
        expect(folded?["name"]?.string, "demo", "key after a block scalar")
        let literal = parse("description: |-\n  one\n    two\n  three\n")
        expect(literal?["description"]?.string, "one\n  two\nthree", "literal scalar keeps lines, strips end")
        let keep = parse("text: |+\n  kept\n\n")
        expect(keep?["text"]?.string, "kept\n\n", "keep chomping keeps trailing blank lines")
        let plainMulti = parse("description: A long plain\n  value over lines\nlicense: MIT\n")
        expect(plainMulti?["description"]?.string, "A long plain value over lines", "multi-line plain scalar")
        let quoted = parse("a: \"tab\\there \\u00e9\"\nb: 'it''s'\nc: \"two\n  lines\"\n")
        expect(quoted?["a"]?.string, "tab\there é", "double-quoted escapes")
        expect(quoted?["b"]?.string, "it's", "single-quoted doubling")
        expect(quoted?["c"]?.string, "two lines", "quoted string folds a line break")
        let typed = parse("n: 2\nf: 1.5\nb: true\nz: ~\ns: '2'\nurl: https://example.com/a#b\n")
        expect(typed?["n"], .number("2"), "integers are numbers")
        expect(typed?["f"], .number("1.5"), "floats are numbers")
        expect(typed?["b"], .bool(true), "booleans")
        expect(typed?["z"], .null, "null")
        expect(typed?["s"], .string("2"), "a quoted number is a string")
        expect(typed?["url"]?.string, "https://example.com/a#b", "a hash without a space is no comment")
        let comment = parse("name: demo # trailing\n# full line\nother: x\n")
        expect(comment?["name"]?.string, "demo", "trailing comment dropped")
        let lists = parse("tools:\n  - Read\n  - Bash\nflow: [a, 'b c', 3]\nsame:\n- x\n- y\n")
        expect(lists?["tools"], .list([.string("Read"), .string("Bash")]), "block sequence")
        expect(lists?["flow"], .list([.string("a"), .string("b c"), .number("3")]), "flow sequence")
        expect(lists?["same"], .list([.string("x"), .string("y")]), "sequence at the key's indent")
        let nested = parse("metadata:\n  author: example\n  version: \"1.0\"\nitems:\n  - name: a\n    kind: b\n")
        expect(nested?["metadata"]?["author"]?.string, "example", "nested mapping")
        let item = SkillYAMLValue.map([.init(key: "name", value: .string("a")), .init(key: "kind", value: .string("b"))])
        expect(nested?["items"], .list([item]), "mapping inside a sequence")
        let flowMap = parse("m: {a: 1, b: two}\n")
        expect(flowMap?["m"]?["b"]?.string, "two", "flow mapping")
        for (bad, why) in [
            ("a: 1\na: 2\n", "duplicate key"), ("a:\n\t- x\n", "tab indentation"), ("a: \"open\n", "unterminated quote"),
            ("a: 1\n  b: 2\n", "unexpected indentation"), ("a: [1, 2\n", "unterminated flow")
        ] {
            check((try? SkillYAMLParser.parse(bad)) == nil, "rejects \(why)")
        }
    }

    // MARK: - Documents

    static func documents() {
        let bom = SkillDocument("\u{FEFF}---\nname: demo\ndescription: Demo\n---\n# Title\n")
        expect(bom.name, "demo", "frontmatter after a byte order mark")
        expect(bom.body, "# Title\n", "body after frontmatter")
        let bare = SkillDocument("---\nname: demo\ndescription: d\n---")
        expect(bare.name, "demo", "frontmatter with nothing after it")
        expect(bare.body, "", "empty body")
        let crlf = SkillDocument("---\r\nname: demo\r\ndescription: d\r\n---\r\nBody\r\n")
        expect(crlf.description, "d", "CRLF frontmatter")
        let none = SkillDocument("# Just Markdown\n")
        expect(none.frontmatterSource, nil, "no frontmatter")
        expect(none.body, "# Just Markdown\n", "whole file is the body")
        let invalid = SkillDocument("---\nname: [unclosed\n---\nStill readable\n")
        check(invalid.metadataError != nil, "invalid frontmatter reports an error")
        expect(invalid.body, "Still readable\n", "invalid frontmatter keeps the body")
        expect(SkillDocument("---\nallowed-tools: Bash\n---\n").allowedTools, ["Bash"], "single tool")
        expect(
            SkillDocument("---\nallowed-tools:\n  - Read\n  - Write\n---\n").allowedTools, ["Read", "Write"],
            "tool list")
        expect(SkillDocument("---\nallowed-tools: [1, Read]\n---\n").allowedTools, [], "mixed list ignored")
        let multiline = SkillDocument("---\nname: x\ndescription: >-\n  Spans\n  two lines\n---\n")
        expect(multiline.description, "Spans two lines", "multiline YAML description")
    }

    // MARK: - Registry

    static func registry() {
        let body = json([
            "query": "pdf", "count": 3,
            "skills": [
                ["id": "a/b/pdf", "skillId": "pdf", "name": "pdf", "installs": 1234, "source": "a/b"],
                ["id": "a/b/pdf", "skillId": "pdf", "name": "pdf", "installs": 1, "source": "a/b"],
                ["id": "broken"],
                ["id": "c/d/x", "skillId": "x", "name": "x", "installs": 5, "source": "c/d"]
            ]
        ])
        let skills = (try? SkillRegistry.decodeSearch(Data(body.utf8))) ?? []
        expect(skills.map(\.id), ["a/b/pdf", "c/d/x"], "decode drops repeats and malformed entries")
        expect(skills.first?.installs, 1234, "installs")
        check((try? SkillRegistry.decodeSearch(Data("[]".utf8))) == nil, "a non-object answer is an error")
        expect(skills.first?.owner, "a", "owner")
        expect(skills.first?.pageURL.absoluteString, "https://skills.sh/a/b/pdf", "skills.sh page")
        expect(skills.first?.installCommand, "npx skills add a/b@pdf", "install command")
        expect(
            SkillRegistry.searchURL(query: "a b&c")?.absoluteString, "https://skills.sh/api/search?q=a%20b%26c&limit=50",
            "search URL escapes the query")
        expect(SkillRegistry.formatCount(999), "999", "small counts")
        expect(SkillRegistry.formatCount(1_250), "1.2K", "thousands")
        expect(SkillRegistry.formatCount(3_400_000), "3.4M", "millions")
        expect(SkillRegistry.ownerCounts(skills).map(\.owner), ["a", "c"], "owner counts sorted")
    }

    // MARK: - Audits

    static func audits() {
        let skill = RegistrySkill(id: "o/r/s", skillId: "s", name: "s", installs: 0, source: "o/r")
        expect(
            SkillAuditParser.apiURL(for: skill)?.absoluteString, "https://skills.sh/api/v1/skills/audit/o/r/s",
            "audit API URL")
        let body = json([
            "audits": [
                ["provider": "Socket", "status": "PASS", "url": "/o/r/s/security/socket"],
                ["slug": "snyk", "status": "warn"],
                ["slug": "snyk", "status": "fail", "href": "https://example.com/snyk"],
                ["provider": "Gen Agent Trust Hub", "status": "odd"],
                ["status": "pass"]
            ]
        ])
        let report = SkillAuditParser.parse(Data(body.utf8), skill: skill)
        expect(report.audits.map(\.provider), ["socket", "snyk", "gen-agent-trust-hub"], "providers, later wins")
        expect(report.audits.map(\.status), [.pass, .fail, .unknown], "statuses")
        expect(report.audits[0].url?.absoluteString, "https://skills.sh/o/r/s/security/socket", "relative URL")
        expect(report.audits[1].url?.absoluteString, "https://example.com/snyk", "href URL")
        expect(
            report.audits[2].url?.absoluteString, "https://skills.sh/o/r/s/security/gen-agent-trust-hub",
            "fallback URL")
        expect(SkillAudit(provider: "agent-trust-hub", providerLabel: nil, status: .pass, url: nil).displayName,
               "Gen Agent Trust Hub", "known label")
        expect(SkillAudit(provider: "my_new-scan", providerLabel: nil, status: .pass, url: nil).displayName,
               "My New Scan", "slug label")
        expect(SkillInstallRisk(report), .failed(providers: ["Snyk"]), "a failed audit dominates")
        let missing = SkillAuditParser.parse(Data("{}".utf8), skill: skill)
        check(missing.couldNotVerify, "no audit list cannot be verified")
        expect(SkillInstallRisk(missing), .unverified, "unverifiable")
        let empty = SkillAuditParser.parse(Data(json(["audits": []]).utf8), skill: skill)
        expect(SkillInstallRisk(empty), .pending, "no audits yet is pending")
        let clean = SkillAuditReport(
            audits: [SkillAudit(provider: "socket", providerLabel: nil, status: .pass, url: nil)], availability: .available)
        expect(SkillInstallRisk(clean), .none, "passing audits")
        check(
            SkillInstallRisk.none.message(agents: ["Codex"], replacingAgents: [], source: "o/r").contains("Codex"),
            "message names the agent")
        check(
            SkillInstallRisk.failed(providers: ["Snyk"]).message(agents: [], replacingAgents: [], source: "o/r")
                .contains("Snyk"),
            "message names the failed provider")
    }

    // MARK: - Agents

    static func agents() {
        let home = "/Users/test"
        let agents = SkillAgentCatalog.agents(home: home, environment: [:], exists: { _ in false })
        let claude = agents.first { $0.id == "claude-code" }
        expect(claude?.globalSkillsDirectory, "/Users/test/.claude/skills", "Claude Code's folder")
        check(claude?.readsCanonicalSkills == false, "Claude Code keeps its own folder")
        let codex = agents.first { $0.id == "codex" }
        check(codex?.readsCanonicalSkills == true, "Codex reads ~/.agents/skills")
        check(agents.first { $0.id == "antigravity" }?.readsCanonicalSkills == false, "Antigravity does not")
        expect(agents.first { $0.id == "amp" }?.globalSkillsDirectory, "/Users/test/.config/agents/skills", "XDG config")
        let moved = SkillAgentCatalog.agents(
            home: home, environment: ["CLAUDE_CONFIG_DIR": "/tmp/claude", "CODEX_HOME": "/tmp/codex"],
            exists: { _ in false })
        expect(moved.first { $0.id == "claude-code" }?.globalSkillsDirectory, "/tmp/claude/skills", "CLAUDE_CONFIG_DIR")
        check(moved.first { $0.id == "codex" }?.detectionPaths.contains("/tmp/codex") == true, "CODEX_HOME")
        let openClaw = SkillAgentCatalog.agents(
            home: home, environment: [:], exists: { $0 == "/Users/test/.clawdbot" })
        expect(openClaw.first { $0.id == "openclaw" }?.globalSkillsDirectory, "/Users/test/.clawdbot/skills",
               "OpenClaw follows its legacy home")
        expect(SkillAgentCatalog.cliID(for: "Grok Build", in: agents), "grok", "display name to CLI id")
        expect(SkillAgentCatalog.cliID(for: "Some New Agent", in: agents), "some-new-agent", "default id spelling")
        expect(Set(agents.map(\.id)).count, agents.count, "ids are unique")
    }

    // MARK: - Lock

    static func lock() {
        let entries = SkillLock.parse(
            Data(
                json([
                    "skills": [
                        "valid": ["source": "team/skills", "sourceType": "github", "skillPath": "skills/valid/SKILL.md"],
                        "malformed": ["source": "team/skills"],
                        "local": ["source": "/Users/test/projects/my-skills", "sourceType": "local"],
                        "noPath": ["source": "team/skills", "sourceType": "github"]
                    ]
                ]).utf8))
        expect(Set(entries.keys), ["valid", "local"], "invalid entries cannot authorize changes")
        expect(SkillLock.parse(Data(json(["skills": []]).utf8)), [:], "a list instead of a map is empty")
        let local = entries["local"]!
        expect(SkillLock.displaySource(local, home: "/Users/test"), "~/projects/my-skills", "local source from ~")
        expect(SkillLock.repositoryURL(local), nil, "local sources are never links")
        let remote = SkillLockEntry(
            source: "o/r", sourceType: "github", sourceURL: "https://github.com/o/r.git", ref: nil,
            skillPath: "SKILL.md", skillFolderHash: nil, installedAt: nil, updatedAt: nil)
        expect(SkillLock.repositoryURL(remote)?.absoluteString, "https://github.com/o/r", "drops .git")
        expect(SkillLock.path(home: "/h", environment: [:]), "/h/.agents/.skill-lock.json", "default lock path")
        expect(
            SkillLock.path(home: "/h", environment: ["XDG_STATE_HOME": "/s"]), "/s/skills/.skill-lock.json",
            "XDG lock path")
    }

    // MARK: - Tree hash

    static let demoSkill = "---\nname: demo\ndescription: Demo skill\n---\n"
    static let demoHash = "5bbd7be94e167ee7173b6faca5250de9a36003a2"

    static func treeHash() {
        withTemporaryFolder { root in
            let folder = root + "/demo"
            try write(demoSkill, to: folder + "/SKILL.md")
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: folder + "/SKILL.md")
            let scanner = InstalledSkillScanner(home: root, environment: [:])
            expect(scanner.treeHash(folder), demoHash, "git tree hash of a skill folder")
            expect(GitTreeHash.hex(GitTreeHash.blobID(Data())), "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391", "empty blob")
        }
    }

    // MARK: - Scanner

    static func scanner() {
        withTemporaryFolder { home in
            try mkdir(home + "/.codex")
            try mkdir(home + "/.claude/skills")
            let canonical = home + "/.agents/skills/demo"
            try write(demoSkill, to: canonical + "/SKILL.md")
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: canonical + "/SKILL.md")
            try symlink(canonical, at: home + "/.claude/skills/demo")
            try write("---\nname: mine\ndescription: Hand made\n---\n", to: home + "/.claude/skills/mine/SKILL.md")
            try write("---\nname: nodesc\n---\n", to: home + "/.claude/skills/nodesc/SKILL.md")
            try write(
                json([
                    "skills": [
                        "demo": [
                            "source": "example/skills", "sourceType": "github", "skillPath": "skills/demo/SKILL.md",
                            "skillFolderHash": demoHash, "sourceUrl": "https://github.com/example/skills.git"
                        ]
                    ]
                ]), to: home + "/.agents/.skill-lock.json")
            let scanner = InstalledSkillScanner(home: home, environment: [:])
            var skills = scanner.scan()
            expect(skills.map(\.name), ["demo", "mine"], "skills need a name and a description")
            let demo = skills.first { $0.name == "demo" }
            expect(demo?.agents, ["Claude Code", "Codex"], "canonical skill attributed to both agents")
            expect(demo?.path, canonical, "canonical copy is the path")
            check(demo?.managedBySkillsCLI == true, "hash matches the lock")
            expect(demo?.removableAgents, ["Claude Code", "Codex"], "a linked Claude Code install is removable")
            expect(demo?.gitHubSource, "example/skills", "GitHub source")
            expect(demo?.locations.count, 2, "both the canonical folder and the link are locations")
            let mine = skills.first { $0.name == "mine" }
            expect(mine?.agents, ["Claude Code"], "a skill only in Claude Code's folder")
            check(mine?.managedBySkillsCLI == false, "untracked skills are not CLI managed")

            try FileManager.default.removeItem(atPath: home + "/.claude/skills/demo")
            try write(demoSkill, to: home + "/.claude/skills/demo/SKILL.md")
            skills = scanner.scan()
            expect(skills.first { $0.name == "demo" }?.removableAgents, ["Codex"], "a real Claude Code copy is kept")

            try write("replaced by a local skill", to: canonical + "/SKILL.md")
            skills = scanner.scan()
            check(skills.first { $0.name == "demo" }?.managedBySkillsCLI != true, "changed contents lose management")
        }
        withTemporaryFolder { home in
            try mkdir(home + "/.claude")
            try write("---\nname: local-skill\ndescription: d\n---\n", to: home + "/.agents/skills/local-skill/SKILL.md")
            try write(
                json(["skills": ["local-skill": ["source": home + "/src/skills", "sourceType": "local"]]]),
                to: home + "/.agents/.skill-lock.json")
            let skill = InstalledSkillScanner(home: home, environment: [:]).scan().first
            check(skill?.isRecordedLocal == true, "a local install keeps its recorded source")
            expect(skill?.displaySource, "~/src/skills", "recorded source reads from ~")
            expect(skill?.removableAgents, [], "a recorded local source grants no removal")
            expect(skill?.agents, [], "no detected agent reads the canonical folder")
        }
    }

    // MARK: - Matching

    static func matching() {
        func installed(_ name: String, source: String?) -> InstalledSkill {
            var skill = InstalledSkill(name: name, path: "/x/\(name)", agents: ["Codex"], locations: [], description: nil)
            if let source {
                skill.lock = SkillLockEntry(
                    source: source, sourceType: "github", sourceURL: nil, ref: nil, skillPath: "SKILL.md",
                    skillFolderHash: nil, installedAt: nil, updatedAt: nil)
                skill.displaySource = source
            }
            return skill
        }
        let index = InstalledSkillMatch.index([
            installed("pdf", source: "https://github.com/Acme/Skills.git"), installed("loose", source: nil)
        ])
        let pdf = RegistrySkill(id: "1", skillId: "PDF", name: "pdf", installs: 0, source: "acme/skills")
        expect(
            InstalledSkillMatch.match(pdf, installedByName: index),
            .exact(agents: ["Codex"], source: "https://github.com/Acme/Skills.git"), "same source, any spelling")
        let other = RegistrySkill(id: "2", skillId: "pdf", name: "pdf", installs: 0, source: "other/skills")
        check(InstalledSkillMatch.match(other, installedByName: index).isConflict, "another source conflicts")
        let loose = RegistrySkill(id: "3", skillId: "loose", name: "loose", installs: 0, source: "a/b")
        check(InstalledSkillMatch.match(loose, installedByName: index).isConflict, "an untracked install conflicts")
        let fresh = RegistrySkill(id: "4", skillId: "new", name: "new", installs: 0, source: "a/b")
        expect(InstalledSkillMatch.match(fresh, installedByName: index), .none, "not installed")
        expect(InstalledSkillMatch.normalizedGitHubSource("git@github.com:A/B.git"), "a/b", "ssh remote")
    }

    // MARK: - Updates

    static func updates() {
        func entry(_ path: String?, _ hash: String?, type: String = "github") -> SkillLockEntry {
            SkillLockEntry(
                source: "o/r", sourceType: type, sourceURL: nil, ref: nil, skillPath: path, skillFolderHash: hash,
                installedAt: nil, updatedAt: nil)
        }
        let candidates = SkillUpdatePolicy.candidates([
            "a": entry("skills/a/SKILL.md", "aaa"), "root": entry("SKILL.md", "rrr"),
            "local": entry("x/SKILL.md", "lll", type: "local"), "nohash": entry("y/SKILL.md", nil)
        ])
        expect(candidates["o/r"]?.map(\.name), ["a", "root"], "only GitHub entries with hashes")
        expect(candidates["o/r"]?.map(\.folder), ["skills/a", ""], "folder from skill path")
        let outdated = SkillUpdatePolicy.outdated(candidates["o/r"] ?? [], rootTree: "new", trees: ["skills/a": "AAA"])
        expect(outdated, ["root"], "hashes compare without case; a moved root is outdated")
        let tree = SkillUpdatePolicy.parseTree(
            Data(json(["sha": "r", "tree": [["path": "skills/a", "type": "tree", "sha": "s"]]]).utf8))
        expect(tree?.trees["skills/a"], "s", "tree ids")
        check(SkillUpdatePolicy.parseTree(Data(json(["sha": "r", "tree": [], "truncated": true]).utf8)) == nil,
              "a truncated tree is unusable")
    }

    // MARK: - Content locator

    static func contentLocator() {
        let skill = RegistrySkill(id: "1", skillId: "vercel-deploy", name: "Deploy", installs: 0, source: "vercel-labs/skills")
        expect(
            SkillContentLocator.candidateFolderNames(skill), ["vercel-deploy", "deploy", "Deploy"],
            "owner prefix stripped")
        check(
            SkillContentLocator.flatURLs(skill).first?.absoluteString
                == "https://raw.githubusercontent.com/vercel-labs/skills/main/skills/vercel-deploy/SKILL.md",
            "flat URLs start with skills/ on main")
        let files: [(path: String, url: URL)] = [
            (".hidden/deploy/SKILL.md", URL(string: "https://h")!),
            ("skills/ops/deploy/SKILL.md", URL(string: "https://deep")!),
            ("deploy/SKILL.md", URL(string: "https://shallow")!),
            ("SKILL.md", URL(string: "https://root")!)
        ]
        expect(SkillContentLocator.bestMatch(skill, among: files)?.absoluteString, "https://shallow", "visible, shallow")
        let soleRoot: [(path: String, url: URL)] = [("SKILL.md", URL(string: "https://root")!)]
        expect(SkillContentLocator.bestMatch(skill, among: soleRoot)?.absoluteString, "https://root", "sole root file")
        let blob = json(["content": "aGVs\nbG8=", "encoding": "base64"])
        expect(SkillContentLocator.decodeBlob(Data(blob.utf8)), "hello", "base64 blob with line breaks")
        let tree = json([
            "tree": [
                ["path": "a/SKILL.md", "type": "blob", "url": "https://api/a"],
                ["path": "a/README.md", "type": "blob", "url": "https://api/r"]
            ]
        ])
        expect(SkillContentLocator.skillFiles(inTree: Data(tree.utf8)).map(\.path), ["a/SKILL.md"], "SKILL.md blobs")
    }

    // MARK: - Plugins

    static func plugins() {
        let installs = try? AgentPluginParser.claudeInstalls(
            Data(
                json([
                    "version": 2,
                    "plugins": [
                        "agent-browser@agent-browser": [
                            ["scope": "user", "installPath": "/tmp/claude/agent-browser", "version": "abc123"]
                        ],
                        "project-tools@team": [
                            ["scope": "project", "projectPath": "/tmp/project-a"],
                            ["scope": "project", "projectPath": "/tmp/project-b"]
                        ]
                    ]
                ]).utf8))
        expect(installs?.count, 3, "one record per install")
        let plugins = (installs ?? []).map { AgentPluginParser.claudePlugin($0, enabled: nil) }
        expect(Set(plugins.map(\.id)).count, 3, "project installs stay distinct")
        expect(plugins.first?.name, "agent-browser", "name before @")
        expect(plugins.first?.marketplace, "agent-browser", "marketplace after @")
        check((try? AgentPluginParser.claudeInstalls(Data("[]".utf8))) == nil, "malformed registry is an error")
        expect(
            AgentPluginParser.claudeEnabledPlugins(Data(json(["enabledPlugins": ["a@b": true, "c@d": false, "e": 1]]).utf8)),
            ["a@b": true, "c@d": false], "enabled map keeps booleans")
        let user = plugins[0]
        expect(user.command(.disable), ["plugin", "disable", "agent-browser@agent-browser", "--scope", "user", "--json"],
               "Claude Code disable")
        expect(
            user.command(.remove),
            ["plugin", "uninstall", "agent-browser@agent-browser", "--scope", "user", "--keep-data", "--json"],
            "Claude Code removal keeps data")
        expect(plugins[1].command(.remove), nil, "project installs are left to their project")
        let toml = """
            model = "x"
            [plugins."documents@openai-primary-runtime"]
            enabled = true
            [plugins.'pdf@openai']
            enabled = false # comment
            [marketplaces.openai]
            enabled = true
            """
        expect(
            AgentPluginParser.codexEnabledPlugins(toml), ["documents@openai-primary-runtime": true, "pdf@openai": false],
            "Codex plugin tables")
        expect(AgentPluginParser.preferredVersionFolder(["1.2.0", "1.10.0", "latest", ".tmp"]), "1.10.0", "newest version")
        let codex = AgentPlugin(host: .codex, pluginID: "tools@market", name: "tools")
        expect(codex.command(.remove), ["plugin", "remove", "tools@market", "--json"], "Codex removal")
        expect(codex.command(.disable), nil, "Codex plugins are only removed")

        withTemporaryFolder { home in
            try write(
                json([
                    "version": 2,
                    "plugins": [
                        "stripe@official": [["scope": "user", "installPath": "/x/stripe", "version": "1.0"]],
                        "team@market": [["scope": "local", "projectPath": home + "/proj"]]
                    ]
                ]), to: home + "/.claude/plugins/installed_plugins.json")
            try write(json(["enabledPlugins": ["stripe@official": false]]), to: home + "/.claude/settings.json")
            try write(json(["enabledPlugins": ["team@market": true]]), to: home + "/proj/.claude/settings.local.json")
            try write("[plugins.\"docs@bundled\"]\nenabled = true\n", to: home + "/.codex/config.toml")
            try write(
                json(["name": "docs", "version": "2.0", "description": "Docs"]),
                to: home + "/.codex/plugins/cache/bundled/docs/2.0/.codex-plugin/plugin.json")
            try mkdir(home + "/.codex/plugins/cache/bundled/docs/latest")
            let listing = AgentPluginScanner(home: home, environment: [:]).scan()
            expect(listing.problems, [:], "both registries read")
            let stripe = listing.plugins.first { $0.pluginID == "stripe@official" }
            expect(stripe?.enabled, false, "user-scope state from settings.json")
            expect(listing.plugins.first { $0.pluginID == "team@market" }?.enabled, true, "local scope state")
            let docs = listing.plugins.first { $0.host == .codex }
            expect(docs?.pluginID, "docs@bundled", "Codex id")
            expect(docs?.enabled, true, "Codex state from config.toml")
            expect(docs?.version, "2.0", "Codex version from its manifest")
        }
        withTemporaryFolder { home in
            let listing = AgentPluginScanner(home: home, environment: [:]).scan()
            expect(Set(listing.problems.keys), [.claudeCode, .codex], "missing hosts are reported, not empty")
        }
    }

    // MARK: - Command line

    static func commandLine() {
        expect(
            SkillsCommandLine.installArguments(source: "o/r", skillID: "s", agentIDs: ["claude-code", "codex"]),
            ["add", "o/r@s", "-g", "-a", "claude-code", "codex", "-y"], "install arguments")
        expect(SkillsCommandLine.removeArguments(name: "s", agentIDs: ["codex"]), ["remove", "s", "-g", "-a", "codex", "-y"],
               "remove arguments")
        expect(SkillsCommandLine.npxArguments(["list"]), ["-y", "skills@latest", "list"], "npx runs skills@latest")
        let environment = SkillsCommandLine.environment(base: ["HOME": "/h"], path: "/bin", disablesTelemetry: true)
        expect(environment["DISABLE_TELEMETRY"], "1", "telemetry opt-out")
        expect(environment["PATH"], "/bin", "search path")
        expect(SkillsCommandLine.environment(base: [:], path: "", disablesTelemetry: false)["DISABLE_TELEMETRY"], nil,
               "telemetry left alone")
        expect(SkillsCommandLine.expandedCustomPath(" ~/bin/npx ", home: "/h"), "/h/bin/npx", "tilde expansion")
        expect(SkillsCommandLine.expandedCustomPath("  ", home: "/h"), nil, "empty means automatic")
        check(!SkillsCommandLine.isUsableCustomNpx("/usr/bin/node", isExecutableFile: { _ in true }), "must be npx")
        check(!SkillsCommandLine.isUsableCustomNpx("/x/npx", isExecutableFile: { _ in false }), "must be executable")
        let listings = ["/h/.nvm/versions/node": ["v18.1.0", "v20.11.1"], "/opt/homebrew/opt": ["node@18", "python"]]
        let existing: Set<String> = [
            "/h/.nvm/versions/node/v18.1.0/bin", "/h/.nvm/versions/node/v20.11.1/bin", "/h/.volta/bin",
            "/opt/homebrew/opt/node@18/bin/node"
        ]
        let path = SkillsCommandLine.searchPath(
            home: "/h", environment: ["PATH": "/usr/bin:/custom"], customNpx: "/custom/tools/npx",
            listDirectory: { listings[$0] ?? [] }, exists: existing.contains)
        expect(
            Array(path.prefix(5)),
            ["/custom/tools", "/h/.nvm/versions/node/v20.11.1/bin", "/h/.nvm/versions/node/v18.1.0/bin", "/h/.volta/bin",
             "/opt/homebrew/opt/node@18/bin"],
            "custom folder, then newest nvm, shims and Homebrew node")
        check(path.contains("/custom") && path.filter { $0 == "/usr/bin" }.count == 1, "inherited PATH kept, deduplicated")
        expect(
            SkillsCommandLine.resolveNpx(
                customNpx: nil, searchPath: ["/a", "/b"], isExecutableFile: { $0 == "/b/npx" }), "/b/npx",
            "first npx on the path")
        expect(
            SkillsCommandLine.resolveNpx(customNpx: "/x/node", searchPath: ["/b"], isExecutableFile: { _ in true }), nil,
            "an unusable custom path is not replaced silently")
        expect(SkillsCommandLine.strippingEscapes("\u{1B}[31mError\u{1B}[0m: bad\r"), "Error: bad", "ANSI stripped")
        let long = String(repeating: "x", count: 600) + "END"
        let excerpt = SkillsCommandLine.failureExcerpt(standardOutput: long, standardError: "")
        check(excerpt.hasPrefix("…") && excerpt.hasSuffix("END") && excerpt.count == 501, "the tail is kept")
    }

    // MARK: - Package inspector

    static let pluginSchema = "https://agent-plugins.org/schemas/1.0.0/plugin.schema.json"
    static let mcpSchema = "https://agent-plugins.org/schemas/1.0.0/mcp.schema.json"

    static func inspect(_ path: String) -> AgentPackageInspection? {
        try? AgentPackageInspector(home: "/nonexistent").inspect(path)
    }

    static func skillFile(_ root: String, _ name: String, _ frontmatter: String) throws {
        try write("---\n\(frontmatter)\n---\n\nInstructions.\n", to: "\(root)/skills/\(name)/SKILL.md")
    }

    static func messages(_ result: AgentPackageInspection?) -> String {
        (result?.issues ?? []).map(\.message).joined(separator: "\n")
    }

    // swiftlint:disable:next function_body_length
    static func packageInspector() {
        withTemporaryFolder { root in
            let directory = root + "/pdf-reader"
            try write(
                """
                ---
                name: pdf-reader
                description: Read PDF files when requested.
                license: MIT
                compatibility: Requires a PDF reader
                metadata:
                  author: example
                allowed-tools: Read
                ---

                Read the document.

                """,
                to: directory + "/SKILL.md")
            try write("Guide", to: directory + "/references/guide.md")
            let result = inspect(directory)
            expect(result?.kind, .skill, "an Agent Skill")
            check(result?.valid == true, "a valid skill")
            expect(result?.skills.first?.license, "MIT", "license")
            expect(result?.skills.first?.compatibility, "Requires a PDF reader", "compatibility")
            expect(result?.skills.first?.allowedTools, "Read", "allowed tools")
            expect(result?.skills.first?.metadata.map(\.key), ["author"], "metadata")
            expect(result?.skills.first?.files, ["references/guide.md"], "resources")
        }
        withTemporaryFolder { root in
            let directory = root + "/pdf-reader"
            try write(
                "---\nname: PDF--Reader\ndescription: ''\nmetadata:\n  version: 2\nallowed-tools:\n  - Read\n---\n",
                to: directory + "/SKILL.md")
            let result = inspect(directory)
            check(result?.valid == false, "naming and metadata violations")
            let text = messages(result)
            for word in ["name", "description", "metadata", "allowed-tools"] {
                check(text.contains(word), "reports \(word)")
            }
        }
        withTemporaryFolder { root in
            let directory = root + "/large-skill"
            try write("---\nname: large-skill\ndescription: Large resources.\n---\n", to: directory + "/SKILL.md")
            for index in 0..<505 { try write("x", to: directory + "/file-\(index).txt") }
            let result = inspect(directory)
            check((result?.skills.first?.files.count ?? 999) <= 500, "resources are bounded")
            check(messages(result).lowercased().contains("truncated"), "truncation reported")
        }
        withTemporaryFolder { root in
            try write(json(["$schema": pluginSchema, "name": "example.plugin"]), to: root + "/plugin.json")
            try skillFile(root, "summarize", "name: summarize\ndescription: Summarize text when asked.")
            try skillFile(root, "bad", "name: wrong\ndescription: Wrong directory name.")
            try write(
                json([
                    "$schema": mcpSchema,
                    "mcpServers": [
                        "remote": ["type": "streamable-http", "url": "https://example.com/mcp"],
                        "unsafe": ["type": "stdio", "command": "../outside"]
                    ]
                ]), to: root + "/mcp.json")
            let result = inspect(root)
            expect(result?.kind, .agentPlugin, "portable plugin")
            expect(result?.skills.map(\.name), ["bad", "summarize"], "every skill listed")
            expect(result?.skills.first { $0.name == "bad" }?.valid, false, "a bad skill is marked")
            expect(result?.mcpServers.map(\.valid), [true, false], "server validity")
            check(result?.valid == false, "the package is invalid")
        }
        withTemporaryFolder { root in
            try write(json(["name": "example"]), to: root + "/plugin.json")
            try skillFile(root, "summarize", "name: summarize\ndescription: Summarize text.")
            let result = inspect(root)
            expect(result?.skills.count, 0, "an invalid manifest stops discovery")
            check(result?.issues.first?.message.lowercased().contains("schema") == true, "schema reported first")
        }
        withTemporaryFolder { root in
            let outside = root + "/outside"
            let package = root + "/package"
            try write(json(["$schema": pluginSchema, "name": "safe-plugin"]), to: package + "/plugin.json")
            try mkdir(package + "/skills")
            try write("---\nname: escaped\ndescription: Should not be read.\n---\n", to: outside + "/SKILL.md")
            try symlink(outside, at: package + "/skills/escaped")
            let result = inspect(package)
            expect(result?.skills.count, 0, "a link out of the package is never read")
            check(messages(result).contains("outside"), "escape reported")
        }
        withTemporaryFolder { root in
            let outside = root + "/outside"
            let package = root + "/package"
            try write(json(["name": "outside"]), to: outside + "/plugin.json")
            try mkdir(package)
            try symlink(outside + "/plugin.json", at: package + "/plugin.json")
            let result = inspect(package)
            expect(result?.kind, .agentPlugin, "linked manifest recognized")
            check(result?.valid == false, "but rejected")
        }
        withTemporaryFolder { root in
            let outside = root + "/outside"
            let package = root + "/package"
            try write("outside", to: outside + "/server")
            try mkdir(package + "/bin")
            try symlink(outside + "/server", at: package + "/bin/server")
            try write(json(["$schema": pluginSchema, "name": "mcp-test"]), to: package + "/plugin.json")
            try write(
                json([
                    "$schema": mcpSchema,
                    "mcpServers": [
                        "escapedCommand": ["type": "stdio", "command": "./bin/server"],
                        "escapedCwd": ["type": "stdio", "command": "node", "cwd": "./../outside"]
                    ]
                ]), to: package + "/mcp.json")
            expect(inspect(package)?.mcpServers.map(\.valid), [false, false], "command and cwd may not escape")
        }
        withTemporaryFolder { root in
            try write(json(["$schema": pluginSchema, "name": "a-.b", "extra": true]), to: root + "/plugin.json")
            try write(
                json([
                    "$schema": mcpSchema,
                    "mcpServers": [
                        "local": ["type": "stdio", "command": "node", "cwd": "${PLUGIN_ROOT}"],
                        "data": ["type": "stdio", "command": "node", "cwd": "${PLUGIN_DATA}/cache"],
                        "loopback": ["type": "streamable-http", "url": "http://127.0.0.2/mcp"]
                    ]
                ]), to: root + "/mcp.json")
            let result = inspect(root)
            check(result?.valid == true, "permitted names and working directories")
            expect(result?.issues.map(\.level), [.warning], "only the unknown field warns")
            expect(result?.mcpServers.map(\.valid), [true, true, true], "all servers valid")
        }
        withTemporaryFolder { root in
            try write("server", to: root + "/bin/server")
            try mkdir(root + "/work")
            try write(json(["$schema": pluginSchema, "name": "mcp-files"]), to: root + "/plugin.json")
            try write(
                json([
                    "$schema": mcpSchema,
                    "mcpServers": [
                        "a-missingCommand": ["type": "stdio", "command": "./bin/missing"],
                        "b-directoryCommand": ["type": "stdio", "command": "./bin"],
                        "c-missingCwd": ["type": "stdio", "command": "node", "cwd": "${PLUGIN_ROOT}/missing"],
                        "d-fileCwd": ["type": "stdio", "command": "node", "cwd": "./bin/server"],
                        "e-valid": ["type": "stdio", "command": "./bin/server", "cwd": "./work"],
                        "f-generatedData": ["type": "stdio", "command": "node", "cwd": "${PLUGIN_DATA}/future"]
                    ]
                ]), to: root + "/mcp.json")
            expect(
                inspect(root)?.mcpServers.map(\.valid), [false, false, false, false, true, true],
                "package-relative commands and folders must exist")
        }
        withTemporaryFolder { root in
            try symlink("missing.json", at: root + "/plugin.json")
            let result = inspect(root)
            expect(result?.kind, .agentPlugin, "dangling manifest recognized")
            check(result?.issues.first?.message.contains("dangling symlink") == true, "dangling link reported")
        }
        withTemporaryFolder { root in
            try write(json(["$schema": pluginSchema, "name": "demo"]), to: root + "/plugin.json")
            try write(
                json([
                    "$schema": mcpSchema,
                    "mcpServers": [
                        "a-remote": ["type": "streamable-http", "url": "http://127.evil.example/mcp"],
                        "b-invalid": ["type": "streamable-http", "url": "https://example.com/mcp", "headers": ["Bad Header": "x"]],
                        "c-duplicate": [
                            "type": "streamable-http", "url": "https://example.com/mcp", "headers": ["X-Test": "a", "x-test": "b"]
                        ]
                    ]
                ]), to: root + "/mcp.json")
            let result = inspect(root)
            expect(result?.mcpServers.map(\.valid), [false, false, false], "insecure HTTP servers")
            let text = messages(result)
            check(text.contains("Invalid or insecure MCP URL"), "loopback disguise")
            check(text.contains("Invalid HTTP header field"), "bad header")
            check(text.contains("Duplicate HTTP header name"), "duplicate header")
        }
        withTemporaryFolder { root in
            try write(json(["$schema": pluginSchema, "name": "env-test"]), to: root + "/plugin.json")
            try write(
                json([
                    "$schema": mcpSchema,
                    "mcpServers": [
                        "a-bad": ["type": "stdio", "command": "node", "env": ["PLUGIN_ROOT": "override"]],
                        "b-good": ["type": "stdio", "command": "node"]
                    ]
                ]), to: root + "/mcp.json")
            expect(inspect(root)?.mcpServers.map(\.valid), [false, true], "reserved variables")
        }
        withTemporaryFolder { root in
            try write(json(["name": "claude-test"]), to: root + "/claude/.claude-plugin/plugin.json")
            try mkdir(root + "/claude/hooks")
            try write(json(["name": "codex-test"]), to: root + "/codex/.codex-plugin/plugin.json")
            let claude = inspect(root + "/claude")
            expect(claude?.kind, .claudePlugin, "Claude Code layout")
            check(claude?.entries.contains("hooks/") == true, "entries mark folders")
            expect(inspect(root + "/codex")?.kind, .codexPlugin, "Codex layout")
        }
        withTemporaryFolder { root in
            switch Result(catching: { () throws(AgentPackageInspector.Failure) in
                try AgentPackageInspector(home: root).inspect(root + "/missing")
            }) {
            case .success: check(false, "a missing folder fails")
            case .failure(let failure): check(!failure.message.isEmpty, "a missing folder explains itself")
            }
            try write("x", to: root + "/file.txt")
            check((try? AgentPackageInspector(home: root).inspect("~/file.txt")) == nil, "a file is not a package")
            try mkdir(root + "/empty")
            expect(inspect(root + "/empty")?.kind, .unknown, "no manifest")
        }
    }
}
