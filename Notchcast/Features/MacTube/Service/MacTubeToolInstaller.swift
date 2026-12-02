import CryptoKit
import Foundation

/// Installs yt-dlp's official standalone macOS build into Notchcast's own folder, and updates it.
enum MacTubeToolInstaller {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    private static let latestRelease = URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!
    private static let downloads = "https://github.com/yt-dlp/yt-dlp/releases/download/"

    /// Private and ephemeral, so the 37 MB binary never lands in a shared URL cache.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 60
        return URLSession(configuration: configuration)
    }()

    /// Downloads the latest release, checks it against the release's `SHA2-256SUMS`, then installs.
    @concurrent static func install(into directory: URL) async throws -> String {
        let tag = try await latestTag()
        let base = downloads + tag + "/"
        guard let assetURL = URL(string: base + MacTubeToolPolicy.releaseAsset),
            let sumsURL = URL(string: base + MacTubeToolPolicy.checksumsAsset)
        else { throw Failure(errorDescription: String(localized: "yt-dlp’s release could not be found.")) }

        let (sums, sumsResponse) = try await session.data(from: sumsURL)
        try requireSuccess(sumsResponse)
        guard
            let expected = MacTubeToolPolicy.checksum(
                for: MacTubeToolPolicy.releaseAsset, in: String(bytes: sums, encoding: .utf8) ?? "")
        else { throw Failure(errorDescription: String(localized: "yt-dlp’s release has no checksum.")) }

        let (download, response) = try await session.download(from: assetURL)
        defer { try? FileManager.default.removeItem(at: download) }
        try requireSuccess(response)
        guard try sha256(of: download) == expected else {
            throw Failure(
                errorDescription: String(
                    localized: "The downloaded yt-dlp didn’t match its published checksum, so it wasn’t installed."))
        }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = MacTubeToolScanner.managedExecutable(in: directory)
        let staged = directory.appending(path: ".yt-dlp-\(UUID().uuidString)", directoryHint: .notDirectory)
        try fileManager.moveItem(at: download, to: staged)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staged.path)
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: staged)
        } else {
            try fileManager.moveItem(at: staged, to: destination)
        }
        guard
            let result = await MacTubeProcess.run(
                executable: destination.path, arguments: ["--version"],
                environment: MacTubeToolScanner.environment()),
            result.succeeded
        else { throw Failure(errorDescription: String(localized: "The installed yt-dlp doesn’t run on this Mac.")) }
        return result.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// yt-dlp's own updater, which checks the release's signature and replaces the file in place.
    @concurrent static func update(executable: String) async throws {
        guard
            let result = await MacTubeProcess.run(
                executable: executable, arguments: ["--update"], environment: MacTubeToolScanner.environment())
        else { throw Failure(errorDescription: String(localized: "yt-dlp couldn’t be started.")) }
        guard result.succeeded else {
            throw Failure(errorDescription: MacTubeFailure.lastError(in: result.errors + "\n" + result.output))
        }
    }

    private static func latestTag() async throws -> String {
        var request = URLRequest(url: latestRelease)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        try requireSuccess(response)
        guard let release = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let tag = release["tag_name"] as? String,
            !tag.isEmpty, tag.allSatisfy({ $0.isNumber || $0 == "." })
        else { throw Failure(errorDescription: String(localized: "yt-dlp’s release could not be found.")) }
        return tag
    }

    private static func requireSuccess(_ response: URLResponse) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            throw Failure(errorDescription: String(localized: "GitHub didn’t answer the download. Try again later."))
        }
    }

    private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
