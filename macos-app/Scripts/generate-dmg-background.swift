#!/usr/bin/env swift

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum DMGBackgroundError: Error, CustomStringConvertible {
    case failedToCreateContext
    case failedToRenderImage
    case failedToWritePNG(URL)
    case commandFailed(String, Int32, String)

    var description: String {
        switch self {
        case .failedToCreateContext:
            "Failed to create bitmap context."
        case .failedToRenderImage:
            "Failed to create CGImage from bitmap context."
        case let .failedToWritePNG(url):
            "Failed to write PNG to \(url.path)"
        case let .commandFailed(command, status, output):
            "Command '\(command)' failed (\(status)): \(output)"
        }
    }
}

func renderBackground(scale: CGFloat) throws -> CGImage {
    let widthPt: CGFloat = 640
    let heightPt: CGFloat = 400
    let pixelWidth = Int(widthPt * scale)
    let pixelHeight = Int(heightPt * scale)

    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil,
              width: pixelWidth,
              height: pixelHeight,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          )
    else {
        throw DMGBackgroundError.failedToCreateContext
    }

    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.setAllowsFontSmoothing(true)
    context.setShouldSmoothFonts(true)

    // Flip to top-left coordinate system (matching Finder icon coordinates) and apply scale.
    context.translateBy(x: 0, y: CGFloat(pixelHeight))
    context.scaleBy(x: scale, y: -scale)

    let nsContext = NSGraphicsContext(cgContext: context, flipped: true)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsContext

    // 1. Clean light canvas gradient
    let bgGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(colorSpace: colorSpace, components: [0.972, 0.974, 0.990, 1.0])!,
            CGColor(colorSpace: colorSpace, components: [0.925, 0.932, 0.962, 1.0])!
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    context.drawLinearGradient(
        bgGradient,
        start: CGPoint(x: widthPt / 2, y: 0),
        end: CGPoint(x: widthPt / 2, y: heightPt),
        options: []
    )

    // 2. Subtle radial brand accent glow matching FreeHarbor's dusk sky palette
    let glowGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(colorSpace: colorSpace, components: [0.45, 0.31, 0.62, 0.08])!,
            CGColor(colorSpace: colorSpace, components: [0.45, 0.31, 0.62, 0.0])!
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    context.drawRadialGradient(
        glowGradient,
        startCenter: CGPoint(x: 175, y: 182),
        startRadius: 0,
        endCenter: CGPoint(x: 175, y: 182),
        endRadius: 210,
        options: []
    )

    // 3. Soft drop-target frame behind the Applications folder on the right (x=465, y=182)
    let targetRect = CGRect(x: 465 - 70, y: 182 - 70, width: 140, height: 140)
    let targetPath = NSBezierPath(roundedRect: targetRect, xRadius: 26, yRadius: 26)
    NSColor(calibratedRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.45).setFill()
    targetPath.fill()

    targetPath.lineWidth = 1.75
    let dashPattern: [CGFloat] = [6, 5]
    targetPath.setLineDash(dashPattern, count: dashPattern.count, phase: 0)
    NSColor(calibratedRed: 0.38, green: 0.34, blue: 0.56, alpha: 0.28).setStroke()
    targetPath.stroke()

    // 4. Sleek centered arrow from FreeHarbor (x=175) to Applications (x=465) at y=182
    context.saveGState()
    let arrowY: CGFloat = 182
    let shaftStartX: CGFloat = 276
    let shaftEndX: CGFloat = 358
    let headSize: CGFloat = 13

    let arrowPath = CGMutablePath()
    arrowPath.move(to: CGPoint(x: shaftStartX, y: arrowY))
    arrowPath.addLine(to: CGPoint(x: shaftEndX, y: arrowY))
    arrowPath.move(to: CGPoint(x: shaftEndX - headSize, y: arrowY - headSize))
    arrowPath.addLine(to: CGPoint(x: shaftEndX, y: arrowY))
    arrowPath.addLine(to: CGPoint(x: shaftEndX - headSize, y: arrowY + headSize))

    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setLineWidth(3.5)
    context.addPath(arrowPath)
    context.replacePathWithStrokedPath()
    context.clip()

    let arrowGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(colorSpace: colorSpace, components: [0.35, 0.29, 0.62, 0.85])!,
            CGColor(colorSpace: colorSpace, components: [0.70, 0.30, 0.49, 0.85])!
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    context.drawLinearGradient(
        arrowGradient,
        start: CGPoint(x: shaftStartX, y: arrowY),
        end: CGPoint(x: shaftEndX + 4, y: arrowY),
        options: []
    )
    context.restoreGState()

    // 5. Title at the top
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center

    let titleAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 22, weight: .semibold),
        .foregroundColor: NSColor(calibratedRed: 0.13, green: 0.14, blue: 0.20, alpha: 0.92),
        .paragraphStyle: paragraph
    ]
    NSAttributedString(string: "Install FreeHarbor", attributes: titleAttributes)
        .draw(in: CGRect(x: 0, y: 38, width: widthPt, height: 32))

    // 6. Clean drag instruction at the bottom (below Finder's icon labels)
    let captionAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13, weight: .medium),
        .foregroundColor: NSColor(calibratedRed: 0.33, green: 0.35, blue: 0.44, alpha: 0.90),
        .paragraphStyle: paragraph
    ]
    NSAttributedString(string: "Drag FreeHarbor into Applications", attributes: captionAttributes)
        .draw(in: CGRect(x: 0, y: 344, width: widthPt, height: 22))

    NSGraphicsContext.restoreGraphicsState()

    guard let image = context.makeImage() else {
        throw DMGBackgroundError.failedToRenderImage
    }
    return image
}

func writePNG(_ image: CGImage, dpi: CGFloat, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw DMGBackgroundError.failedToWritePNG(url)
    }
    let properties: [CFString: Any] = [
        kCGImagePropertyDPIWidth: dpi,
        kCGImagePropertyDPIHeight: dpi
    ]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
        throw DMGBackgroundError.failedToWritePNG(url)
    }
}

func runTool(_ executable: String, arguments: [String]) throws {
    let process = Process()
    let outputPipe = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = outputPipe
    process.standardError = outputPipe
    try process.run()
    let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    if process.terminationStatus != 0 {
        let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        throw DMGBackgroundError.commandFailed(
            ([executable] + arguments).joined(separator: " "),
            process.terminationStatus,
            output
        )
    }
}

func main() throws {
    let scriptURL = URL(fileURLWithPath: #filePath).standardizedFileURL
    let rootDir = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
    let resourcesDir = rootDir.appendingPathComponent("Resources", isDirectory: true)

    let outputTIFF: URL
    if let explicit = CommandLine.arguments.dropFirst().first, !explicit.isEmpty {
        outputTIFF = URL(fileURLWithPath: explicit).standardizedFileURL
    }
    else {
        outputTIFF = resourcesDir.appendingPathComponent("DMGBackground.tiff")
    }

    let fileManager = FileManager.default
    let tempDir = fileManager.temporaryDirectory
        .appendingPathComponent("FreeHarborDMGBackground-\(UUID().uuidString)", isDirectory: true)
    try fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: tempDir) }

    let png1x = tempDir.appendingPathComponent("background.png")
    let png2x = tempDir.appendingPathComponent("background@2x.png")

    try writePNG(try renderBackground(scale: 1.0), dpi: 72, to: png1x)
    try writePNG(try renderBackground(scale: 2.0), dpi: 144, to: png2x)

    try runTool("/usr/bin/tiffutil", arguments: [
        "-cathidpicheck",
        png1x.path,
        png2x.path,
        "-out", outputTIFF.path
    ])
    print("Generated HiDPI DMG background: \(outputTIFF.path)")
}

do {
    try main()
}
catch {
    fputs("Error: \(error)\n", stderr)
    exit(1)
}
