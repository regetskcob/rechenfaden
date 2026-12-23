// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

// Draws the app icon: 3 × 7 = 21, two values joined to their result by threads. Run: swift tool/icon.swift
import AppKit
import CoreText

let size = 1024.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
let context = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = context
let blue = NSColor(red: 0.02, green: 0.34, blue: 0.78, alpha: 1)

func card(_ rect: NSRect, alpha: Double) {
    NSColor.white.withAlphaComponent(alpha).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 88, yRadius: 88).fill()
}

/// Centres the visible shape on the point. The line box of a font would leave signs and digits off centre.
func draw(_ text: String, at center: NSPoint, size: Double, color: NSColor) {
    let base = NSFont.systemFont(ofSize: size, weight: .bold)
    let font = NSFont(descriptor: base.fontDescriptor.withDesign(.rounded)!, size: size)!
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
    let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    context.cgContext.textPosition = CGPoint(x: center.x - ink.midX, y: center.y - ink.midY)
    CTLineDraw(line, context.cgContext)
}

func thread(from start: NSPoint, to end: NSPoint) {
    let path = NSBezierPath()
    let middle = (start.y + end.y) / 2
    path.move(to: start)
    path.curve(to: end, controlPoint1: NSPoint(x: start.x, y: middle), controlPoint2: NSPoint(x: end.x, y: middle))
    path.lineWidth = 28
    NSColor.white.setStroke()
    path.stroke()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: start.x - 31, y: start.y - 31, width: 62, height: 62)).fill()
}

NSGradient(colors: [NSColor(red: 0.02, green: 0.30, blue: 0.75, alpha: 1), NSColor(red: 0.10, green: 0.62, blue: 0.92, alpha: 1)])!
    .draw(in: NSRect(x: 0, y: 0, width: size, height: size), angle: 60)
card(NSRect(x: 132, y: 567, width: 300, height: 300), alpha: 0.28)
card(NSRect(x: 592, y: 567, width: 300, height: 300), alpha: 0.28)
thread(from: NSPoint(x: 282, y: 567), to: NSPoint(x: 412, y: 440))
thread(from: NSPoint(x: 742, y: 567), to: NSPoint(x: 612, y: 440))
card(NSRect(x: 202, y: 157, width: 620, height: 300), alpha: 1)
draw("3", at: NSPoint(x: 282, y: 717), size: 270, color: .white)
draw("×", at: NSPoint(x: 512, y: 717), size: 215, color: .white)
draw("7", at: NSPoint(x: 742, y: 717), size: 270, color: .white)
draw("=", at: NSPoint(x: 350, y: 307), size: 270, color: blue)
draw("21", at: NSPoint(x: 624, y: 307), size: 270, color: blue)
NSGraphicsContext.restoreGraphicsState()
// App icons must not have an alpha channel.
let jpeg = NSBitmapImageRep(data: rep.representation(using: .jpeg, properties: [.compressionFactor: 1])!)!
try jpeg.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Apps/App/Assets.xcassets/AppIcon.appiconset/icon.png"))
