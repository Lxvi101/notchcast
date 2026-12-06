import Foundation

@main
struct MacTubeTests {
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

        // MARK: Links

        check("an https link is accepted", MacTubeURLPolicy.link(in: " https://youtu.be/abc \n") != nil)
        check("angle brackets from a mail are stripped", MacTubeURLPolicy.link(in: "<https://a.com/v>") != nil)
        check("a link with credentials is refused", MacTubeURLPolicy.link(in: "https://me:pw@a.com/v") == nil)
        check("a file URL is refused", MacTubeURLPolicy.link(in: "file:///etc/passwd") == nil)
        check("plain words are refused", MacTubeURLPolicy.link(in: "cat videos") == nil)
        check("two links in one string are refused", MacTubeURLPolicy.link(in: "https://a.com https://b.com") == nil)
        check("a host without a dot is refused", MacTubeURLPolicy.link(in: "http://localhost/x") == nil)

        // MARK: Metadata

        let requested = URL(string: "https://www.youtube.com/watch?v=abc")!
        let single = Data(
            """
            {"id":"abc","title":"Teaser","uploader":"Blender Studio","duration":81.5,
             "webpage_url":"https://www.youtube.com/watch?v=abc","thumbnail":"https://i.ytimg.com/x.webp"}
            """.utf8)
        let video = try? MacTubeLink.parse(single, requested: requested)
        check("a single video is not a playlist", video?.isPlaylist == false)
        check("its title is read", video?.videos.first?.title == "Teaser")
        check("its length reads as minutes", video?.videos.first?.durationText == "1:22")
        check("a lone video has no playlist index", video?.videos.first?.playlistIndex == nil)

        let playlist = Data(
            """
            {"_type":"playlist","title":"Open Movies","entries":[
              {"id":"one","title":"Charge","url":"https://www.youtube.com/watch?v=one","channel":"Blender"},
              {"id":"two","title":"Coffee Run","url":"two","ie_key":"Youtube","duration":3725},
              {"title":"no id"},
              {"id":"three","url":"three","ie_key":"Vimeo"}]}
            """.utf8)
        let list = try? MacTubeLink.parse(playlist, requested: requested)
        check("a playlist keeps its title", list?.playlistTitle == "Open Movies")
        check("an entry without an id is skipped", list?.videos.count == 3)
        check("the channel stands in for a missing uploader", list?.videos.first?.uploader == "Blender")
        check(
            "a bare YouTube id expands to its watch page",
            list?.videos[1].pageURL == "https://www.youtube.com/watch?v=two")
        check("an hour-long entry shows hours", list?.videos[1].durationText == "1:02:05")
        check("an unknown site's bare id falls back to the link", list?.videos[2].pageURL == requested.absoluteString)
        check("entries are numbered from one", list?.videos.map(\.playlistIndex) == [1, 2, 4])
        check("an untitled entry is named", list?.videos[2].title == "Untitled video")
        check(
            "garbage is unreadable",
            (try? MacTubeLink.parse(Data("nope".utf8), requested: requested)) == nil)

        // MARK: Arguments

        check("best merges the best streams", MacTubeArguments.formatSelector(.best, merges: true) == "bv*+ba/b")
        check(
            "a ceiling never falls back above itself",
            MacTubeArguments.formatSelector(.hd, merges: true) == "bv*[height<=720]+ba/b[height<=720]")
        check(
            "without ffmpeg only single files qualify",
            MacTubeArguments.formatSelector(.fullHD, merges: false) == "b[height<=1080]")
        check("a playlist name cannot climb out", MacTubeArguments.safeFolderName("../My: Mix/2026") == "_My_ Mix_2026")
        check("a name of dots becomes Playlist", MacTubeArguments.safeFolderName("...") == "Playlist")

        let entry = MacTubeVideo(
            id: "two", title: "Coffee Run", uploader: "", duration: nil,
            pageURL: "https://www.youtube.com/watch?v=two", playlistTitle: "Open/Movies", playlistIndex: 7)
        check(
            "a playlist item lands in its own numbered folder",
            MacTubeArguments.outputTemplate(folder: "/tmp/out", video: entry)
                == "/tmp/out/Open_Movies/007 - %(title)s [%(id)s].%(ext)s")

        var environment = MacTubeArguments.Environment(
            outputFolder: "/tmp/out", embedsMetadata: true, embedsThumbnail: true, removesSponsors: true,
            ffmpegPath: "/opt/homebrew/bin/ffmpeg", jsRuntime: "node:/opt/homebrew/bin/node")
        let videoRequest = MacTubeRequest(kind: .video, quality: .fullHD, audioFormat: .mp3, usesChromeSignIn: true)
        let videoArguments = MacTubeArguments.download(entry, request: videoRequest, environment: environment)
        check("the link always comes after --", videoArguments.suffix(2) == ["--", entry.pageURL])
        check("one item, never the playlist around it", videoArguments.contains("--no-playlist"))
        check("video merges into mp4", videoArguments.contains("--merge-output-format"))
        check("ffmpeg is named for yt-dlp", videoArguments.contains("/opt/homebrew/bin/ffmpeg"))
        check("the runtime is passed on", videoArguments.contains("node:/opt/homebrew/bin/node"))
        check("Chrome sign-in is requested", videoArguments.contains("--cookies-from-browser"))
        check("SponsorBlock segments are cut", videoArguments.contains("--sponsorblock-remove"))
        check("progress is printed for the parser", videoArguments.contains(MacTubeOutputParser.progressTemplate))
        check(
            "a new download replaces a file already there instead of skipping it",
            videoArguments.contains("--force-overwrites") && !videoArguments.contains("--continue"))
        let retryArguments = MacTubeArguments.download(
            entry, request: videoRequest, environment: environment, resumesPartialFile: true)
        check(
            "a retry continues the partial file",
            retryArguments.contains("--continue") && !retryArguments.contains("--force-overwrites"))

        let audioRequest = MacTubeRequest(kind: .audio, quality: .best, audioFormat: .original, usesChromeSignIn: false)
        let audioArguments = MacTubeArguments.download(entry, request: audioRequest, environment: environment)
        check("original audio extracts as best", audioArguments.contains("best") && audioArguments.contains("-x"))
        check("no sign-in unless asked", !audioArguments.contains("--cookies-from-browser"))

        environment.ffmpegPath = nil
        let bare = MacTubeArguments.download(entry, request: videoRequest, environment: environment)
        check("without ffmpeg nothing is merged", !bare.contains("--merge-output-format"))
        check("without ffmpeg nothing is embedded", !bare.contains("--embed-thumbnail"))
        check("without ffmpeg no segment is cut", !bare.contains("--sponsorblock-remove"))
        let bareAudio = MacTubeArguments.download(entry, request: audioRequest, environment: environment)
        check("without ffmpeg audio downloads as is", !bareAudio.contains("-x") && bareAudio.contains("ba[ext=m4a]/ba/b"))

        let lookup = MacTubeArguments.metadata(url: requested, usesChromeSignIn: false, jsRuntime: nil)
        check("a lookup reads the flat playlist", lookup.prefix(2) == ["--dump-single-json", "--flat-playlist"])
        check("a lookup ends on its link", lookup.last == requested.absoluteString)

        // MARK: Progress

        var parser = MacTubeOutputParser()
        _ = parser.consume("[info] abc: Downloading 1 format(s): 397+251-15")
        _ = parser.consume("[download] Destination: out/x.f397.mp4")
        check(
            "the first of two streams fills the first half",
            parser.consume("NCMT| 50.0%|  2.14MiB/s|00:01") == .downloading(fraction: 0.25, speed: "2.14MiB/s", eta: "00:01"))
        _ = parser.consume("[download] Destination: out/x.f251.webm")
        check(
            "the second stream continues from halfway",
            parser.consume("NCMT|  0.0%|Unknown B/s|NA") == .downloading(fraction: 0.5, speed: nil, eta: nil))
        check(
            "the second stream finishing completes it",
            parser.consume("NCMT|100.0%|8.19MiB/s|00:00") == .downloading(fraction: 1, speed: "8.19MiB/s", eta: "00:00"))
        check("merging is processing", parser.consume("[Merger] Merging formats into \"x.mp4\"") == .processing)
        check(
            "the moved file is the result",
            parser.consume("NCMT_DONE|/tmp/out/x [abc].mp4") == .finished(path: "/tmp/out/x [abc].mp4"))
        check("chatter changes nothing", parser.consume("[youtube] abc: Downloading webpage") == nil)

        var restarting = MacTubeOutputParser()
        _ = restarting.consume("NCMT| 80.0%|1MiB/s|00:02")
        check(
            "an unannounced second stream never runs the bar backwards",
            restarting.consume("NCMT|  5.0%|1MiB/s|00:09") == .downloading(fraction: 0.8, speed: "1MiB/s", eta: "00:09"))

        // MARK: Failures

        check(
            "yt-dlp's machinery is dropped from the cause",
            MacTubeFailure.lastError(in: "WARNING: x\nERROR: [youtube] abc: Video unavailable\n") == "Video unavailable")
        check("the last line stands in when nothing says ERROR", MacTubeFailure.lastError(in: "a\n\nlast\n") == "last")
        check(
            "an age gate asks for sign-in",
            MacTubeFailure.classify("ERROR: [youtube] a: Sign in to confirm your age", usedChromeSignIn: false).kind
                == .signInRequired)
        check(
            "DRM is its own failure",
            MacTubeFailure.classify("ERROR: This video is DRM protected", usedChromeSignIn: true).kind == .drmProtected)
        check(
            "a missing format is its own failure",
            MacTubeFailure.classify("ERROR: Requested format is not available", usedChromeSignIn: false).kind
                == .noCompatibleFormat)
        check(
            "signed in already, it does not ask for Chrome again",
            MacTubeFailure.classify("Login required", usedChromeSignIn: true).message.contains("Play it in Chrome"))
        check("DRM is not retried", !MacTubeFailure.classify("widevine", usedChromeSignIn: false).isRetryable)
        check(
            "anything else keeps yt-dlp's words",
            MacTubeFailure.classify("ERROR: [generic] x: Unable to download webpage", usedChromeSignIn: false).message
                == "Unable to download webpage")

        // MARK: Queue

        func job(_ id: String, _ status: MacTubeJob.Status, kind: MacTubeMediaKind = .video) -> MacTubeJob {
            let video = MacTubeVideo(
                id: id, title: id, uploader: "", duration: nil, pageURL: "https://a.com/" + id)
            var request = videoRequest
            request.kind = kind
            return MacTubeJob(id: UUID(), video: video, request: request, status: status)
        }
        let queue = [job("a", .downloading), job("b", .paused), job("c", .queued), job("d", .queued)]
        check(
            "a paused download frees its slot",
            MacTubeQueuePolicy.jobsToStart(queue, concurrency: 2) == [queue[2].id])
        check("concurrency is capped at four", MacTubeQueuePolicy.jobsToStart(queue, concurrency: 9).count == 2)
        check("concurrency is at least one", MacTubeQueuePolicy.jobsToStart(queue, concurrency: 0).isEmpty)

        let candidates = ["a", "e", "f", "e", "g"].map {
            MacTubeVideo(id: $0, title: $0, uploader: "", duration: nil, pageURL: "https://a.com/" + $0)
        }
        let saved = MacTubeHistoryItem(
            id: UUID(), video: candidates[1], request: videoRequest, outputPath: "/kept", completedAt: .now)
        let gone = MacTubeHistoryItem(
            id: UUID(), video: candidates[2], request: videoRequest, outputPath: "/gone", completedAt: .now)
        let fresh = MacTubeQueuePolicy.fresh(candidates, kind: .video, jobs: queue)
        check("only what is already queued or running is left out", fresh.fresh.map(\.id) == ["e", "f", "g"])
        check("the left-out count includes repeats in one request", fresh.alreadyQueued == 2)
        let done = [job("a", .completed), job("b", .failed), job("c", .cancelled)]
        check(
            "finished, failed or cancelled jobs do not block a new download",
            MacTubeQueuePolicy.fresh(candidates, kind: .video, jobs: done).fresh.map(\.id) == ["a", "e", "f", "g"])
        let asAudio = MacTubeQueuePolicy.fresh(candidates, kind: .audio, jobs: queue)
        check("the other kind of the same item is not a duplicate", asAudio.fresh.map(\.id) == ["a", "e", "f", "g"])
        let twice = [3, 9].map {
            MacTubeVideo(
                id: "x", title: "x", uploader: "", duration: nil, pageURL: "https://a.com/x",
                playlistTitle: "Mix", playlistIndex: $0)
        }
        check(
            "the same video twice in a playlist saves both files",
            MacTubeQueuePolicy.fresh(twice, kind: .video, jobs: []).fresh.count == 2)

        var failed = job("h", .failed)
        failed.failure = MacTubeFailure(kind: .signInRequired, message: "")
        check("a sign-in failure retries through Chrome", MacTubeQueuePolicy.retried(failed).request.usesChromeSignIn)
        failed.failure = MacTubeFailure(kind: .noCompatibleFormat, message: "")
        let relaxed = MacTubeQueuePolicy.retried(failed)
        check("a format failure retries at the best quality", relaxed.request.quality == .best)
        check("a retry is queued again", relaxed.status == .queued && relaxed.failure == nil)
        check("a retry continues its partial file", relaxed.resumesPartialFile == true)
        check("a new job starts over", job("n", .queued).resumesPartialFile == nil)

        let older = MacTubeHistoryItem(
            id: UUID(), video: candidates[0], request: videoRequest, outputPath: "/kept",
            completedAt: .distantPast)
        let recorded = MacTubeQueuePolicy.recording(saved, in: [older, gone])
        check("the same file is recorded once, newest first", recorded.map(\.outputPath) == ["/kept", "/gone"])

        let recovered = MacTubeQueuePolicy.recovered([
            job("i", .downloading), job("j", .completed), job("k", .cancelled)
        ])
        check("finished jobs do not come back", recovered.count == 2)
        check("an unfinished job comes back interrupted", recovered.first?.failure == .interrupted)
        check("an interrupted job can be retried", recovered.first?.canRetry == true)

        // MARK: Ranges

        check(
            "ranges and singles combine",
            MacTubeSelection.indices(fromRanges: "1-3, 5", count: 10) == IndexSet([0, 1, 2, 4]))
        check(
            "spaced dashes still read as a range",
            MacTubeSelection.indices(fromRanges: "2 – 4", count: 10) == IndexSet([1, 2, 3]))
        check("a backwards range reads forwards", MacTubeSelection.indices(fromRanges: "3-1", count: 10) == IndexSet([0, 1, 2]))
        check("a range past the end stops at it", MacTubeSelection.indices(fromRanges: "8-20", count: 10) == IndexSet([7, 8, 9]))
        check("a title is not a range", MacTubeSelection.indices(fromRanges: "coffee run", count: 10) == nil)
        check("a number in a title is not a range", MacTubeSelection.indices(fromRanges: "1 coffee", count: 10) == nil)
        check("zero is no item", MacTubeSelection.indices(fromRanges: "0", count: 10) == nil)
        check("only past the end selects nothing", MacTubeSelection.indices(fromRanges: "11", count: 10) == nil)

        // MARK: Tools

        let found = MacTubeToolPolicy.candidates(
            named: "yt-dlp", custom: "~/bin/yt-dlp", path: "/usr/bin:/opt/homebrew/bin",
            managed: "/support/yt-dlp")
        check("a chosen path is tried first", found.first == NSString("~/bin/yt-dlp").expandingTildeInPath)
        check("Homebrew is searched before PATH", found[1] == "/opt/homebrew/bin/yt-dlp")
        check("PATH folders already searched are not repeated", found.filter { $0 == "/opt/homebrew/bin/yt-dlp" }.count == 1)
        check("Notchcast's own copy is the last resort", found.last == "/support/yt-dlp")
        check(
            "the first executable candidate wins",
            MacTubeToolPolicy.resolve(
                named: "ffmpeg", custom: nil, path: nil, managed: nil,
                isExecutable: { $0 == "/usr/local/bin/ffmpeg" }) == "/usr/local/bin/ffmpeg")
        check(
            "the child's PATH leads with Homebrew",
            MacTubeToolPolicy.searchPath(inherited: "/usr/bin:/opt/homebrew/bin").hasPrefix("/opt/homebrew/bin:"))
        check(
            "a runtime is named for yt-dlp",
            MacTubeToolPolicy.runtimeArgument(path: "/opt/homebrew/bin/node") == "node:/opt/homebrew/bin/node")
        check("an unknown runtime is not passed", MacTubeToolPolicy.runtimeArgument(path: "/usr/bin/python3") == nil)

        let sums = """
            43fc87fc581f64b48c366ce20b9cacb9c2949cc1ac4b9eca56fe25ac52dbb63b  yt-dlp_macos.zip
            57654854886D0398A798895AADF5173E2749FBB5E249B9F3728022AB376E11FB  yt-dlp_macos
            """
        check(
            "the asset's own line is its checksum, lower-cased",
            MacTubeToolPolicy.checksum(for: "yt-dlp_macos", in: sums)
                == "57654854886d0398a798895aadf5173e2749fbb5e249b9f3728022ab376e11fb")
        check("a missing asset has no checksum", MacTubeToolPolicy.checksum(for: "yt-dlp", in: sums) == nil)
        check("a malformed checksum is refused", MacTubeToolPolicy.checksum(for: "x", in: "zz  x") == nil)

        let now = Date(timeIntervalSince1970: 1_000_000)
        check("never checked is due", MacTubeToolPolicy.isUpdateDue(lastCheck: nil, now: now))
        check("an hour ago is not due", !MacTubeToolPolicy.isUpdateDue(lastCheck: now - 3600, now: now))
        check("a day ago is due", MacTubeToolPolicy.isUpdateDue(lastCheck: now - 86_400, now: now))
        check("a check from the future is due", MacTubeToolPolicy.isUpdateDue(lastCheck: now + 60, now: now))
        check(
            "ffmpeg's banner gives its version",
            MacTubeToolPolicy.ffmpegVersion(fromBanner: "ffmpeg version 9.0.2 Copyright (c) 2000-2026") == "9.0.2")

        // MARK: Library

        var library = MacTubeLibrary()
        library.jobs = queue + [relaxed]
        library.history = [saved]
        library.lastToolUpdateCheck = now
        let roundTrip = (try? library.encoded()).map { MacTubeLibrary.decode($0) }
        check("the library survives a round trip", roundTrip == library)
        let olderLibrary = #"{"jobs":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","video":{"id":"a","title":"a","uploader":"","pageURL":"https://a.com/a"},"request":{"kind":"video","quality":"best","audioFormat":"mp3","usesChromeSignIn":false},"status":"failed","fraction":0}],"history":[]}"#
        check(
            "a library saved before retries were marked still reads",
            MacTubeLibrary.decode(Data(olderLibrary.utf8)).jobs.first?.resumesPartialFile == nil
                && MacTubeLibrary.decode(Data(olderLibrary.utf8)).jobs.count == 1)
        check("a damaged file starts empty", MacTubeLibrary.decode(Data("{".utf8)) == MacTubeLibrary())

        print(failures == 0 ? "All downloader tests passed." : "\(failures) downloader test(s) failed.")
        if failures > 0 { exit(1) }
    }
}
