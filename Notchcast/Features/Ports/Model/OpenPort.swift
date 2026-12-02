import Foundation

/// One row of Open Ports: a port one process listens on, with every address it is bound to.
struct OpenPort: Hashable, Sendable, Identifiable {
    let process: ListeningProcess
    let port: Int
    /// Distinct, in the kernel's order, wildcards written `*`.
    let addresses: [String]
    /// The widest reach of its binds: open to the network once any bind is, however else bound.
    let exposure: PortExposure
    /// The user's own label for the port, from Named Ports.
    let name: String?

    var id: String { "\(process.pid):\(port)" }

    /// `localhost` rather than an address: a wildcard or loopback bind answers on it either way.
    var url: URL { URL(string: "http://localhost:\(port)")! }

    /// What a message calls it: the process, then the port with its name when it has one.
    var label: String {
        let port = name.map { "\(self.port) (\($0))" } ?? String(self.port)
        return "\(process.name) (\(port))"
    }
}

/// Every open port, lowest first, searchable by what a row shows.
struct OpenPortIndex: Sendable {
    let ports: [OpenPort]

    init(processes: [ListeningProcess], names: PortNames) {
        var ports: [OpenPort] = []
        for process in processes {
            for port in process.ports {
                let binds = process.bindings.filter { $0.port == port }
                var addresses: [String] = []
                for bind in binds where !addresses.contains(bind.displayAddress) {
                    addresses.append(bind.displayAddress)
                }
                let exposure = binds.map { PortExposure.classify($0.address) }.max() ?? .loopback
                ports.append(
                    OpenPort(
                        process: process, port: port, addresses: addresses, exposure: exposure,
                        name: names[port]))
            }
        }
        self.ports = ports.sorted {
            if $0.port != $1.port { return $0.port < $1.port }
            let order = $0.process.name.localizedStandardCompare($1.process.name)
            if order != .orderedSame { return order == .orderedAscending }
            return $0.process.pid < $1.process.pid
        }
    }

    /// Every word has to land on the port, its name, the process, its PID, user or an address.
    func matching(_ query: String) -> [OpenPort] {
        let terms = query.split(whereSeparator: \.isWhitespace).map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: ":")).lowercased()
        }.filter { !$0.isEmpty }
        guard !terms.isEmpty else { return ports }
        return ports.filter { port in
            let fields = Self.searchFields(of: port)
            return terms.allSatisfy { term in fields.contains { $0.contains(term) } }
        }
    }

    private static func searchFields(of port: OpenPort) -> [String] {
        var fields = [String(port.port), port.process.name.lowercased(), String(port.process.pid)]
        if let name = port.name { fields.append(name.lowercased()) }
        if let user = port.process.user { fields.append(user.lowercased()) }
        fields.append(contentsOf: port.addresses.map { $0.lowercased() })
        return fields
    }

    /// The listeners on one port, for Kill Process Listening on Port.
    func processes(listeningOn port: Int) -> [ListeningProcess] {
        ports.filter { $0.port == port }.map(\.process)
    }
}
