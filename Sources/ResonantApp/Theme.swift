import SwiftUI
import AppKit
import ImageIO

/// Shared brand palette. Red remains reserved for the existing 1-kHz reference and alerts.
enum ResonantPalette {
    static let background = Color(red: 5 / 255, green: 4 / 255, blue: 7 / 255)
    static let blue = Color(red: 24 / 255, green: 102 / 255, blue: 205 / 255)
    static let orange = Color(red: 228 / 255, green: 136 / 255, blue: 3 / 255)
    static let white = Color(red: 246 / 255, green: 246 / 255, blue: 247 / 255)
    static let filter = Color(red: 83 / 255, green: 74 / 255, blue: 70 / 255)
    static let secondary = white.opacity(0.68)
    static let surface = filter.opacity(0.20)
    static let border = filter.opacity(0.65)

    static func spectrumHeat(_ intensity: Double) -> Color {
        let stops: [(Double, (Double, Double, Double))] = [
            (0, (5, 4, 7)), (0.45, (24, 102, 205)),
            (0.82, (228, 136, 3)), (1, (246, 246, 247))
        ]
        let value = max(0, min(1, intensity))
        for index in 1..<stops.count where value <= stops[index].0 {
            let (start, a) = stops[index - 1], (end, b) = stops[index]
            let t = (value - start) / (end - start)
            return Color(red: (a.0 + (b.0 - a.0) * t) / 255,
                         green: (a.1 + (b.1 - a.1) * t) / 255,
                         blue: (a.2 + (b.2 - a.2) * t) / 255)
        }
        return white
    }
}

@MainActor enum BrandAssets {
    static let appIcon: NSImage? = {
        let url = Bundle.main.url(forResource: "ResonantAppIcon", withExtension: "png")
            ?? Bundle.module.url(forResource: "ResonantAppIcon", withExtension: "png")
        return url.flatMap { NSImage(contentsOf: $0) }
    }()

    // Decode the original pixel data rather than a size-selected NSImage representation.
    static let logo: CGImage? = {
        let url = Bundle.main.url(forResource: "ResonantLogo", withExtension: "png")
            ?? Bundle.module.url(forResource: "ResonantLogo", withExtension: "png")
        guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }()
}

struct BrandLogo: View {
    var size: CGFloat = 120
    var body: some View {
        Group {
            if let logo = BrandAssets.logo {
                Image(decorative: logo, scale: 1)
                    .resizable().interpolation(.high).antialiased(true).scaledToFit()
            } else {
                Text("resonant.").font(.title.bold())
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .accessibilityLabel("Resonant Logo")
    }
}

struct ResonantTheme: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(ResonantPalette.white)
            .tint(ResonantPalette.blue)
            .buttonStyle(BrandSecondaryButtonStyle())
            .background(ResonantPalette.background.ignoresSafeArea())
            .preferredColorScheme(.dark)
            .toolbarBackground(ResonantPalette.background, for: .windowToolbar)
    }
}

extension View {
    func resonantTheme() -> some View { modifier(ResonantTheme()) }
    func brandCard(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .background(ResonantPalette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(ResonantPalette.border, lineWidth: 1))
    }
}

struct BrandPrimaryButtonStyle: ButtonStyle {
    var fill: Color = ResonantPalette.blue
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(ResonantPalette.white)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(fill.opacity(configuration.isPressed ? 0.78 : 1), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .opacity(enabled ? 1 : 0.38)
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

struct BrandSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(ResonantPalette.white)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(ResonantPalette.filter.opacity(configuration.isPressed ? 0.6 : 0.28), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(ResonantPalette.filter.opacity(0.7), lineWidth: 1))
            .opacity(enabled ? 1 : 0.38)
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

// macOS 26 otherwise adds a shared glass capsule behind adjacent toolbar controls.
extension ToolbarContent {
    @ToolbarContentBuilder
    func resonantSeparateBackgrounds() -> some ToolbarContent {
        if #available(macOS 26.0, *) {
            self.sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
