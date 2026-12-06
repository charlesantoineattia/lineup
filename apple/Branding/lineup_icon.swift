// Lineup app icon. Renders the 1024 px masters, the Icon Composer document and a preview sheet.
// Run: DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift lineup_icon.swift

import AppKit
import CoreGraphics
import Foundation
import SwiftUI

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let S: CGFloat = 1024
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: sRGB, components: [CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, a])!
}

func rad(_ d: CGFloat) -> CGFloat { d * .pi / 180 }

// MARK: Glyph geometry (1024 grid, y down)

struct Glyph {
    var baseY: CGFloat = 740
    var riseX: CGFloat = 196
    var center = CGPoint(x: 598, y: 486)
    var r0: CGFloat = 214
    var r1: CGFloat = 164
    var turn: CGFloat = 380
    var end: CGFloat = 484
    var width: CGFloat = 112
    var dotRadius: CGFloat = 60
    var dotOffset = CGPoint(x: 0, y: 0)

    var innerCenter: CGPoint {
        let j = CGPoint(x: center.x + r0 * cos(rad(turn)), y: center.y + r0 * sin(rad(turn)))
        let k = r1 / r0
        return CGPoint(x: j.x + (center.x - j.x) * k, y: j.y + (center.y - j.y) * k)
    }

    // The line: flat water (the straight), the wave's back, then the curl closing on the apex.
    var centerLine: CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -160, y: baseY))
        p.addLine(to: CGPoint(x: riseX, y: baseY))
        let top = CGPoint(x: center.x, y: center.y - r0)
        let span = top.x - riseX
        p.addCurve(to: top, control1: CGPoint(x: riseX + span * 0.56, y: baseY), control2: CGPoint(x: top.x - span * 0.62, y: top.y))
        p.addArc(center: center, radius: r0, startAngle: rad(270), endAngle: rad(turn), clockwise: false)
        p.addArc(center: innerCenter, radius: r1, startAngle: rad(turn), endAngle: rad(end), clockwise: false)
        return p
    }

    var line: CGPath {
        centerLine.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
    }

    var dotCenter: CGPoint { CGPoint(x: innerCenter.x + dotOffset.x, y: innerCenter.y + dotOffset.y) }

    var dot: CGPath {
        CGPath(ellipseIn: CGRect(x: dotCenter.x - dotRadius, y: dotCenter.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2), transform: nil)
    }
}

let glyph = Glyph()

// MARK: Variants

struct Style {
    var background: [UInt32]
    var line: [UInt32]
    var dot: [UInt32]
    var glow: CGColor?
}

let light = Style(background: [0x7471F5, 0x5856D6, 0x3D3AB4], line: [0xFFFFFF, 0xE9E8FF], dot: [0xFF9A3D, 0xFF7A1A], glow: nil)
let dark = Style(background: [0x1B1C2A, 0x0B0C10, 0x08080C], line: [0xA5A3FF, 0x7D7AFF], dot: [0xFF9A3D, 0xFF7A1A], glow: rgb(0x7D7AFF, 0.35))
let tinted = Style(background: [0x1C1C1E, 0x0A0A0B, 0x000000], line: [0xFFFFFF, 0xC9C9CE], dot: [0x9A9AA0, 0x77777D], glow: nil)

func makeContext(_ w: Int, _ h: Int, opaque: Bool = false) -> CGContext {
    let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: alpha.rawValue)!
    ctx.interpolationQuality = .high
    return ctx
}

func gradient(_ hexes: [UInt32]) -> CGGradient {
    CGGradient(colorsSpace: sRGB, colors: hexes.map { rgb($0) } as CFArray, locations: nil)!
}

func fillGradient(_ ctx: CGContext, _ path: CGPath, _ hexes: [UInt32]) {
    let box = path.boundingBoxOfPath
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(gradient(hexes), start: CGPoint(x: 0, y: box.minY), end: CGPoint(x: 0, y: box.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

// Draws the full-bleed artwork in a 1024 square, y down.
func drawArtwork(_ ctx: CGContext, _ style: Style) {
    ctx.drawLinearGradient(gradient(style.background), start: .zero, end: CGPoint(x: 0, y: S), options: [])
    if let glow = style.glow {
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 60, color: glow)
        ctx.addPath(glyph.line)
        ctx.setFillColor(rgb(style.line[1]))
        ctx.fillPath()
        ctx.restoreGState()
    } else {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: rgb(0x1A1870, 0.28))
        ctx.addPath(glyph.line)
        ctx.setFillColor(rgb(style.line[1]))
        ctx.fillPath()
        ctx.restoreGState()
    }
    fillGradient(ctx, glyph.line, style.line)
    fillGradient(ctx, glyph.dot, style.dot)
}

func master(_ style: Style) -> CGImage {
    let ctx = makeContext(Int(S), Int(S), opaque: true)
    ctx.translateBy(x: 0, y: S)
    ctx.scaleBy(x: 1, y: -1)
    drawArtwork(ctx, style)
    return ctx.makeImage()!
}

func squircle(_ rect: CGRect) -> CGPath {
    RoundedRectangle(cornerRadius: rect.width * 0.2237, style: .continuous).path(in: rect).cgPath
}

// macOS: 824 px shape on the 1024 canvas, 100 px gutter, drop shadow 10 px down, 10 px blur, 30% black.
func macMaster(_ art: CGImage) -> CGImage {
    let ctx = makeContext(Int(S), Int(S))
    let rect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = squircle(rect)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 10, color: rgb(0x000000, 0.3))
    ctx.addPath(shape)
    ctx.setFillColor(rgb(0x3D3AB4))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    ctx.draw(art, in: rect)
    ctx.drawLinearGradient(
        CGGradient(colorsSpace: sRGB, colors: [rgb(0xFFFFFF, 0.16), rgb(0xFFFFFF, 0)] as CFArray, locations: nil)!,
        start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.maxY - 12), options: [])
    ctx.restoreGState()
    return ctx.makeImage()!
}

func save(_ image: CGImage, _ name: String) {
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent(name))
}

func scaled(_ image: CGImage, _ px: Int) -> CGImage {
    let ctx = makeContext(px, px)
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: px, height: px))
    return ctx.makeImage()!
}

// MARK: Icon Composer document

func svgPath(_ path: CGPath) -> String {
    var d = ""
    func f(_ v: CGFloat) -> String { String(format: "%.2f", v) }
    path.applyWithBlock { e in
        let p = e.pointee.points
        switch e.pointee.type {
        case .moveToPoint: d += "M\(f(p[0].x)) \(f(p[0].y))"
        case .addLineToPoint: d += "L\(f(p[0].x)) \(f(p[0].y))"
        case .addQuadCurveToPoint: d += "Q\(f(p[0].x)) \(f(p[0].y)) \(f(p[1].x)) \(f(p[1].y))"
        case .addCurveToPoint: d += "C\(f(p[0].x)) \(f(p[0].y)) \(f(p[1].x)) \(f(p[1].y)) \(f(p[2].x)) \(f(p[2].y))"
        case .closeSubpath: d += "Z"
        @unknown default: break
        }
    }
    return d
}

func svg(_ body: String) -> String {
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1024\" height=\"1024\" viewBox=\"0 0 1024 1024\">\(body)</svg>\n"
}

func writeIconDocument() {
    let doc = root.appendingPathComponent("Lineup.icon")
    let assets = doc.appendingPathComponent("Assets")
    try? FileManager.default.removeItem(at: doc)
    try! FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
    let g = glyph
    let line = "<path fill=\"none\" stroke=\"#FFFFFF\" stroke-width=\"\(g.width)\" stroke-linecap=\"round\" stroke-linejoin=\"round\" d=\"\(svgPath(g.centerLine))\"/>"
    let dot = "<circle cx=\"\(g.dotCenter.x)\" cy=\"\(g.dotCenter.y)\" r=\"\(g.dotRadius)\" fill=\"#FF7A1A\"/>"
    try! svg(line).write(to: assets.appendingPathComponent("line.svg"), atomically: true, encoding: .utf8)
    try! svg(dot).write(to: assets.appendingPathComponent("apex.svg"), atomically: true, encoding: .utf8)
    let json = """
    {
      "fill-specializations" : [
        { "value" : { "linear-gradient" : [ "srgb:0.45490,0.44314,0.96078,1.00000", "srgb:0.23922,0.22745,0.70588,1.00000" ] } },
        { "appearance" : "dark", "value" : { "linear-gradient" : [ "srgb:0.10588,0.10980,0.16471,1.00000", "srgb:0.03137,0.03137,0.04706,1.00000" ] } }
      ],
      "groups" : [
        {
          "layers" : [
            {
              "fill-specializations" : [
                { "value" : { "solid" : "srgb:1.00000,0.47843,0.10196,1.00000" } },
                { "appearance" : "tinted", "value" : { "solid" : "extended-gray:0.55000,1.00000" } }
              ],
              "glass" : false,
              "image-name" : "apex.svg",
              "name" : "apex"
            }
          ],
          "shadow" : { "kind" : "none", "opacity" : 0.5 },
          "translucency" : { "enabled" : false, "value" : 0.5 }
        },
        {
          "layers" : [
            {
              "fill-specializations" : [
                { "value" : { "solid" : "srgb:1.00000,1.00000,1.00000,1.00000" } },
                { "appearance" : "dark", "value" : { "solid" : "srgb:0.56000,0.55000,1.00000,1.00000" } }
              ],
              "image-name" : "line.svg",
              "name" : "line"
            }
          ],
          "shadow" : { "kind" : "neutral", "opacity" : 0.5 },
          "translucency" : { "enabled" : false, "value" : 0.5 }
        }
      ],
      "supported-platforms" : { "circles" : [ "watchOS" ], "squares" : "shared" }
    }

    """
    try! json.write(to: doc.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)
}

// MARK: Preview sheet (y up)

func text(_ ctx: CGContext, _ string: String, at p: CGPoint, size: CGFloat, color: CGColor, weight: NSFont.Weight = .regular, centeredIn width: CGFloat? = nil) {
    let attr = NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: NSColor(cgColor: color)!])
    let lineRef = CTLineCreateWithAttributedString(attr)
    var x = p.x
    if let width { x += (width - CTLineGetTypographicBounds(lineRef, nil, nil, nil)) / 2 }
    ctx.textPosition = CGPoint(x: x, y: p.y)
    CTLineDraw(lineRef, ctx)
}

func icon(_ ctx: CGContext, _ image: CGImage, _ rect: CGRect, shadow: Bool = true) {
    let shape = squircle(rect)
    if shadow {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -rect.width * 0.03), blur: rect.width * 0.08, color: rgb(0x000000, 0.22))
        ctx.addPath(shape)
        ctx.setFillColor(rgb(0x202020))
        ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    ctx.draw(image, in: rect)
    ctx.restoreGState()
}

func tintedPreview(_ gray: CGImage, _ tint: CGColor) -> CGImage {
    let ctx = makeContext(Int(S), Int(S))
    let r = CGRect(x: 0, y: 0, width: S, height: S)
    ctx.draw(gray, in: r)
    ctx.setBlendMode(.multiply)
    ctx.setFillColor(tint)
    ctx.fill(r)
    return ctx.makeImage()!
}

func homeScreen(_ ctx: CGContext, _ frame: CGRect, wallpaper: [UInt32], placeholders: [UInt32], app: CGImage, labelColor: CGColor, caption: String, captionColor: CGColor) {
    let screen = CGPath(roundedRect: frame, cornerWidth: 56, cornerHeight: 56, transform: nil)
    ctx.saveGState()
    ctx.addPath(screen)
    ctx.clip()
    ctx.drawLinearGradient(gradient(wallpaper), start: CGPoint(x: frame.minX, y: frame.maxY), end: CGPoint(x: frame.maxX, y: frame.minY), options: [])
    let side: CGFloat = 120, gap = (frame.width - 4 * side) / 5
    for row in 0..<3 {
        for col in 0..<4 {
            let rect = CGRect(x: frame.minX + gap + CGFloat(col) * (side + gap), y: frame.maxY - 96 - side - CGFloat(row) * (side + 62), width: side, height: side)
            let isApp = row == 1 && col == 1
            if isApp {
                icon(ctx, app, rect)
                text(ctx, "Lineup", at: CGPoint(x: rect.minX, y: rect.minY - 30), size: 21, color: labelColor, weight: .medium, centeredIn: side)
            } else {
                ctx.addPath(squircle(rect))
                ctx.setFillColor(rgb(placeholders[(row * 4 + col) % placeholders.count]))
                ctx.fillPath()
                ctx.addPath(CGPath(roundedRect: CGRect(x: rect.midX - 32, y: rect.minY - 27, width: 64, height: 12), cornerWidth: 6, cornerHeight: 6, transform: nil))
                ctx.setFillColor(labelColor.copy(alpha: 0.35)!)
                ctx.fillPath()
            }
        }
    }
    ctx.restoreGState()
    text(ctx, caption, at: CGPoint(x: frame.minX, y: frame.minY - 40), size: 22, color: captionColor, weight: .medium)
}

func previewSheet(light: CGImage, dark: CGImage, tinted: CGImage, mac: CGImage) -> CGImage {
    let w = 2600, h = 1780
    let ctx = makeContext(w, h)
    ctx.setFillColor(rgb(0xF2F2F5))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let ink = rgb(0x1C1C1E), soft = rgb(0x6C6C72)

    text(ctx, "Lineup", at: CGPoint(x: 100, y: 1660), size: 44, color: ink, weight: .bold)
    text(ctx, "One line: flat water, the back of the wave, the curl closing on its apex.", at: CGPoint(x: 100, y: 1616), size: 22, color: soft)

    icon(ctx, light, CGRect(x: 100, y: 900, width: 640, height: 640))
    text(ctx, "iOS default, 1024 px master", at: CGPoint(x: 100, y: 852), size: 22, color: soft, weight: .medium)

    homeScreen(ctx, CGRect(x: 860, y: 900, width: 760, height: 640), wallpaper: [0xDCE9F7, 0xF7E6DA], placeholders: [0xFFFFFF, 0xF4F4F7, 0xE6ECF5, 0xFBEFE6], app: light, labelColor: rgb(0x1C1C1E), caption: "Light Home Screen", captionColor: soft)
    homeScreen(ctx, CGRect(x: 1740, y: 900, width: 760, height: 640), wallpaper: [0x10121C, 0x231A2A], placeholders: [0x2A2B33, 0x1F2027, 0x30313A, 0x25262D], app: dark, labelColor: rgb(0xFFFFFF), caption: "Dark Home Screen", captionColor: soft)

    let row: CGFloat = 440
    var x: CGFloat = 100
    for (image, name) in [(dark, "Dark"), (tinted, "Tinted (grayscale master)"), (tintedPreview(tinted, rgb(0x8B89FF)), "Tinted, indigo"), (tintedPreview(tinted, rgb(0xFF9A4D)), "Tinted, orange")] {
        icon(ctx, image, CGRect(x: x, y: row, width: 240, height: 240))
        text(ctx, name, at: CGPoint(x: x, y: row - 44), size: 22, color: soft, weight: .medium)
        x += 300
    }
    ctx.draw(mac, in: CGRect(x: x - 20, y: row - 30, width: 300, height: 300))
    text(ctx, "macOS (824 px shape, shadow)", at: CGPoint(x: x + 10, y: row - 44), size: 22, color: soft, weight: .medium)

    x += 400
    text(ctx, "Small sizes: 60, 40, 29 pt at 2x and at 1x", at: CGPoint(x: x, y: row + 290), size: 22, color: soft, weight: .medium)
    var sx = x
    for px in [120, 80, 58, 60, 40, 29] {
        icon(ctx, scaled(light, px * 2), CGRect(x: sx, y: row + 250 - CGFloat(px), width: CGFloat(px), height: CGFloat(px)), shadow: false)
        icon(ctx, scaled(dark, px * 2), CGRect(x: sx, y: row + 100 - CGFloat(px), width: CGFloat(px), height: CGFloat(px)), shadow: false)
        icon(ctx, scaled(tinted, px * 2), CGRect(x: sx, y: row - 50 - CGFloat(px), width: CGFloat(px), height: CGFloat(px)), shadow: false)
        sx += CGFloat(px) + 36
    }

    ctx.addPath(CGPath(roundedRect: CGRect(x: 100, y: 90, width: 2400, height: 150), cornerWidth: 40, cornerHeight: 40, transform: nil))
    ctx.setFillColor(rgb(0xE2E2E8))
    ctx.fillPath()
    var dx: CGFloat = 140
    for i in 0..<9 {
        if i == 4 {
            ctx.draw(mac, in: CGRect(x: dx - 14, y: 96, width: 138, height: 138))
        } else {
            ctx.addPath(squircle(CGRect(x: dx, y: 110, width: 110, height: 110)))
            ctx.setFillColor(rgb([0xFFFFFF, 0xD3D3DA, 0xC6CCD8][i % 3]))
            ctx.fillPath()
        }
        dx += 150
    }
    text(ctx, "macOS Dock", at: CGPoint(x: 1540, y: 152), size: 22, color: soft, weight: .medium)
    return ctx.makeImage()!
}

// MARK: Output

let lightImage = master(light), darkImage = master(dark), tintedImage = master(tinted)
let macImage = macMaster(lightImage)
save(lightImage, "lineup-ios-light-1024.png")
save(darkImage, "lineup-ios-dark-1024.png")
save(tintedImage, "lineup-ios-tinted-1024.png")
save(macImage, "lineup-macos-1024.png")
for px in [120, 60, 29] {
    let ctx = makeContext(px, px)
    ctx.addPath(squircle(CGRect(x: 0, y: 0, width: px, height: px)))
    ctx.clip()
    ctx.draw(lightImage, in: CGRect(x: 0, y: 0, width: px, height: px))
    save(ctx.makeImage()!, "small-\(px).png")
}
writeIconDocument()
save(previewSheet(light: lightImage, dark: darkImage, tinted: tintedImage, mac: macImage), "preview.png")
