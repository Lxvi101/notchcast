import Foundation

/// What Convert Color reads: the clipboard's notations, plus bare hex, names, Lab and P3.
enum ColorInput {
    static func parse(_ text: String, named: (String) -> ColorValue?) -> ColorValue? {
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ";")))
        guard !token.isEmpty, token.utf8.count <= 128 else { return nil }
        if let color = ColorValue.parse(token) { return color }
        if isBareHex(token), let color = ColorValue.parse("#" + token) { return color }
        if let color = parseFunctional(token) { return color }
        return named(token)
    }

    private static func isBareHex(_ token: String) -> Bool {
        [3, 4, 6, 8].contains(token.count) && token.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    private static func parseFunctional(_ token: String) -> ColorValue? {
        guard let open = token.firstIndex(of: "("), token.hasSuffix(")") else { return nil }
        let function = token[..<open].lowercased().trimmingCharacters(in: .whitespaces)
        let body = String(token[token.index(after: open)..<token.index(before: token.endIndex)])
        if function == "color" { return parseColorFunction(body) }
        guard let (values, alpha) = arguments(body), values.count == 3 else { return nil }
        switch function {
        case "lab":
            guard let l = number(values[0], percentOf: 100), let a = number(values[1], percentOf: 125),
                let b = number(values[2], percentOf: 125)
            else { return nil }
            return ColorValue(labLightness: l, a: a, b: b, alpha: alpha)
        case "lch":
            guard let l = number(values[0], percentOf: 100), let c = number(values[1], percentOf: 150),
                let h = angle(values[2])
            else { return nil }
            let radians = h * .pi / 180
            return ColorValue(labLightness: l, a: c * cos(radians), b: c * sin(radians), alpha: alpha)
        case "oklab":
            guard let l = number(values[0], percentOf: 1), let a = number(values[1], percentOf: 0.4),
                let b = number(values[2], percentOf: 0.4)
            else { return nil }
            let hue = atan2(b, a) * 180 / .pi
            return ColorValue(
                lightness: l, chroma: (a * a + b * b).squareRoot(), hue: hue, alpha: alpha)
        case "hsv", "hsva", "hsb":
            guard let h = angle(values[0]), let s = number(values[1], percentOf: 1, bare: 100),
                let v = number(values[2], percentOf: 1, bare: 100)
            else { return nil }
            return ColorValue(hue: h, saturation: s, value: v, alpha: alpha)
        case "hwb":
            guard let h = angle(values[0]), let w = number(values[1], percentOf: 1, bare: 100),
                let b = number(values[2], percentOf: 1, bare: 100)
            else { return nil }
            return hwb(hue: h, whiteness: w, blackness: b, alpha: alpha)
        default:
            return nil
        }
    }

    /// `color(display-p3 …)`, `color(srgb …)` and the `color(hsv …)` a design tool writes.
    private static func parseColorFunction(_ body: String) -> ColorValue? {
        let trimmed = body.trimmingCharacters(in: .whitespaces)
        guard let space = trimmed.firstIndex(where: \.isWhitespace) else { return nil }
        let name = trimmed[..<space].lowercased()
        guard let (values, alpha) = arguments(String(trimmed[space...])), values.count == 3 else {
            return nil
        }
        switch name {
        case "display-p3", "srgb":
            let channels = values.compactMap { number($0, percentOf: 1) }
            guard channels.count == 3 else { return nil }
            return name == "srgb"
                ? ColorValue(red: channels[0], green: channels[1], blue: channels[2], alpha: alpha)
                : ColorValue(
                    displayP3: channels[0], green: channels[1], blue: channels[2], alpha: alpha)
        case "hsv":
            guard let h = angle(values[0]), let s = number(values[1], percentOf: 1, bare: 100),
                let v = number(values[2], percentOf: 1, bare: 100)
            else { return nil }
            return ColorValue(hue: h, saturation: s, value: v, alpha: alpha)
        default:
            return nil
        }
    }

    private static func hwb(
        hue: Double, whiteness: Double, blackness: Double, alpha: Double
    ) -> ColorValue {
        let sum = whiteness + blackness
        // Past 100% combined, CSS scales both back so the colour is the grey they meet at.
        let white = sum > 1 ? whiteness / sum : whiteness
        let black = sum > 1 ? blackness / sum : blackness
        let value = 1 - black
        return ColorValue(
            hue: hue, saturation: value > 0 ? 1 - white / value : 0, value: value, alpha: alpha)
    }

    /// Three values and an optional alpha, in the comma form or the CSS4 space-and-slash one.
    private static func arguments(_ body: String) -> ([String], Double)? {
        let sides = body.split(separator: "/", omittingEmptySubsequences: false)
        guard sides.count <= 2 else { return nil }
        let separators = CharacterSet.whitespaces.union(.init(charactersIn: ","))
        var values = sides[0].components(separatedBy: separators).filter { !$0.isEmpty }
        var alphaText = sides.count == 2 ? sides[1].trimmingCharacters(in: .whitespaces) : nil
        if alphaText == nil, values.count == 4 { alphaText = values.removeLast() }
        guard values.count == 3 else { return nil }
        guard let alphaText else { return (values, 1) }
        guard let alpha = number(alphaText, percentOf: 1) else { return nil }
        return (values, alpha)
    }

    /// A plain number, or a percentage of `percentOf`; `bare` divides a unitless one.
    private static func number(_ text: String, percentOf whole: Double, bare: Double = 1) -> Double? {
        guard text.allSatisfy({ $0.isASCII && ($0.isNumber || ".-+%e".contains($0)) }) else {
            return nil
        }
        if text.hasSuffix("%") {
            return Double(text.dropLast()).flatMap { $0.isFinite ? $0 / 100 * whole : nil }
        }
        return Double(text).flatMap { $0.isFinite ? $0 / bare : nil }
    }

    private static func angle(_ text: String) -> Double? {
        let lowered = text.lowercased()
        let digits = lowered.hasSuffix("deg") ? String(lowered.dropLast(3)) : lowered
        guard let degrees = number(digits, percentOf: 360) else { return nil }
        let wrapped = degrees.truncatingRemainder(dividingBy: 360)
        return wrapped < 0 ? wrapped + 360 : wrapped
    }
}
