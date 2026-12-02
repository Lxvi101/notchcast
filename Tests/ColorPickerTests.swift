import Foundation

@main
@MainActor
struct ColorPickerTests {
    static var failures = 0
    static var passes = 0

    static func expect(_ condition: Bool, _ message: String) {
        if condition {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func expect<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
        if actual == expected {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)\n  got  \(actual)\n  want \(expected)")
        }
    }

    static func near(_ lhs: ColorValue, _ rhs: ColorValue, within tolerance: Double) -> Bool {
        abs(lhs.red - rhs.red) <= tolerance && abs(lhs.green - rhs.green) <= tolerance
            && abs(lhs.blue - rhs.blue) <= tolerance && abs(lhs.alpha - rhs.alpha) <= tolerance
    }

    static func main() {
        formats()
        formatsRoundTrip()
        input()
        history()
        groups()
        names()
        dominantColors()
        export()
        palettePrompt()
        coding()
        print("\(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    /// The reference values are what CSS Color 4's own conversions give for #FF6363.
    static func formats() {
        let coral = ColorValue(red: 1, green: 99 / 255, blue: 99 / 255)
        let expected: [(ColorFormat, String)] = [
            (.hex, "#FF6363"), (.hexLowercase, "#ff6363"), (.hexNoPrefix, "FF6363"),
            (.rgb, "rgb(255 99 99)"), (.rgbPercent, "rgb(100% 38.8% 38.8%)"),
            (.rgba, "rgba(255, 99, 99, 1)"), (.rgbaPercent, "rgba(100%, 38.8%, 38.8%, 1)"),
            (.hsla, "hsla(0, 100%, 69.4%, 1)"), (.hsv, "hsv(0, 61.2%, 100%)"),
            (.lch, "lch(63.3% 68.82 28.64)"), (.displayP3, "color(display-p3 0.9283 0.4286 0.4096)")
        ]
        for (format, text) in expected {
            expect(format.string(for: coral), text, "\(format.title) spells #FF6363")
        }
        let translucent = ColorValue(red: 1, green: 99 / 255, blue: 99 / 255, alpha: 0.5)
        expect(ColorFormat.rgb.string(for: translucent), "rgb(255 99 99 / 0.5)", "CSS4 alpha")
        expect(ColorFormat.hexNoPrefix.string(for: translucent), "FF636380", "bare hex keeps alpha")
        expect(
            ColorFormat.hsv.string(for: translucent), "hsva(0, 61.2%, 100%, 0.5)",
            "HSV names its alpha")
        expect(
            ColorFormat.offered(for: translucent), ColorFormat.clipboardFormats,
            "the clipboard still offers only its own six notations")
        expect(ColorFormat(rawValue: "display-p3"), .displayP3, "the preference spells raw values")
    }

    /// Every notation Color Picker writes, Convert Color must read back as the same colour.
    static func formatsRoundTrip() {
        var checked = 0
        for red in stride(from: 0, through: 255, by: 51) {
            for green in stride(from: 0, through: 255, by: 37) {
                for blue in stride(from: 0, through: 255, by: 61) {
                    for alpha in [255.0, 128.0] {
                        let color = ColorValue(
                            red: Double(red) / 255, green: Double(green) / 255,
                            blue: Double(blue) / 255, alpha: alpha / 255)
                        for format in ColorFormat.allCases {
                            let text = format.string(for: color)
                            guard let back = ColorInput.parse(text, named: { _ in nil }) else {
                                expect(false, "\(text) parses back")
                                return
                            }
                            let dropsAlpha = format == .hex || format == .hsl
                            let target =
                                dropsAlpha
                                ? ColorValue(red: color.red, green: color.green, blue: color.blue)
                                : color
                            // Oklch states three decimals of chroma, too few to land on a channel.
                            let tolerance = format == .oklch ? 4.0 / 255 : 0.75 / 255
                            guard near(back, target, within: tolerance) else {
                                expect(false, "\(text) reads back as the colour it came from")
                                return
                            }
                            checked += 1
                        }
                    }
                }
            }
        }
        expect(checked > 1000, "the sweep covered every notation")
        let hsv = ColorValue(hue: 200, saturation: 0.4, value: 0.7)
        expect(
            near(ColorValue(hue: hsv.hsv.hue, saturation: hsv.hsv.saturation, value: hsv.hsv.value), hsv,
                within: 1e-9),
            "HSV round-trips")
    }

    static func input() {
        let named: (String) -> ColorValue? = {
            $0.lowercased() == "rebeccapurple" ? ColorValue.parse("#663399") : nil
        }
        let red = ColorValue(red: 1, green: 0, blue: 0)
        let cases: [(String, ColorValue?)] = [
            ("ff0000", red), ("  #FF0000; ", red), ("f00", red), ("FF000080", red.withAlpha(128)),
            ("rebeccapurple", ColorValue.parse("#663399")),
            ("color(display-p3 1 0 0)", red), ("color(srgb 1 0 0)", red),
            ("hwb(0 0% 0%)", red), ("hsv(0, 100%, 100%)", red), ("color(hsv 0 100 100)", red),
            ("hsb(0 100% 100% / 50%)", red.withAlpha(128)),
            ("lab(54.29 80.8 69.89)", red), ("lch(54.29% 106.84 40.85)", red),
            ("oklab(0.628 0.2249 0.1258)", red),
            ("nonsense", nil), ("", nil), ("rgb(1 2)", nil), ("color(rec2020 1 0 0)", nil),
            ("12345", nil)
        ]
        for (text, expected) in cases {
            let parsed = ColorInput.parse(text, named: named)
            if let expected {
                expect(parsed.map { near($0, expected, within: 1.5 / 255) } == true, "\(text) parses")
            } else {
                expect(parsed == nil, "\(text) is not a colour")
            }
        }
        expect(
            ColorInput.parse("color(display-p3 0 1 0)", named: { _ in nil })?.green, 1,
            "a P3 green past sRGB clamps to its edge rather than failing")
    }

    static func history() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let red = ColorValue(red: 1, green: 0, blue: 0)
        let blue = ColorValue(red: 0, green: 0, blue: 1)
        let green = ColorValue(red: 0, green: 1, blue: 0)
        var history = ColorHistory()
        let first = history.record(red, at: start)
        history.record(blue, at: start + 1)
        let again = history.record(red, at: start + 2)
        expect(history.items.map(\.color), [red, blue], "a repeat pick moves to the top, once")
        expect(again.id, first.id, "and keeps its identity")

        history.setTitle("  Brand  ", for: first.id)
        history.setFavorite(true, for: [first.id])
        history.record(green, at: start + 3)
        history.record(red, at: start + 4)
        expect(history.items.map(\.color), [green, red, blue], "a favourite keeps its place")
        expect(history.items[1].title, "Brand", "a repeat keeps its title, trimmed")
        expect(history.items[1].date, start + 4, "and takes the new date")

        history.setTitle("   ", for: first.id)
        expect(history.item(id: first.id)?.title, nil, "a blank title clears it")

        var capped = ColorHistory()
        let kept = capped.record(ColorValue(red: 0.5, green: 0.5, blue: 0.5), at: start, favorite: true)
        for index in 0..<(ColorHistory.cap + 20) {
            capped.record(
                ColorValue(red: Double(index % 256) / 255, green: Double(index / 256) / 255, blue: 0.3),
                at: start + Double(index + 1))
        }
        expect(capped.items.count, ColorHistory.cap, "plain history ages out at the cap")
        expect(capped.item(id: kept.id) != nil, "a favourite never ages out")
        expect(
            capped.items.first(where: { !$0.isKept })?.date, start + Double(ColorHistory.cap + 20),
            "the newest pick survives the trim")

        var grouped = ColorHistory()
        let a = grouped.record(red, at: start)
        let b = grouped.record(blue, at: start + 1)
        let c = grouped.record(green, at: start + 2)
        grouped.setGroup(" Work / Calendar ", for: [a.id, b.id])
        grouped.setFavorite(true, for: [c.id])
        expect(grouped.item(id: a.id)?.group, "Work/Calendar", "a group name is normalised")
        expect(
            grouped.sections().map(\.kind), [.favorites, .group("Work/Calendar")],
            "favourites lead, then groups, and an empty history section is left out")
        grouped.renameGroup("Work", to: "Office")
        expect(grouped.groups, ["Office/Calendar"], "renaming a parent moves its children")
        grouped.deleteGroup("Office")
        expect(grouped.groups, [], "deleting a parent ungroups its children")
        expect(grouped.items.count, 3, "and keeps the colours")
        grouped.setGroup("", for: [a.id])
        expect(grouped.item(id: a.id)?.group, nil, "an empty group name means no group")

        var ordered = ColorHistory()
        let x = ordered.record(red, at: start, favorite: true)
        let y = ordered.record(blue, at: start + 1, favorite: true)
        expect(ordered.favorites.map(\.id), [y.id, x.id], "favourites list newest first")
        expect(ordered.canMoveFavorite(y.id, up: true), false, "the first can't move up")
        ordered.moveFavorite(y.id, up: false)
        expect(ordered.favorites.map(\.id), [x.id, y.id], "moving down swaps with the next")
        ordered.remove([x.id])
        expect(ordered.items.map(\.id), [y.id], "remove drops only what it names")
    }

    static func groups() {
        expect(ColorGroups.normalize(" a / /b/ "), "a/b", "segments are trimmed, empties dropped")
        expect(ColorGroups.display("a/b"), "a / b", "a path reads with spaced slashes")
        expect(ColorGroups.contains("Work", "Workshop"), false, "a name prefix is not a parent")
        expect(ColorGroups.contains("Work", "Work/A"), true, "a nested group is inside")
        expect(
            ColorGroups.sorted(["b", "a/z", "a", "a/b", "a"]), ["a", "a/b", "a/z", "b"],
            "a parent sorts right before its children")
        expect(
            ColorGroups.isRenameTaken(["Work", "Work/A", "Home/A"], from: "Work", to: "Home"), true,
            "a rename onto an existing child collides")
        expect(
            ColorGroups.isRenameTaken(["Work", "Work/A", "Home"], from: "Work", to: "Office"), false,
            "a rename onto a free name does not")
    }

    static func names() {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Notchcast/Resources/ColorNames.tsv")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            expect(false, "the bundled name table reads")
            return
        }
        let clock = ContinuousClock()
        var table = ColorNameTable(tsv: "")
        let loading = clock.measure { table = ColorNameTable(tsv: text) }
        expect(table.entries.count > 1800, "every list loads")
        expect(loading < .milliseconds(200), "loading stays cheap enough for first use")
        expect(
            Set(table.entries.map(\.list)), Set(ColorNameTable.List.allCases),
            "every list is represented")

        let red = ColorValue(red: 1, green: 0, blue: 0)
        let nearest = table.nearest(to: red, limit: 5)
        expect(nearest.first?.entry.name.lowercased(), "red", "pure red is named red")
        expect(nearest.first?.distance ?? 1 < 1e-9, true, "at no distance")
        expect(
            Set(nearest.map { $0.entry.name.lowercased() }).count, nearest.count,
            "one row per name, though several lists spell it")
        expect(nearest.count, 5, "the limit holds")
        expect(table.color(named: "Alice Blue"), ColorValue.parse("#F0F8FF"), "names ignore case and spaces")
        expect(table.color(named: "Black Pearl"), nil, "only CSS and X11 names parse as colours")
        let ntc = table.nearest(to: ColorValue.parse("#0E2A30")!, limit: 1, in: .ntc)
        expect(ntc.first?.entry.list, .ntc, "a list filter keeps to its list")
        let timing = clock.measure { _ = table.nearest(to: red, limit: 30) }
        expect(timing < .milliseconds(50), "a lookup is fast enough to run per keystroke")
    }

    static func dominantColors() {
        func pixels(_ runs: [(UInt8, UInt8, UInt8, UInt8, Int)]) -> [UInt8] {
            runs.flatMap { run in
                (0..<run.4).flatMap { _ in [run.0, run.1, run.2, run.3] }
            }
        }
        let image = pixels([(250, 10, 10, 255, 700), (10, 10, 240, 255, 300), (0, 255, 0, 0, 500)])
        let swatches = DominantColors.extract(rgba: image)
        expect(swatches.count, 2, "two colours, the transparent green ignored")
        expect(
            swatches.first.map {
                near($0.color, ColorValue(red: 250 / 255, green: 10 / 255, blue: 10 / 255), within: 1 / 255)
            }
                == true,
            "the most common colour leads, at its exact mean")
        expect(abs((swatches.first?.share ?? 0) - 0.7) < 1e-9, "its share counts opaque pixels only")

        let shades = pixels([(200, 40, 40, 255, 500), (203, 42, 41, 255, 500), (30, 30, 30, 255, 100)])
        let merged = DominantColors.extract(rgba: shades)
        expect(merged.count, 2, "near-identical shades merge into one swatch")
        expect(DominantColors.extract(rgba: []).isEmpty, "an empty image has no colours")
        expect(DominantColors.extract(rgba: [1, 2, 3]).isEmpty, "a partial pixel is ignored")

        var noisy: [UInt8] = []
        var seed: UInt64 = 42
        for _ in 0..<40_000 {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            noisy += [UInt8(truncatingIfNeeded: seed >> 33), UInt8(truncatingIfNeeded: seed >> 41),
                UInt8(truncatingIfNeeded: seed >> 49), 255]
        }
        let clock = ContinuousClock()
        var limited: [DominantColors.Swatch] = []
        let elapsed = clock.measure { limited = DominantColors.extract(rgba: noisy, limit: 8) }
        expect(limited.count <= 8, "the limit holds on a noisy image")
        expect(abs(limited.reduce(0) { $0 + $1.share } - 1) < 0.5, "shares stay fractions of the whole")
        expect(elapsed < .seconds(2), "a downsampled image extracts quickly even unoptimised")
    }

    static func export() {
        let colors = [ColorValue(red: 1, green: 0, blue: 0), ColorValue(red: 0, green: 0, blue: 1)]
        expect(
            ColorExport.list.text(for: colors, spelledAs: ColorFormat.hex.string(for:)),
            "#FF0000;#0000FF", "a list joins with ;")
        expect(
            ColorExport.json.text(for: colors, spelledAs: ColorFormat.hex.string(for:)),
            "{\n  \"colors\": [\n    \"#FF0000\",\n    \"#0000FF\"\n  ]\n}", "JSON is pretty")
        expect(
            ColorExport.cssVariables.text(for: colors, spelledAs: ColorFormat.hex.string(for:)),
            ":root {\n  --color-1: #FF0000;\n  --color-2: #0000FF;\n}", "variables number from 1")
        expect(
            ColorExport.cssClasses.text(for: colors, spelledAs: ColorFormat.rgb.string(for:)),
            ".color-1 {\n  color: rgb(255 0 0);\n}\n\n.color-2 {\n  color: rgb(0 0 255);\n}",
            "classes use the chosen format")
    }

    static func palettePrompt() {
        let reply = "Sure! [\"#FF0000\", \"00ff00\", \"#ff0000\", \"bogus\"] enjoy"
        expect(
            ColorPalettePrompt.colors(in: reply).map { ColorFormat.hex.string(for: $0) },
            ["#FF0000", "#00FF00"], "the JSON array is read, duplicates and junk dropped")
        expect(
            ColorPalettePrompt.colors(in: "Try #112233 and #445566.").count, 2,
            "loose hex tokens are a fallback")
        expect(ColorPalettePrompt.colors(in: "[]").isEmpty, "an empty answer is no colours")
    }

    static func coding() {
        let saved = SavedColor(
            color: ColorValue(red: 1, green: 0.5, blue: 0, alpha: 0.5), date: Date(timeIntervalSince1970: 7),
            title: "Sunset", isFavorite: true, group: "Brand")
        guard let data = try? JSONEncoder().encode([saved]),
            let back = try? JSONDecoder().decode([SavedColor].self, from: data)
        else {
            expect(false, "a saved colour encodes and decodes")
            return
        }
        expect(back.first?.key, saved.key, "the colour survives as eight hex digits")
        expect(back.first?.title, "Sunset", "the title survives")
        expect(back.first?.group, "Brand", "the group survives")
    }
}

extension ColorValue {
    fileprivate func withAlpha(_ alpha: Double) -> ColorValue {
        ColorValue(red: red, green: green, blue: blue, alpha: alpha / 255)
    }
}
