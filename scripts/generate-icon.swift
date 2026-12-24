#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-path.icns>\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let fm = FileManager.default
try fm.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )
    guard let rep else { return nil }
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // Outer subtle rounded macOS squircle background.
    let inset = s * 0.08
    let cardRect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = s * 0.18
    let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)

    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.96, green: 0.98, blue: 1.00, alpha: 1.0),
        NSColor(calibratedRed: 0.87, green: 0.92, blue: 0.98, alpha: 1.0)
    ])
    gradient?.draw(in: bgPath, angle: -90)

    NSColor(calibratedRed: 0.12, green: 0.45, blue: 0.78, alpha: 0.30).setStroke()
    bgPath.lineWidth = max(1, s * 0.015)
    bgPath.stroke()

    // Inner chart box matching the Task Manager mini-graph icon.
    let chartPadX = s * 0.18
    let chartPadBottom = s * 0.22
    let chartW = s - chartPadX * 2
    let chartH = s * 0.56
    let chartRect = NSRect(x: chartPadX, y: chartPadBottom, width: chartW, height: chartH)
    let innerPath = NSBezierPath(roundedRect: chartRect, xRadius: s * 0.06, yRadius: s * 0.06)
    NSColor(calibratedRed: 0.08, green: 0.48, blue: 0.78, alpha: 0.12).setFill()
    innerPath.fill()

    // Grid lines
    NSColor(calibratedRed: 0.08, green: 0.48, blue: 0.78, alpha: 0.20).setStroke()
    let grid = NSBezierPath()
    grid.lineWidth = max(0.5, s * 0.008)
    for i in 1..<4 {
        let gy = chartRect.minY + (chartRect.height / 4.0) * CGFloat(i)
        grid.move(to: NSPoint(x: chartRect.minX, y: gy))
        grid.line(to: NSPoint(x: chartRect.maxX, y: gy))
    }
    grid.stroke()

    // Pulse waveform fill + stroke.
    let points: [(CGFloat, CGFloat)] = [
        (0.00, 0.28), (0.16, 0.28), (0.28, 0.56), (0.38, 0.18),
        (0.50, 0.84), (0.62, 0.22), (0.72, 0.62), (0.82, 0.32), (1.00, 0.32)
    ]

    let fillPath = NSBezierPath()
    let linePath = NSBezierPath()
    for (idx, pt) in points.enumerated() {
        let p = NSPoint(
            x: chartRect.minX + chartRect.width * pt.0,
            y: chartRect.minY + chartRect.height * pt.1
        )
        if idx == 0 {
            linePath.move(to: p)
            fillPath.move(to: NSPoint(x: chartRect.minX, y: chartRect.minY))
            fillPath.line(to: p)
        } else {
            linePath.line(to: p)
            fillPath.line(to: p)
        }
    }
    fillPath.line(to: NSPoint(x: chartRect.maxX, y: chartRect.minY))
    fillPath.close()

    NSColor(calibratedRed: 0.06, green: 0.50, blue: 0.82, alpha: 0.35).setFill()
    fillPath.fill()

    NSColor(calibratedRed: 0.02, green: 0.42, blue: 0.78, alpha: 1.0).setStroke()
    linePath.lineWidth = max(1.2, s * 0.042)
    linePath.lineJoinStyle = .round
    linePath.lineCapStyle = .round
    linePath.stroke()

    // Crisp inner border
    NSColor(calibratedRed: 0.05, green: 0.42, blue: 0.76, alpha: 0.55).setStroke()
    innerPath.lineWidth = max(1, s * 0.018)
    innerPath.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

// Standard macOS ICNS PNG chunk types paired with pixel dimensions.
let icnsEntries: [(String, Int)] = [
    ("icp4", 16),   // 16x16
    ("ic11", 32),   // 16x16@2x
    ("icp5", 32),   // 32x32
    ("ic12", 64),   // 32x32@2x
    ("ic07", 128),  // 128x128
    ("ic13", 256),  // 128x128@2x
    ("ic08", 256),  // 256x256
    ("ic14", 512),  // 256x256@2x
    ("ic09", 512),  // 512x512
    ("ic10", 1024)  // 512x512@2x
]

func appendBigEndian(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

var body = Data()
for (ostype, px) in icnsEntries {
    guard let png = renderIcon(size: px) else { continue }
    body.append(contentsOf: ostype.utf8.prefix(4))
    appendBigEndian(UInt32(8 + png.count), to: &body)
    body.append(png)
}

var icns = Data("icns".utf8)
appendBigEndian(UInt32(8 + body.count), to: &icns)
icns.append(body)
try icns.write(to: outputURL)

