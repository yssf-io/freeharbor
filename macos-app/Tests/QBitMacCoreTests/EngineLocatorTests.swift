import Foundation
import QBitMacCore
import XCTest

final class EngineLocatorTests: XCTestCase {
    func testBundledResourcesEngineAndPluginsTakePriorityOverDevFallback() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let appBundle = root.appendingPathComponent("FreeHarbor.app", isDirectory: true)
        let resources = appBundle.appendingPathComponent("Contents/Resources", isDirectory: true)
        let bundledBinary = resources.appendingPathComponent("engine/qbittorrent-nox")
        let bundledPlugins = resources.appendingPathComponent("engine/plugins", isDirectory: true)
        let devBinary = root.appendingPathComponent("build/qbittorrent-nox.app/Contents/MacOS/qbittorrent-nox")

        try createExecutable(at: bundledBinary)
        try createExecutable(at: devBinary)
        try FileManager.default.createDirectory(
            at: bundledPlugins.appendingPathComponent("tls", isDirectory: true),
            withIntermediateDirectories: true
        )

        let locator = EngineLocator(
            environment: [:],
            bundleURL: appBundle,
            resourceURL: resources,
            developmentBinaryURL: devBinary
        )
        let config = try locator.locate(profileURL: root, port: 8080)

        XCTAssertTrue(config.isBundled)
        XCTAssertEqual(config.binaryURL, bundledBinary.standardizedFileURL)
        XCTAssertEqual(config.qtPluginURL, bundledPlugins.standardizedFileURL)
    }

    func testBundledHelpersEngineIsSupported() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let appBundle = root.appendingPathComponent("FreeHarbor.app", isDirectory: true)
        let resources = appBundle.appendingPathComponent("Contents/Resources", isDirectory: true)
        let helperBinary = appBundle.appendingPathComponent("Contents/Helpers/qbittorrent-nox")
        let bundledPlugins = resources.appendingPathComponent("engine/plugins", isDirectory: true)
        let devBinary = root.appendingPathComponent("build/qbittorrent-nox.app/Contents/MacOS/qbittorrent-nox")

        try createExecutable(at: helperBinary)
        try createExecutable(at: devBinary)
        try FileManager.default.createDirectory(
            at: bundledPlugins.appendingPathComponent("tls", isDirectory: true),
            withIntermediateDirectories: true
        )

        let locator = EngineLocator(
            environment: [:],
            bundleURL: appBundle,
            resourceURL: resources,
            developmentBinaryURL: devBinary
        )
        let config = try locator.locate(profileURL: root, port: 8080)

        XCTAssertTrue(config.isBundled)
        XCTAssertEqual(config.binaryURL, helperBinary.standardizedFileURL)
        XCTAssertEqual(config.qtPluginURL, bundledPlugins.standardizedFileURL)
    }

    func testFallsBackToDevBinaryWhenBundledEngineIsAbsent() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let appBundle = root.appendingPathComponent("FreeHarbor.app", isDirectory: true)
        let resources = appBundle.appendingPathComponent("Contents/Resources", isDirectory: true)
        let devBinary = root.appendingPathComponent("build/qbittorrent-nox.app/Contents/MacOS/qbittorrent-nox")
        let customPlugins = root.appendingPathComponent("qt/plugins", isDirectory: true)

        try createExecutable(at: devBinary)
        try FileManager.default.createDirectory(
            at: customPlugins.appendingPathComponent("tls", isDirectory: true),
            withIntermediateDirectories: true
        )

        let locator = EngineLocator(
            environment: ["QBT_QT_PLUGIN_PATH": customPlugins.path],
            bundleURL: appBundle,
            resourceURL: resources,
            developmentBinaryURL: devBinary
        )
        let config = try locator.locate(profileURL: root, port: 8080)

        XCTAssertFalse(config.isBundled)
        XCTAssertEqual(config.binaryURL, devBinary.standardizedFileURL)
        XCTAssertEqual(config.qtPluginURL, customPlugins.standardizedFileURL)
    }

    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("FreeHarborLocatorTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func createExecutable(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }
}
