# Skills

AI agent skills and plugins, built in. Four launcher commands, owned by Settings › Skills:

| Command               | Screen (`PaletteMode`) | Does                                                                  |
| --------------------- | ---------------------- | --------------------------------------------------------------------- |
| Search Skills         | `.skillSearch`         | the skills.sh registry as you type; ↵ opens a skill, ⌘↵ installs it   |
| Manage Skills         | `.installedSkills`     | every global skill across agents, split by who manages it             |
| Manage Plugins        | `.agentPlugins`        | Claude Code and Codex plugins, one row per install                    |
| Inspect Agent Package | `.agentPackage`        | validates a local skill or plugin folder typed into the search field  |

Two screens are only ever pushed: `.skillDetail` (one registry skill's page) and `.skillInstall` (the
agent picker). `SkillsCoordinator` on `AppCore` owns the six sessions behind them and builds every
screen through `screen(for:)`, so `RootPaletteView` holds one `case` and two hooks for the feature.

## Invariants

- **Reading is native; only CLI-owned changes run the CLI.** Search, audits, skill contents, repository
  stats and update checks are HTTPS reads (`SkillsRegistryClient`). Installed skills come from the
  agents' folders (`InstalledSkillScanner`), plugins from each host's registry on disk
  (`AgentPluginScanner`), and packages from the folder itself (`AgentPackageInspector`). `npx skills`
  runs only to install, replace or remove a CLI-managed skill, and `claude`/`codex` only to enable,
  disable or remove one of their plugins. Nothing else spawns a process.
- **The listing is `skills list -g`, re-implemented.** `SkillAgentCatalog` mirrors the Skills CLI's own
  agent table (ids, display names, global folders, detection paths, which agents read
  `~/.agents/skills` directly). The canonical folder is scanned first, then each detected agent's
  folder, then any undetected agent's folder that exists. A skill needs a SKILL.md with a string `name`
  and `description`, as the CLI requires. When the CLI adds an agent, add its row there.
- **Only a verified install is ever changed by the CLI.** A skill is CLI-managed when its lock entry
  (`~/.agents/.skill-lock.json`, or `$XDG_STATE_HOME/skills/`) is a GitHub install with a full git
  hash, it sits at `~/.agents/skills/<name>`, and that folder's git tree hash still equals the
  recorded one (`GitTreeHash`). Removal is offered per agent only for Codex and for a Claude Code entry
  that is absent or a link to the canonical copy, and the scan is repeated right before the CLI runs.
  A local-path lock entry is shown as recorded and grants nothing.
- **Anything the CLI did not install goes to the Trash.** Removing a local or externally managed skill
  asks through `DialogController`, listing every folder and link it was found at, then
  `FileManager.trashItem`s each one: a link is trashed as a link, never followed.
- **Updates are shown, never run.** `SkillUpdatePolicy` compares each lock hash with GitHub's tree
  listing; `skills check` is avoided because it reinstalls as a side effect, and `skills update` can
  change other agents' installs, so the screen explains that instead of offering it.
- **An install always passes the audits first.** `confirmInstall` uses the audit report already
  fetched for the page or fetches it, and `SkillInstallRisk` titles the confirmation: a failed audit
  beats an unverifiable one, which beats a pending one (no audits is never read as safe). Replacing a
  skill installed from another source always includes the agents holding the copy it replaces.
- **One CLI run at a time, never on the main actor.** `SkillsCoordinator.run` refuses a second run
  while one is going (concurrent npx runs race in its cache). `SkillsCommandRunner` runs without a
  shell, stdin closed, both streams drained on their own threads, with a five-minute timeout;
  cancellation terminates the child. A failure dialog shows the tail of what the CLI printed.
- **npx is resolved per run.** A custom path must name an executable called `npx`; otherwise
  `SkillsCommandLine.searchPath` walks nvm and fnm installs newest first, then n, Volta, mise, asdf,
  Bun, Nix, Homebrew's versioned `node@` kegs, Homebrew and the system folders, then the inherited PATH,
  and the first `npx` wins. `DISABLE_TELEMETRY=1` is set when Settings asks for it.
- **Every fetch uses a private `.ephemeral`, `urlCache = nil` session**, as `CurrencyRateStore` does,
  and nothing Skills reads is written to disk. Search is debounced 300 ms; a newer query cancels the
  older request, and a stale answer is dropped by comparing its query.
- **The GitHub token lives in the Keychain only** (`KeychainSecretStore.skillsGitHubToken`): never in
  defaults, `settings.json`, iCloud Sync or a backup. It is sent only to `api.github.com`.
- **Nothing runs while the screens are closed.** The coordinator is `lazy`; sessions load when their
  screen opens, and leaving every Skills mode drops results, documents, audits and plugin listings.
  The installed list is kept for the next visit.
- **Tests never touch the real home.** Every scanner, the inspector and the lock path take the home
  folder and environment as parameters; `SkillsTests` roots each fixture in its own temporary folder.

## Settings

| Setting                       | Key                       | Travels                                             |
| ----------------------------- | ------------------------- | --------------------------------------------------- |
| Commands                      | `skills.commands`         | settings file, iCloud Sync (hotkeys and aliases)    |
| Custom npx Path               | `skillsNpxPath`           | stays on this Mac: names a toolchain, like extensions' |
| Disable Skills CLI Telemetry  | `skills.disableTelemetry` | settings file, iCloud Sync                          |
| Default Agents                | `skills.defaultAgents`    | settings file only: it names agents on this Mac     |
| GitHub Personal Access Token  | Keychain                  | nowhere                                             |

## Actions

| Screen          | ↵                  | ⌘↵                     | Also                                                                   |
| --------------- | ------------------ | ---------------------- | ---------------------------------------------------------------------- |
| Search Skills   | View Details       | Install / Replace      | ⇧⌘C contents, ⌘O skills.sh, ⌘I details; ⌘K filters by owner            |
| Skill page      | Install / Replace  | Copy Skill Contents    | ⌘O skills.sh, repository, each audit                                   |
| Install picker  | toggle the agent   | install                | the first row installs; ⌘K selects all detected agents or none         |
| Manage Skills   | Show in Finder     | Open in Editor         | ⇧⌘C/⌥⌘C/⌃⌘C copy, ⌃X remove, ⌘R refresh; ⌘K filters by agent           |
| Manage Plugins  | Show in Finder     | Enable / Disable       | ⌥⌘C id, ⌃⌘C path, ⌃X remove, ⌘R refresh; ⌘K filters by host            |
| Inspect Package | Inspect Again      | Show in Finder         | ⌘O chooses a folder, ⌃⌘C copies its path                               |

Claude Code plugins in project or local scope are listed but not changed: only their own project's CLI
can. Codex plugins are read from `plugins/cache/<marketplace>/<plugin>/<version>` with their enabled
state from `config.toml`; a plugin `config.toml` says nothing about shows as Unknown.

The package inspector follows Agent Skills (frontmatter `name`, `description`, `license`,
`compatibility`, `metadata`, `allowed-tools`) and Agent Plugins v1 (`plugin.json`, `skills/`,
`mcp.json`), and recognizes Claude Code and Codex layouts without validating them fully. It never
follows a link out of the package, lists at most 500 resources per skill, and lists MCP servers by
name (JSON object order is not preserved). Frontmatter is read by `SkillYAMLParser`, a block-YAML
subset: mappings, sequences, plain, quoted, literal and folded scalars, and one-line flow collections.
