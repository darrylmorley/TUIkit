//  🖥️ TUIKit — Terminal UI Kit for Swift
//  ANSIRenderer.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation

/// Generates ANSI escape codes for terminal formatting.
///
/// `ANSIRenderer` translates `TextStyle` and `Color` into the corresponding
/// ANSI escape sequences that are understood by most terminals.
enum ANSIRenderer {
    /// The escape character for ANSI sequences.
    static let escape = "\u{1B}"

    /// The Control Sequence Introducer (CSI).
    static let csi = "\(escape)["

    /// Reset code that clears all formatting.
    static let reset = "\(csi)0m"

    /// Dim/faint text style code.
    static let dim = "\(csi)2m"

    // MARK: - Color Depth

    /// How RGB colors are sent to the terminal.
    enum ColorDepth: Sendable {
        /// 24-bit `38;2;r;g;b` sequences.
        case trueColor
        /// The xterm 256-color palette, `38;5;n`.
        case ansi256
    }

    /// The depth this process renders at, read once from the environment.
    static let colorDepth: ColorDepth = detectColorDepth(environment: ProcessInfo.processInfo.environment)

    /// 24-bit only when the terminal says so through `COLORTERM`
    /// (`truecolor` or `24bit`), the de facto convention. Terminals that
    /// don't support it, such as macOS Terminal.app before macOS 26, misread
    /// `38;2;r;g;b`: the numbers after the `2` land as plain SGR attributes,
    /// so a 5 blinks and a 7 inverts. Those get the 256-color palette, which
    /// every terminal in use understands. Users can force 24-bit with
    /// `COLORTERM=truecolor`.
    static func detectColorDepth(environment: [String: String]) -> ColorDepth {
        switch environment["COLORTERM"]?.lowercased() {
        case "truecolor", "24bit": return .trueColor
        default: return .ansi256
        }
    }

    /// The xterm 256-color palette entry nearest an RGB color: the closer of
    /// the 6x6x6 cube (16...231) and the 24-step grey ramp (232...255).
    static func nearestPalette256(red: UInt8, green: UInt8, blue: UInt8) -> UInt8 {
        let levels = [0, 95, 135, 175, 215, 255]
        func cubeIndex(_ value: Int) -> Int {
            value < 48 ? 0 : value < 115 ? 1 : (value - 35) / 40
        }
        func distance(_ a: (Int, Int, Int), _ b: (Int, Int, Int)) -> Int {
            let dr = a.0 - b.0, dg = a.1 - b.1, db = a.2 - b.2
            return dr * dr + dg * dg + db * db
        }
        let rgb = (Int(red), Int(green), Int(blue))
        let (ri, gi, bi) = (cubeIndex(rgb.0), cubeIndex(rgb.1), cubeIndex(rgb.2))
        let cube = (levels[ri], levels[gi], levels[bi])
        let cubeEntry = 16 + 36 * ri + 6 * gi + bi

        let mean = (rgb.0 + rgb.1 + rgb.2) / 3
        let greyStep = mean < 8 ? 0 : min(23, (mean - 8 + 5) / 10)
        let greyValue = 8 + 10 * greyStep
        let greyEntry = 232 + greyStep

        let useGrey = distance(rgb, (greyValue, greyValue, greyValue)) < distance(rgb, cube)
        return UInt8(useGrey ? greyEntry : cubeEntry)
    }

    // MARK: - SGR Style Codes

    /// Named constants for ANSI SGR (Select Graphic Rendition) attribute codes.
    ///
    /// These replace bare string literals like `"1"`, `"7"` in `buildStyleCodes()`.
    private enum StyleCode {
        static let bold = "1"
        static let dim = "2"
        static let italic = "3"
        static let underline = "4"
        static let blink = "5"
        static let inverse = "7"
        static let strikethrough = "9"
    }

    // MARK: - Cursor Control

    /// Hides the cursor.
    static let hideCursor = "\(csi)?25l"

    /// Shows the cursor.
    static let showCursor = "\(csi)?25h"

    // MARK: - Alternate Screen Buffer

    /// Enters the alternate screen buffer.
    static let enterAlternateScreen = "\(csi)?1049h"

    /// Exits the alternate screen buffer.
    static let exitAlternateScreen = "\(csi)?1049l"
}

// MARK: - Internal API

extension ANSIRenderer {
    /// Renders text with the specified style.
    ///
    /// - Parameters:
    ///   - text: The text to render.
    ///   - style: The TextStyle to apply.
    /// - Returns: The formatted string with ANSI codes.
    static func render(_ text: String, with style: TextStyle) -> String {
        let codes = buildStyleCodes(style)

        if codes.isEmpty {
            return text
        }

        let styleSequence = "\(csi)\(codes.joined(separator: ";"))m"
        return "\(styleSequence)\(text)\(reset)"
    }

    /// Generates the ANSI escape sequence for a background color.
    ///
    /// Use this to set only the background color without other styles.
    ///
    /// - Parameter color: The background color.
    /// - Returns: The ANSI escape sequence.
    static func backgroundCode(for color: Color) -> String {
        let codes = backgroundCodes(for: color)
        return "\(csi)\(codes.joined(separator: ";"))m"
    }

    /// Applies foreground color to a string using `TextStyle` + `render()`.
    ///
    /// This is the centralized replacement for the many per-file
    /// `colorize` / `colorizeBorder` / `colorizeWithForeground` helpers.
    ///
    /// - Parameters:
    ///   - string: The text to colorize.
    ///   - foreground: Optional foreground color.
    ///   - background: Optional background color.
    ///   - bold: Whether to apply bold.
    ///   - underline: Whether to apply underline.
    /// - Returns: The ANSI-formatted string.
    static func colorize(
        _ string: String,
        foreground: Color? = nil,
        background: Color? = nil,
        bold: Bool = false,
        underline: Bool = false
    ) -> String {
        var style = TextStyle()
        style.foregroundColor = foreground
        style.backgroundColor = background
        style.isBold = bold
        style.isUnderlined = underline
        return render(string, with: style)
    }

    /// Wraps a string in a background color that persists across ANSI resets.
    ///
    /// Every occurrence of the reset code inside `string` is replaced with
    /// `reset + bgCode`, so the background "survives" foreground-color resets.
    /// This is necessary for container backgrounds where inner content contains
    /// its own ANSI reset sequences.
    ///
    /// - Parameters:
    ///   - string: The text to wrap.
    ///   - color: The background color.
    /// - Returns: The string with persistent background applied.
    static func applyPersistentBackground(_ string: String, color: Color) -> String {
        let bgCode = backgroundCode(for: color)
        let stringWithPersistentBg = string.replacingOccurrences(
            of: reset,
            with: reset + bgCode
        )
        return bgCode + stringWithPersistentBg
    }

    /// Moves the cursor to the specified position.
    ///
    /// - Parameters:
    ///   - row: The row (1-based).
    ///   - column: The column (1-based).
    /// - Returns: The ANSI escape sequence.
    static func moveCursor(toRow row: Int, column: Int) -> String {
        "\(csi)\(row);\(column)H"
    }
}

// MARK: - Private Helpers

private extension ANSIRenderer {
    /// Builds the ANSI codes for a TextStyle.
    ///
    /// - Parameter style: The TextStyle to convert.
    /// - Returns: An array of ANSI code strings.
    static func buildStyleCodes(_ style: TextStyle) -> [String] {
        var codes: [String] = []

        // Text attributes
        if style.isBold {
            codes.append(StyleCode.bold)
        }
        if style.isDim {
            codes.append(StyleCode.dim)
        }
        if style.isItalic {
            codes.append(StyleCode.italic)
        }
        if style.isUnderlined {
            codes.append(StyleCode.underline)
        }
        if style.isBlink {
            codes.append(StyleCode.blink)
        }
        if style.isInverted {
            codes.append(StyleCode.inverse)
        }
        if style.isStrikethrough {
            codes.append(StyleCode.strikethrough)
        }

        // Foreground color
        if let fgColor = style.foregroundColor {
            codes.append(contentsOf: foregroundCodes(for: fgColor))
        }

        // Background color
        if let bgColor = style.backgroundColor {
            codes.append(contentsOf: backgroundCodes(for: bgColor))
        }

        return codes
    }

}

// MARK: - Color Codes

extension ANSIRenderer {
    /// Generates the ANSI codes for a foreground color.
    ///
    /// - Parameter color: The color.
    /// - Returns: The ANSI code strings.
    static func foregroundCodes(for color: Color, depth: ColorDepth = colorDepth) -> [String] {
        switch color.value {
        case .standard(let ansi):
            return ["\(ansi.foregroundCode)"]
        case .bright(let ansi):
            return ["\(ansi.brightForegroundCode)"]
        case .palette256(let index):
            return ["38", "5", "\(index)"]
        case .rgb(let red, let green, let blue):
            if depth == .ansi256 {
                return ["38", "5", "\(nearestPalette256(red: red, green: green, blue: blue))"]
            }
            return ["38", "2", "\(red)", "\(green)", "\(blue)"]
        case .semantic:
            fatalError("Semantic color must be resolved before rendering. Call Color.resolve(with:) first.")
        }
    }

    /// Generates the ANSI codes for a background color.
    ///
    /// - Parameter color: The color.
    /// - Returns: The ANSI code strings.
    static func backgroundCodes(for color: Color, depth: ColorDepth = colorDepth) -> [String] {
        switch color.value {
        case .standard(let ansi):
            return ["\(ansi.backgroundCode)"]
        case .bright(let ansi):
            return ["\(ansi.brightBackgroundCode)"]
        case .palette256(let index):
            return ["48", "5", "\(index)"]
        case .rgb(let red, let green, let blue):
            if depth == .ansi256 {
                return ["48", "5", "\(nearestPalette256(red: red, green: green, blue: blue))"]
            }
            return ["48", "2", "\(red)", "\(green)", "\(blue)"]
        case .semantic:
            fatalError("Semantic color must be resolved before rendering. Call Color.resolve(with:) first.")
        }
    }
}
