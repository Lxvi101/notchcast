import Foundation

extension ColorValue {
    /// Oklab is defined on light, not on the gamma-encoded numbers a hex triplet carries.
    static func linear(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    var linearComponents: (r: Double, g: Double, b: Double) {
        (Self.linear(red), Self.linear(green), Self.linear(blue))
    }

    /// Oklab: the same idea as Lab, fitted so equal steps look equal. `l` is 0…1.
    var oklab: (l: Double, a: Double, b: Double) {
        let (r, g, b) = linearComponents
        let long = Self.cubeRoot(0.4122215 * r + 0.5363325 * g + 0.0514460 * b)
        let medium = Self.cubeRoot(0.2119035 * r + 0.6806995 * g + 0.1073970 * b)
        let short = Self.cubeRoot(0.0883025 * r + 0.2817188 * g + 0.6299787 * b)
        return (
            0.2104543 * long + 0.7936178 * medium - 0.0040720 * short,
            1.9779985 * long - 2.4285922 * medium + 0.4505937 * short,
            0.0259040 * long + 0.7827718 * medium - 0.8086758 * short
        )
    }

    var oklch: (l: Double, c: Double, h: Double) {
        let oklab = oklab
        return (
            oklab.l, (oklab.a * oklab.a + oklab.b * oklab.b).squareRoot(),
            Self.hueDegrees(oklab.a, oklab.b)
        )
    }

    /// `pow` is undefined for a negative base at a fractional exponent, and a channel can be one.
    private static func cubeRoot(_ value: Double) -> Double {
        value < 0 ? -pow(-value, 1.0 / 3) : pow(value, 1.0 / 3)
    }

    /// Zero for a neutral: `atan2` over two rounding errors would still name a direction.
    private static func hueDegrees(_ a: Double, _ b: Double) -> Double {
        guard abs(a) > 1e-6 || abs(b) > 1e-6 else { return 0 }
        let degrees = atan2(b, a) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    /// The inverse of `oklch`: a colour picker states its swatch in the space, not in hex.
    init(lightness: Double, chroma: Double, hue: Double, alpha: Double = 1) {
        let radians = hue * .pi / 180
        let a = chroma * cos(radians)
        let b = chroma * sin(radians)
        let long = Self.cubed(lightness + 0.3963377774 * a + 0.2158037573 * b)
        let medium = Self.cubed(lightness - 0.1055613458 * a - 0.0638541728 * b)
        let short = Self.cubed(lightness - 0.0894841775 * a - 1.2914855480 * b)
        self.init(
            red: Self.gamma(4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short),
            green: Self.gamma(-1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short),
            blue: Self.gamma(-0.0041960863 * long - 0.7034186147 * medium + 1.7076147010 * short),
            alpha: alpha)
    }

    private static func cubed(_ value: Double) -> Double { value * value * value }

    /// The inverse of `linear`; a channel below the split can be negative, and `pow` answers NaN.
    static func gamma(_ channel: Double) -> Double {
        channel <= 0.0031308 ? channel * 12.92 : 1.055 * pow(channel, 1 / 2.4) - 0.055
    }
}

/// CSS Color 4's matrices: sRGB and Display P3 meet in XYZ, and Lab is defined on its D50 white.
extension ColorValue {
    typealias Triple = (Double, Double, Double)

    private static let linearSRGBToXYZ: [Triple] = [
        (0.41239079926595934, 0.357584339383878, 0.1804807884018343),
        (0.21263900587151027, 0.715168678767756, 0.07219231536073371),
        (0.01933081871559182, 0.11919477979462598, 0.9505321522496607)
    ]
    private static let xyzToLinearSRGB: [Triple] = [
        (3.2409699419045226, -1.537383177570094, -0.4986107602930034),
        (-0.9692436362808796, 1.8759675015077202, 0.04155505740717559),
        (0.05563007969699366, -0.20397695888897652, 1.0569715142428786)
    ]
    private static let xyzToLinearP3: [Triple] = [
        (2.493496911941425, -0.9313836179191239, -0.40271078445071684),
        (-0.8294889695615747, 1.7626640603183463, 0.023624685841943577),
        (0.03584583024378447, -0.07617238926804182, 0.9568845240076872)
    ]
    private static let linearP3ToXYZ: [Triple] = [
        (0.4865709486482162, 0.26566769316909306, 0.1982172852343625),
        (0.2289745640697488, 0.6917385218365064, 0.079286914093745),
        (0, 0.04511338185890264, 1.043944368900976)
    ]
    private static let d65ToD50: [Triple] = [
        (1.0479298208405488, 0.022946793341019088, -0.05019222954313557),
        (0.029627815688159344, 0.990434484573249, -0.01707382502938514),
        (-0.009243058152591178, 0.015055144896577895, 0.7518742899580008)
    ]
    private static let d50ToD65: [Triple] = [
        (0.955473421488075, -0.02309845494876471, 0.06325924320057072),
        (-0.0283697093338637, 1.0099953980813041, 0.021041441191917323),
        (0.012314014864481998, -0.020507649298898964, 1.330365926242124)
    ]
    private static let whiteD50: Triple = (0.3457 / 0.3585, 1, (1 - 0.3457 - 0.3585) / 0.3585)
    private static let labEpsilon = 216.0 / 24389
    private static let labKappa = 24389.0 / 27

    private static func multiply(_ matrix: [Triple], _ vector: Triple) -> Triple {
        func row(_ row: Triple) -> Double {
            row.0 * vector.0 + row.1 * vector.1 + row.2 * vector.2
        }
        return (row(matrix[0]), row(matrix[1]), row(matrix[2]))
    }

    /// Unclamped: a P3 colour outside sRGB arrives here before `init` clamps it.
    private static func encoded(_ linear: Triple) -> Triple {
        (gamma(linear.0), gamma(linear.1), gamma(linear.2))
    }

    private static func decoded(_ encoded: Triple) -> Triple {
        func signedLinear(_ value: Double) -> Double {
            value < 0 ? -linear(-value) : linear(value)
        }
        return (signedLinear(encoded.0), signedLinear(encoded.1), signedLinear(encoded.2))
    }

    /// Display P3 shares sRGB's transfer curve, so only the primaries differ.
    var displayP3: (red: Double, green: Double, blue: Double) {
        let (r, g, b) = linearComponents
        let xyz = Self.multiply(Self.linearSRGBToXYZ, (r, g, b))
        let p3 = Self.encoded(Self.multiply(Self.xyzToLinearP3, xyz))
        return (p3.0, p3.1, p3.2)
    }

    init(displayP3 red: Double, green: Double, blue: Double, alpha: Double = 1) {
        let xyz = Self.multiply(Self.linearP3ToXYZ, Self.decoded((red, green, blue)))
        let srgb = Self.encoded(Self.multiply(Self.xyzToLinearSRGB, xyz))
        self.init(red: srgb.0, green: srgb.1, blue: srgb.2, alpha: alpha)
    }

    /// CIE Lab on the D50 white CSS defines it on; `l` is 0…100.
    var lab: (l: Double, a: Double, b: Double) {
        let (r, g, b) = linearComponents
        let xyz = Self.multiply(Self.d65ToD50, Self.multiply(Self.linearSRGBToXYZ, (r, g, b)))
        func f(_ value: Double) -> Double {
            value > Self.labEpsilon ? Self.cubeRoot(value) : (Self.labKappa * value + 16) / 116
        }
        let fx = f(xyz.0 / Self.whiteD50.0)
        let fy = f(xyz.1 / Self.whiteD50.1)
        let fz = f(xyz.2 / Self.whiteD50.2)
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    var lch: (l: Double, c: Double, h: Double) {
        let lab = lab
        return (lab.l, (lab.a * lab.a + lab.b * lab.b).squareRoot(), Self.hueDegrees(lab.a, lab.b))
    }

    init(labLightness lightness: Double, a: Double, b: Double, alpha: Double = 1) {
        let fy = (lightness + 16) / 116
        let fx = a / 500 + fy
        let fz = fy - b / 200
        func inverse(_ value: Double) -> Double {
            let cubed = value * value * value
            return cubed > Self.labEpsilon ? cubed : (116 * value - 16) / Self.labKappa
        }
        let y =
            lightness > Self.labKappa * Self.labEpsilon
            ? fy * fy * fy : lightness / Self.labKappa
        let xyz = (inverse(fx) * Self.whiteD50.0, y * Self.whiteD50.1, inverse(fz) * Self.whiteD50.2)
        let srgb = Self.encoded(Self.multiply(Self.xyzToLinearSRGB, Self.multiply(Self.d50ToD65, xyz)))
        self.init(red: srgb.0, green: srgb.1, blue: srgb.2, alpha: alpha)
    }

    /// HSV (also called HSB): the model most design tools' pickers are drawn in.
    var hsv: (hue: Double, saturation: Double, value: Double) {
        let maximum = max(red, green, blue)
        let chroma = maximum - min(red, green, blue)
        guard maximum > 0 else { return (0, 0, 0) }
        return (hsl.hue, chroma / maximum, maximum)
    }

    init(hue: Double, saturation: Double, value: Double, alpha: Double = 1) {
        let saturation = min(max(saturation, 0), 1)
        let value = min(max(value, 0), 1)
        let lightness = value * (1 - saturation / 2)
        let span = min(lightness, 1 - lightness)
        self.init(
            hue: hue, saturation: span > 0 ? (value - lightness) / span : 0, lightness: lightness,
            alpha: alpha)
    }
}
