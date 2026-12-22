// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

// Draws the app icon: two cards joined by a thread. Run: swift tool/icon.swift
import AppKit

let size = 1024.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGradient(colors: [NSColor(red: 0.02, green: 0.30, blue: 0.75, alpha: 1), NSColor(red: 0.10, green: 0.62, blue: 0.92, alpha: 1)])!
    .draw(in: NSRect(x: 0, y: 0, width: size, height: size), angle: 60)
func card(_ rect: NSRect, _ text: String, alpha: Double, color: NSColor) {
    NSColor.white.withAlphaComponent(alpha).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 84, yRadius: 84).fill()
    let base = NSFont.systemFont(ofSize: 210, weight: .semibold)
    let font = NSFont(descriptor: base.fontDescriptor.withDesign(.rounded)!, size: 210)!
    let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    let s = string.size()
    string.draw(at: NSPoint(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2))
}
let thread = NSBezierPath()
thread.move(to: NSPoint(x: 390, y: 560))
thread.curve(to: NSPoint(x: 634, y: 460), controlPoint1: NSPoint(x: 390, y: 490), controlPoint2: NSPoint(x: 634, y: 530))
thread.lineWidth = 30
NSColor.white.setStroke(); thread.stroke()
card(NSRect(x: 170, y: 560, width: 440, height: 270), "4 ×", alpha: 0.30, color: .white)
card(NSRect(x: 414, y: 194, width: 440, height: 270), "= 24", alpha: 1, color: NSColor(red: 0.02, green: 0.34, blue: 0.78, alpha: 1))
NSColor.white.setFill()
NSBezierPath(ovalIn: NSRect(x: 356, y: 526, width: 68, height: 68)).fill()
NSGraphicsContext.restoreGraphicsState()
// App icons must not have an alpha channel.
let jpeg = NSBitmapImageRep(data: rep.representation(using: .jpeg, properties: [.compressionFactor: 1])!)!
try jpeg.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset/icon.png"))
