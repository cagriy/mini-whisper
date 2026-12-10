import AppKit
import MWGraph
import SwiftUI
import Testing
@testable import MiniWhisper

/// The `DS` tokens against the values `DESIGN.md` records.
@Suite struct DSTests {
    struct Token: Sendable, CustomTestStringConvertible {
        let name: String
        let color: Color
        let light: String
        let dark: String

        var testDescription: String { name }
    }

    static let palette = [
        Token(name: "canvas", color: DS.Colors.canvas, light: "#FBFAF7", dark: "#262522"),
        Token(name: "sidebar", color: DS.Colors.sidebar, light: "#F2F0EA", dark: "#1E1D1B"),
        Token(name: "card", color: DS.Colors.card, light: "#FFFFFF", dark: "#2F2E2A"),
        Token(name: "hover", color: DS.Colors.hover, light: "#ECE9E2", dark: "#39372F"),
        Token(name: "line", color: DS.Colors.line, light: "#E1DDD3", dark: "#46443D"),
        Token(name: "text", color: DS.Colors.text, light: "#23221F", dark: "#F1EEE7"),
        Token(name: "text.secondary", color: DS.Colors.textSecondary, light: "#6B675E", dark: "#B4AFA4"),
        Token(name: "text.tertiary", color: DS.Colors.textTertiary, light: "#969084", dark: "#878278"),
        Token(name: "accent", color: DS.Colors.accent, light: "#2A6FC9", dark: "#7DB8F0"),
        Token(name: "accent.on", color: DS.Colors.accentOn, light: "#FFFFFF", dark: "#10202F"),
        Token(name: "accent.soft", color: DS.Colors.accentSoft, light: "#E3EEFB", dark: "#2A3948"),
        Token(name: "recording", color: DS.Colors.recording, light: "#D2452D", dark: "#F07A62"),
        Token(name: "recording.soft", color: DS.Colors.recordingSoft, light: "#FBE9E5", dark: "#45261F"),
        Token(name: "ok", color: DS.Colors.ok, light: "#2F8A5B", dark: "#7FC79E"),
        Token(name: "warn", color: DS.Colors.warn, light: "#A56A00", dark: "#E2B45E"),
        Token(name: "teal", color: DS.Colors.teal, light: "#1A808F", dark: "#6CC5D1"),
        Token(name: "teal.soft", color: DS.Colors.tealSoft, light: "#DDF0F1", dark: "#1F3B3E"),
        Token(name: "test.text", color: DS.Colors.testText, light: "#7A4FD0", dark: "#B79CF0"),
        Token(name: "test.fill", color: DS.Colors.testFill, light: "#F1ECFB", dark: "#3A3150"),
        Token(name: "speaker.1", color: DS.Colors.speaker1, light: "#7A4FD0", dark: "#B79CF0"),
        Token(name: "speaker.2", color: DS.Colors.speaker2, light: "#1A808F", dark: "#6CC5D1"),
        Token(name: "speaker.3", color: DS.Colors.speaker3, light: "#B3661C", dark: "#E0A565"),
    ]

    @Test(arguments: palette) func colourResolvesToItsLightAndDarkValue(_ token: Token) throws {
        let light = try Self.hex(token.color.nsColor, in: .aqua)
        let dark = try Self.hex(token.color.nsColor, in: .darkAqua)

        #expect(light == token.light)
        #expect(dark == token.dark)
    }

    @Test(arguments: [false, true]) func heatRunsFromHoverToAccent(dark: Bool) throws {
        let appearance: NSAppearance.Name = dark ? .darkAqua : .aqua
        let hover = try Self.hex(DS.Colors.hover.nsColor, in: appearance)
        let accent = try Self.hex(DS.Colors.accent.nsColor, in: appearance)

        #expect(try Self.hex(DS.Colors.heat(0).nsColor, in: appearance) == hover)
        #expect(try Self.hex(DS.Colors.heat(4).nsColor, in: appearance) == accent)
        #expect(try Self.hex(DS.Colors.heat(-1).nsColor, in: appearance) == hover)
        #expect(try Self.hex(DS.Colors.heat(5).nsColor, in: appearance) == accent)
    }

    @Test(arguments: [false, true], 1...3) func heatBlendsAccentIntoHoverByQuarters(dark: Bool, level: Int) throws {
        let appearance: NSAppearance.Name = dark ? .darkAqua : .aqua
        let hover = try Self.components(DS.Colors.hover.nsColor, in: appearance)
        let accent = try Self.components(DS.Colors.accent.nsColor, in: appearance)
        let heat = try Self.components(DS.Colors.heat(level).nsColor, in: appearance)
        let share = Double(level) / 4

        for channel in 0..<3 {
            #expect(abs(heat[channel] - (hover[channel] + (accent[channel] - hover[channel]) * share)) < 0.001)
        }
    }

    @Test(arguments: [false, true]) func graphColoursComeFromThePalette(dark: Bool) throws {
        let appearance: NSAppearance.Name = dark ? .darkAqua : .aqua
        func hex(_ color: Color) throws -> String { try Self.hex(color.nsColor, in: appearance) }

        #expect(try hex(DS.Colors.graph(.person)) == hex(DS.Colors.accent))
        #expect(try hex(DS.Colors.graph(.project)) == hex(DS.Colors.teal))
        #expect(try hex(DS.Colors.graph(.tag)) == hex(DS.Colors.speaker3))
        #expect(try hex(DS.Colors.graphSoft(.person)) == hex(DS.Colors.accentSoft))
        #expect(try hex(DS.Colors.graphSoft(.project)) == hex(DS.Colors.tealSoft))
        #expect(try hex(DS.Colors.graphSoft(.tag)) == hex(DS.Colors.hover))
    }

    @Test(arguments: [false, true], [(0, 6.0), (1, 17.0), (5, 61.0), (6, 66.0), (40, 66.0)])
    func linkBlendsLineTowardsTertiaryByItsWeight(dark: Bool, case: (weight: Int, percent: Double)) throws {
        let appearance: NSAppearance.Name = dark ? .darkAqua : .aqua
        let line = try Self.components(DS.Colors.line.nsColor, in: appearance)
        let tertiary = try Self.components(DS.Colors.textTertiary.nsColor, in: appearance)
        let link = try Self.components(DS.Colors.link(weight: `case`.weight).nsColor, in: appearance)
        let share = `case`.percent / 100

        for channel in 0..<3 {
            #expect(abs(link[channel] - (line[channel] + (tertiary[channel] - line[channel]) * share)) < 0.001)
        }
    }

    @Test func radiiMatchDesignMD() {
        #expect(DS.Radius.field == 8)
        #expect(DS.Radius.row == 10)
        #expect(DS.Radius.card == 14)
        #expect(DS.Radius.cell == 2)
    }

    @Test func typeScaleMatchesDesignMD() {
        let styles: [DS.TextStyle] = [
            .display, .title, .titleCompact, .titleDialog, .heading, .heading2, .heading3, .reading, .rowTitle, .body,
            .meta, .mono, .score, .cloudSmall,
        ]

        #expect(styles.map(\.size) == [28, 22, 20, 18, 16, 15, 14, 15, 14, 13, 12, 12, 34, 13])
        #expect(styles.map(\.lineHeight) == [34, 28, 26, 24, 24, 22, 20, 24, 20, 18, 16, 18, 40, 18])
        #expect(styles.map(\.weight) == [
            .medium, .medium, .medium, .medium, .semibold, .semibold, .semibold, .regular, .medium, .regular, .regular,
            .regular, .medium, .regular,
        ])
        #expect(styles.map(\.design) == [
            .serif, .serif, .serif, .serif, .default, .default, .default, .default, .default, .default, .default,
            .monospaced, .serif, .serif,
        ])
    }

    @Test func appGlyphPaletteIsUnchanged() {
        #expect(AppGlyph.palette == [
            Color(red: 0.23, green: 0.44, blue: 0.85),
            Color(red: 0.29, green: 0.62, blue: 0.36),
            Color(red: 0.85, green: 0.44, blue: 0.20),
            Color(red: 0.62, green: 0.30, blue: 0.68),
            Color(red: 0.80, green: 0.28, blue: 0.36),
            Color(red: 0.16, green: 0.53, blue: 0.60),
            Color(red: 0.45, green: 0.42, blue: 0.72),
            Color(red: 0.36, green: 0.36, blue: 0.40),
        ])
    }

    /// The colour as `#RRGGBB` in sRGB, as the named appearance draws it.
    private static func hex(_ color: NSColor, in appearance: NSAppearance.Name) throws -> String {
        let bytes = try components(color, in: appearance).map { Int(($0 * 255).rounded()) }
        return String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }

    /// Red, green and blue in sRGB, 0 to 1, as the named appearance draws the colour.
    private static func components(_ color: NSColor, in appearance: NSAppearance.Name) throws -> [Double] {
        var resolved: NSColor?
        try #require(NSAppearance(named: appearance)).performAsCurrentDrawingAppearance {
            resolved = color.usingColorSpace(.sRGB)
        }
        let srgb = try #require(resolved)
        return [srgb.redComponent, srgb.greenComponent, srgb.blueComponent].map(Double.init)
    }
}
