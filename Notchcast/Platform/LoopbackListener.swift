import Foundation
import Network

enum LoopbackListener {
    private enum Event: Sendable {
        case ready(UInt16)
        case connection(NWConnection)
    }

    @MainActor
    static func run(
        port: NWEndpoint.Port,
        onReady: (UInt16) -> Void,
        receive: @escaping @MainActor @Sendable (NWConnection) async -> Void
    ) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        let listener = try NWListener(using: parameters)
        listener.newConnectionLimit = 16
        defer { listener.cancel() }

        let events = AsyncThrowingStream<Event, Error> { continuation in
            listener.stateUpdateHandler = { [weak listener] state in
                switch state {
                case .ready:
                    if let port = listener?.port {
                        continuation.yield(.ready(port.rawValue))
                    } else {
                        continuation.finish(throwing: URLError(.cannotConnectToHost))
                    }
                case .waiting(let error), .failed(let error):
                    continuation.finish(throwing: error)
                case .cancelled:
                    continuation.finish()
                default:
                    break
                }
            }
            listener.newConnectionHandler = { connection in
                if case .terminated = continuation.yield(.connection(connection)) {
                    connection.cancel()
                }
            }
            listener.start(queue: .main)
        }

        try await withThrowingTaskGroup(of: Void.self) { group in
            defer { group.cancelAll() }
            for try await event in events {
                switch event {
                case .ready(let port):
                    onReady(port)
                case .connection(let connection):
                    group.addTask {
                        await handle(connection, listener: listener, receive: receive)
                    }
                }
            }
        }
    }

    @MainActor
    private static func handle(
        _ connection: NWConnection, listener: NWListener,
        receive: @MainActor @Sendable (NWConnection) async -> Void
    ) async {
        connection.start(queue: .main)
        defer {
            connection.cancel()
            listener.newConnectionLimit += 1
        }
        await receive(connection)
    }
}

extension NWConnection {
    func readHTTP(maximumLength: Int) async throws -> (content: Data, endOfStream: Bool) {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                receive(minimumIncompleteLength: 1, maximumLength: maximumLength) { data, _, done, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: (data ?? Data(), done))
                    }
                }
            }
        } onCancel: {
            cancel()
        }
    }

    func sendHTTP(_ data: Data) async throws {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                send(content: data, contentContext: .finalMessage, completion: .contentProcessed { error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                })
            }
        } onCancel: {
            cancel()
        }
    }
}
