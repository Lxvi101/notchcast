import SwiftUI

struct IconTile: View {
    @Environment(\.colorScheme) private var colorScheme
    let symbol: String
    let tint: IconTint
    /// The share of the frame the tile paints, so it can sit among app icons' built-in margin.
    var extent: CGFloat = 1

    var body: some View {
        let paint = Paint(tint, IconCache.style.tileTheme, onDarkSurface: colorScheme == .dark)
        // Sized by layout, not measured: a `GeometryReader` per row costs a pass per tile.
        CenteredSquare(ratio: extent) {
            CenteredSquare(ratio: Theme.IconTile.glyphRatio) {
                glyph
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.semibold)
                    .fontDesign(.rounded)
                    .foregroundStyle(paint.ink)
            }
            .background(paint.ground, in: TileShape())
            .overlay { TileEdge().fill(Theme.IconTile.edgeLight, style: FillStyle(eoFill: true)) }
        }
        // Pin the symbol variant independently of the tile's paint.
        .environment(\.colorScheme, .light)
    }

    private var glyph: Image {
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil) == nil
            ? Image(symbol).renderingMode(.template)
            : Image(systemName: symbol)
    }

    private struct Paint {
        let ground: LinearGradient
        let ink: LinearGradient

        init(_ tint: IconTint, _ theme: SystemIconTheme, onDarkSurface: Bool) {
            let tile = Theme.IconTile.self
            switch (theme.material, theme.isDark(onDarkSurface: onDarkSurface)) {
            case (.regular, false): (ground, ink) = (tile.fill(tint), tile.whiteInk)
            case (.regular, true): (ground, ink) = (tile.darkGround, tile.darkInk(tint))
            case (.clear, false): (ground, ink) = (tile.clearLightGround, tile.clearLightInk)
            case (.clear, true): (ground, ink) = (tile.clearDarkGround, tile.clearDarkInk)
            case (.tinted, false): (ground, ink) = (tile.tinted(theme.tint, isDark: false), tile.whiteInk)
            case (.tinted, true): (ground, ink) = (tile.darkGround, tile.tinted(theme.tint, isDark: true))
            }
        }
    }
}

/// Offers its content a centred square, `ratio` of the largest square that fits.
private struct CenteredSquare: Layout {
    let ratio: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        let side = min(bounds.width, bounds.height) * ratio
        for subview in subviews {
            subview.place(
                at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
                proposal: ProposedViewSize(width: side, height: side))
        }
    }
}

/// The app icon's outline at whatever square it is given.
private struct TileShape: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        return RoundedRectangle(cornerRadius: side * IconCache.appIconCornerRatio, style: .continuous)
            .path(in: rect)
    }
}

/// The tile's top edge light: a ring as thick as `edgeLightRatio` of the side.
private struct TileEdge: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let width = side * Theme.IconTile.edgeLightRatio
        let radius = side * IconCache.appIconCornerRatio
        var path = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
        path.addPath(
            RoundedRectangle(cornerRadius: max(radius - width, 0), style: .continuous)
                .path(in: rect.insetBy(dx: width, dy: width)))
        return path
    }
}
