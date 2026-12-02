import Foundation

@main
struct PortManagerTests {
    static func main() {
        var failures = 0

        func check(_ description: String, _ condition: @autoclosure () -> Bool) {
            if condition() {
                print("PASS  \(description)")
            } else {
                print("FAIL  \(description)")
                failures += 1
            }
        }

        // Exposure: what `inet_ntop` writes for each kind of bind.
        check("0.0.0.0 is open to the network", PortExposure.classify("0.0.0.0") == .allInterfaces)
        check(":: is open to the network", PortExposure.classify("::") == .allInterfaces)
        check("an lsof-style * is open to the network", PortExposure.classify("*") == .allInterfaces)
        check("127.0.0.1 stays on this Mac", PortExposure.classify("127.0.0.1") == .loopback)
        check("any 127/8 address stays on this Mac", PortExposure.classify("127.0.0.53") == .loopback)
        check("::1 stays on this Mac", PortExposure.classify("::1") == .loopback)
        check("a bracketed ::1 stays on this Mac", PortExposure.classify("[::1]") == .loopback)
        check(
            "an IPv4-mapped loopback stays on this Mac",
            PortExposure.classify("::ffff:127.0.0.1") == .loopback)
        check(
            "a LAN address is one interface",
            PortExposure.classify("192.168.1.4") == .specificInterface)
        check(
            "a link-local IPv6 address is one interface",
            PortExposure.classify("fe80::1") == .specificInterface)
        check(
            "exposure orders by reach",
            PortExposure.loopback < .specificInterface && .specificInterface < .allInterfaces)
        check(
            "a wildcard displays as *",
            PortBinding(address: "::", port: 80).displayAddress == "*"
                && PortBinding(address: "127.0.0.1", port: 80).displayAddress == "127.0.0.1")

        // The index: one row per process and port, lowest port first.
        func process(
            _ pid: Int32, _ name: String, _ bindings: [(String, Int)], user: String? = "dev",
            path: String? = nil, parent: ParentProcess? = nil
        ) -> ListeningProcess {
            ListeningProcess(
                identity: ProcessIdentity(pid: pid, startedAt: UInt64(pid) * 1_000), name: name,
                path: path, commandLine: nil, uid: 501, user: user, parent: parent,
                bindings: bindings.map { PortBinding(address: $0.0, port: $0.1) })
        }
        let node = process(
            700, "node", [("127.0.0.1", 3000), ("::1", 3000), ("127.0.0.1", 9229)],
            path: "/opt/homebrew/bin/node")
        let control = process(
            400, "ControlCenter", [("0.0.0.0", 7000), ("::", 7000), ("0.0.0.0", 5000)],
            path: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter")
        let mixed = process(900, "postgres", [("127.0.0.1", 5432), ("192.168.1.4", 5432)])
        let twin = process(650, "node", [("0.0.0.0", 3000)])
        let index = OpenPortIndex(
            processes: [node, control, mixed, twin], names: PortNames([3000: "Next.js"]))

        check(
            "one row per process and port, lowest port first",
            index.ports.map(\.port) == [3000, 3000, 5000, 5432, 7000, 9229])
        check(
            "two processes on one port order by name, then PID",
            index.ports.prefix(2).map(\.process.pid) == [650, 700])
        let nodeWeb = index.ports.first { $0.process.pid == 700 && $0.port == 3000 }
        check(
            "IPv4 and IPv6 loopback both stay listed", nodeWeb?.addresses == ["127.0.0.1", "::1"])
        check("a loopback-only port is loopback", nodeWeb?.exposure == .loopback)
        let airplay = index.ports.first { $0.port == 7000 }
        check("IPv4 and IPv6 wildcards collapse into one *", airplay?.addresses == ["*"])
        check("a wildcard port is open to the network", airplay?.exposure == .allInterfaces)
        check(
            "the widest bind decides a port's exposure",
            index.ports.first { $0.port == 5432 }?.exposure == .specificInterface)
        check("a named port carries its name", nodeWeb?.name == "Next.js")
        check("an unnamed port has none", index.ports.first { $0.port == 9229 }?.name == nil)
        check("a row's id joins PID and port", nodeWeb?.id == "700:3000")
        check("a port opens on localhost", nodeWeb?.url.absoluteString == "http://localhost:3000")
        check("the label names process and port", nodeWeb?.label == "node (3000 (Next.js))")
        check(
            "an unnamed label is just the port",
            index.ports.first { $0.port == 9229 }?.label == "node (9229)")

        // Search: every word lands on a field.
        check("an empty query lists everything", index.matching("  ").count == index.ports.count)
        check("a port number finds its rows", index.matching("3000").count == 2)
        check("a leading colon is ignored", index.matching(":5432").map(\.port) == [5432])
        check("a process name matches case-insensitively", index.matching("CONTROL").count == 2)
        check("a port name matches", index.matching("next").count == 2)
        check("a PID matches", index.matching("900").map(\.process.name) == ["postgres"])
        check("an address matches", index.matching("192.168").map(\.port) == [5432])
        check("every word has to land", index.matching("node 9229").map(\.port) == [9229])
        check("an unmatched word finds nothing", index.matching("node nginx").isEmpty)
        check(
            "the listeners on one port, for Kill Process Listening on Port",
            index.processes(listeningOn: 3000).map(\.pid) == [650, 700])
        check("no listener on an unused port", index.processes(listeningOn: 8080).isEmpty)

        // App bundles: the outermost .app, so helpers show the app people know.
        check(
            "an app's executable resolves to its bundle",
            control.appBundlePath == "/System/Library/CoreServices/ControlCenter.app")
        let helper = process(
            1, "Helper", [],
            path: "/Applications/Code.app/Contents/Frameworks/Code Helper.app/Contents/MacOS/Code Helper")
        check("a nested helper resolves to the outer app", helper.appBundlePath == "/Applications/Code.app")
        check("a bare binary has no bundle", node.appBundlePath == nil)
        check("a process without a path has no bundle", mixed.appBundlePath == nil)

        // Parents: launchd and an unreadable parent are never offered.
        check(
            "launchd is not killable",
            !ParentProcess(pid: 1, identity: ProcessIdentity(pid: 1, startedAt: 1), name: "launchd", path: nil)
                .isKillable)
        check(
            "a parent libproc couldn't describe is not killable",
            !ParentProcess(pid: 500, identity: nil, name: "sshd", path: nil).isKillable)
        check(
            "a described parent is killable",
            ParentProcess(pid: 500, identity: ProcessIdentity(pid: 500, startedAt: 9), name: "zsh", path: nil)
                .isKillable)

        // Port numbers as typed.
        check("digits parse", PortNumber.parse("3000") == 3000)
        check("surrounding spaces are fine", PortNumber.parse(" 8080 ") == 8080)
        check("a leading colon is fine", PortNumber.parse(":443") == 443)
        check("the highest port parses", PortNumber.parse("65535") == 65_535)
        check("past the highest port is refused", PortNumber.parse("65536") == nil)
        check("port 0 is refused", PortNumber.parse("0") == nil)
        check("letters are refused", PortNumber.parse("80a") == nil)
        check("a sign is refused", PortNumber.parse("-80") == nil && PortNumber.parse("+80") == nil)
        check("non-ASCII digits are refused", PortNumber.parse("٣٠٠٠") == nil)
        check("an empty field is refused", PortNumber.parse("") == nil && PortNumber.parse(":") == nil)
        check("six digits are refused", PortNumber.parse("003000") == nil)

        // Named ports: what defaults and settings.json store.
        let stored = PortNames(stored: ["3000": " Next.js ", "abc": "Bad", "70000": "Too High", "5432": " "])
        check("a stored name is trimmed", stored[3000] == "Next.js")
        check("a key that isn't a port is dropped", stored.byPort.count == 1)
        check("the stored form round-trips", PortNames(stored: stored.stored) == stored)
        let renamed = stored.setting("Vite", for: 5173).setting("Next", for: 3000)
        check("names list lowest port first", renamed.entries.map(\.port) == [3000, 5173])
        check("setting a name replaces the old one", renamed[3000] == "Next")
        check("removing a name forgets it", renamed.removing(3000)[3000] == nil)
        check("a blank name is not kept", stored.setting("  ", for: 8080)[8080] == nil)
        check("named ports search by port", renamed.matching("517").map(\.port) == [5173])
        check("named ports search by name", renamed.matching("vit").map(\.name) == ["Vite"])
        check("an empty search lists every name", renamed.matching("").count == 2)

        // Drafts typed into Named Ports' field.
        check(
            "port then name", NamedPortDraft.parse("3000 Next.js") == NamedPortDraft(port: 3000, name: "Next.js"))
        check(
            "name then port", NamedPortDraft.parse("Next.js 3000") == NamedPortDraft(port: 3000, name: "Next.js"))
        check(
            "a name may have spaces",
            NamedPortDraft.parse("8080 Admin API") == NamedPortDraft(port: 8080, name: "Admin API"))
        check(
            "a colon before the port is fine",
            NamedPortDraft.parse(":5173 Vite") == NamedPortDraft(port: 5173, name: "Vite"))
        check("a port alone is a search, not a draft", NamedPortDraft.parse("3000") == nil)
        check("a name alone is a search, not a draft", NamedPortDraft.parse("Next.js") == nil)
        check("no port, no draft", NamedPortDraft.parse("next js") == nil)
        check("an invalid port is no draft", NamedPortDraft.parse("99999 Big") == nil)
        check(
            "editing round-trips through the field",
            NamedPortDraft.parse(NamedPortDraft.query(for: NamedPort(port: 3000, name: "Next.js")))
                == NamedPortDraft(port: 3000, name: "Next.js"))

        // Preferences.
        check("Ask Each Time sends nothing yet", PortKillSignal.ask.signal == nil)
        check("Terminate sends SIGTERM", PortKillSignal.terminate.signal == SIGTERM)
        check("Force Kill sends SIGKILL", PortKillSignal.kill.signal == SIGKILL)
        check(
            "the stored spellings stay put",
            PortKillSignal.allCases.map(\.rawValue) == ["ask", "terminate", "kill"]
                && PortPrimaryAction.allCases.map(\.rawValue)
                    == ["kill", "openInBrowser", "copyURL", "copyPort", "showInFinder"])

        // KERN_PROCARGS2: argc, exec path, NUL padding, arguments, environment.
        func procArgs(_ arguments: [String], exec: String, padding: Int = 3) -> [UInt8] {
            var bytes = withUnsafeBytes(of: Int32(arguments.count)) { Array($0) }
            bytes += Array(exec.utf8) + [UInt8](repeating: 0, count: padding)
            for argument in arguments { bytes += Array(argument.utf8) + [0] }
            bytes += Array("PATH=/usr/bin".utf8) + [0]
            return bytes
        }
        check(
            "arguments join with spaces",
            ProcessArguments.commandLine(
                fromProcArgs: procArgs(["node", "server.js", "--port", "3000"], exec: "/usr/bin/node"))
                == "node server.js --port 3000")
        check(
            "an argument with a space is quoted",
            ProcessArguments.commandLine(
                fromProcArgs: procArgs(["/Applications/My App.app/x", "-v"], exec: "/x"))
                == "'/Applications/My App.app/x' -v")
        check(
            "a quote inside a quoted argument is escaped",
            ProcessArguments.commandLine(fromProcArgs: procArgs(["echo", "it's here"], exec: "/bin/echo"))
                == "echo 'it'\\''s here'")
        check(
            "the environment is never read as an argument",
            ProcessArguments.commandLine(fromProcArgs: procArgs(["a"], exec: "/a")) == "a")
        check("a truncated buffer reads nothing", ProcessArguments.commandLine(fromProcArgs: [1, 0]) == nil)
        check(
            "zero arguments read nothing",
            ProcessArguments.commandLine(fromProcArgs: procArgs([], exec: "/a")) == nil)

        if failures > 0 {
            print("\(failures) failure(s)")
            exit(1)
        }
        print("All port manager checks passed.")
    }
}
