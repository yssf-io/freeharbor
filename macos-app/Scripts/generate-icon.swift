#!/usr/bin/env swift

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum IconGeneratorError: Error, CustomStringConvertible {
    case masterArtworkNotFound([String])
    case failedToLoadImage(URL)
    case failedToCreateContext
    case failedToRenderImage
    case failedToWritePNG(URL)
    case commandFailed(String, Int32, String)

    var description: String {
        switch self {
        case let .masterArtworkNotFound(paths):
            "Master artwork not found. Checked: \(paths.joined(separator: ", "))"
        case let .failedToLoadImage(url):
            "Failed to load image from \(url.path)"
        case .failedToCreateContext:
            "Failed to create CoreGraphics bitmap context."
        case .failedToRenderImage:
            "Failed to render 1024x1024 icon image."
        case let .failedToWritePNG(url):
            "Failed to write PNG image to \(url.path)"
        case let .commandFailed(command, status, output):
            "Command '\(command)' failed with status \(status): \(output)"
        }
    }
}

func resolveMasterArtworkURL(rootDir: URL, explicitPath: String?) throws -> URL {
    let fileManager = FileManager.default
    if let explicitPath, !explicitPath.isEmpty {
        let url = URL(fileURLWithPath: explicitPath).standardizedFileURL
        guard fileManager.fileExists(atPath: url.path) else {
            throw IconGeneratorError.masterArtworkNotFound([url.path])
        }
        return url
    }

    let candidates = [
        rootDir.appendingPathComponent("Resources/AppIconMaster.png"),
        rootDir.appendingPathComponent("Resources/AppIconMaster.jpeg"),
        rootDir.appendingPathComponent("Resources/AppIconMaster.jpg"),
        rootDir.appendingPathComponent("Assets/AppIconMaster.png"),
        rootDir.appendingPathComponent("Assets/AppIconMaster.jpeg")
    ]
    if let match = candidates.first(where: { fileManager.fileExists(atPath: $0.path) }) {
        return match
    }
    throw IconGeneratorError.masterArtworkNotFound(candidates.map(\.path))
}

func loadCGImage(from url: URL) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
        throw IconGeneratorError.failedToLoadImage(url)
    }
    return image
}

func renderMacOSIcon(from masterImage: CGImage) throws -> CGImage {
    let canvasSize = 1024
    let iconSize: CGFloat = 824
    let inset: CGFloat = (CGFloat(canvasSize) - iconSize) / 2 // 100 px on each side
    let iconRect = CGRect(x: inset, y: inset, width: iconSize, height: iconSize)
    let cornerRadius = iconSize * 0.2237 // ~184.33 px continuous macOS squircle radius

    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil,
              width: canvasSize,
              height: canvasSize,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          )
    else {
        throw IconGeneratorError.failedToCreateContext
    }

    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.interpolationQuality = .high

    // Clear transparent canvas
    context.clear(CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize))

    // Native Apple continuous-corner squircle path
    let squirclePath = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        .path(in: iconRect)
        .cgPath

    // Render artwork clipped to squircle inside a transparency layer so the drop shadow
    // is cast directly from the anti-aliased squircle alpha with no dark edge fringe.
    context.saveGState()
    let shadowColor = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.30])!
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: shadowColor)
    context.beginTransparencyLayer(auxiliaryInfo: nil)

    context.saveGState()
    context.addPath(squirclePath)
    context.clip()

    // Aspect-fill center crop if the master artwork is non-square
    let srcWidth = CGFloat(masterImage.width)
    let srcHeight = CGFloat(masterImage.height)
    let scale = max(iconSize / srcWidth, iconSize / srcHeight)
    let drawWidth = srcWidth * scale
    let drawHeight = srcHeight * scale
    let drawRect = CGRect(
        x: iconRect.midX - drawWidth / 2,
        y: iconRect.midY - drawHeight / 2,
        width: drawWidth,
        height: drawHeight
    )
    context.draw(masterImage, in: drawRect)

    // Subtle 1px inner highlight along the squircle perimeter to match native macOS icons
    context.addPath(squirclePath)
    context.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.14])!)
    context.setLineWidth(2.0)
    context.strokePath()

    context.restoreGState()
    context.endTransparencyLayer()
    context.restoreGState()

    guard let output = context.makeImage() else {
        throw IconGeneratorError.failedToRenderImage
    }
    return output
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw IconGeneratorError.failedToWritePNG(url)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw IconGeneratorError.failedToWritePNG(url)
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
        throw IconGeneratorError.commandFailed(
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

    let args = Array(CommandLine.arguments.dropFirst())
    let masterURL = try resolveMasterArtworkURL(rootDir: rootDir, explicitPath: args.first)
    let outputPNGURL = resourcesDir.appendingPathComponent("AppIcon.png")
    let outputICNSURL = resourcesDir.appendingPathComponent("AppIcon.icns")

    print("Master artwork: \(masterURL.path)")
    let masterImage = try loadCGImage(from: masterURL)
    let iconImage = try renderMacOSIcon(from: masterImage)
    try writePNG(iconImage, to: outputPNGURL)
    print("Generated 1024x1024 icon PNG: \(outputPNGURL.path)")

    let fileManager = FileManager.default
    let tempDir = fileManager.temporaryDirectory
        .appendingPathComponent("FreeHarborIcon-\(UUID().uuidString)", isDirectory: true)
    let iconsetDir = tempDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
    try fileManager.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: tempDir) }

    let sizes: [(name: String, pixels: Int)] = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024)
    ]

    for entry in sizes {
        let dest = iconsetDir.appendingPathComponent(entry.name)
        if entry.pixels == 1024 {
            try fileManager.copyItem(at: outputPNGURL, to: dest)
        }
        else {
            try runTool("/usr/bin/sips", arguments: [
                "-z", "\(entry.pixels)", "\(entry.pixels)",
                outputPNGURL.path,
                "--out", dest.path
            ])
        }
    }

    try runTool("/usr/bin/iconutil", arguments: [
        "-c", "icns",
        iconsetDir.path,
        "-o", outputICNSURL.path
    ])
    print("Generated macOS AppIcon.icns: \(outputICNSURL.path)")
}

do {
    try main()
}
catch {
    fputs("Error: \(error)\n", stderr)
    exit(1)
}
