//  TUIKit - Terminal UI Kit for Swift
//  ColorDepthTests.swift
//
//  License: MIT

import Testing

@testable import TUIkit

/// Terminals that don't advertise 24-bit color (macOS Terminal.app before
/// macOS 26 sets no COLORTERM) misread `38;2;r;g;b`: the numbers after `2`
/// land as plain SGR attributes, so a 5 blinks and a 7 inverts. RGB colors
/// must fall back to the 256-color palette there.
@Suite("Color depth")
struct ColorDepthTests {
    typealias R = ANSIRenderer

    @Test("COLORTERM truecolor or 24bit means 24-bit; anything else means 256")
    func detection() {
        #expect(R.detectColorDepth(environment: ["COLORTERM": "truecolor"]) == .trueColor)
        #expect(R.detectColorDepth(environment: ["COLORTERM": "24bit"]) == .trueColor)
        #expect(R.detectColorDepth(environment: ["COLORTERM": "TrueColor"]) == .trueColor)
        #expect(R.detectColorDepth(environment: [:]) == .ansi256)
        #expect(R.detectColorDepth(environment: ["COLORTERM": ""]) == .ansi256)
        #expect(R.detectColorDepth(environment: ["TERM": "xterm-256color"]) == .ansi256)
    }

    @Test("RGB maps to the nearest xterm palette entry")
    func nearest() {
        #expect(R.nearestPalette256(red: 0, green: 0, blue: 0) == 16)
        #expect(R.nearestPalette256(red: 255, green: 255, blue: 255) == 231)
        #expect(R.nearestPalette256(red: 255, green: 0, blue: 0) == 196)
        #expect(R.nearestPalette256(red: 255, green: 135, blue: 0) == 208)
        #expect(R.nearestPalette256(red: 255, green: 128, blue: 0) == 208)
        // Mid-grey sits on the grey ramp (232...255), not the cube.
        #expect(R.nearestPalette256(red: 128, green: 128, blue: 128) == 244)
        #expect(R.nearestPalette256(red: 30, green: 30, blue: 30) == 234)
    }

    @Test("At 256 colors, RGB is sent as 38;5;n and 48;5;n, never 38;2")
    func fallbackCodes() {
        let fg = R.foregroundCodes(for: Color.rgb(255, 0, 0), depth: .ansi256)
        #expect(fg == ["38", "5", "196"])
        let bg = R.backgroundCodes(for: Color.rgb(255, 255, 255), depth: .ansi256)
        #expect(bg == ["48", "5", "231"])
        // Palette and standard colors are untouched.
        #expect(R.foregroundCodes(for: Color.palette(42), depth: .ansi256) == ["38", "5", "42"])
    }
}
