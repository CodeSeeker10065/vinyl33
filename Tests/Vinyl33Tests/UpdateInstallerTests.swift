import Foundation
import Testing
@testable import Vinyl33

@Suite struct UpdateReleaseTests {
    private let page = "https://github.com/CodeSeeker10065/vinyl33/releases/tag/v1.2.0"
    private let dmg = "https://github.com/CodeSeeker10065/vinyl33/releases/download/v1.2.0/Vinyl33-1.2.0.dmg"
    private let sha = String(repeating: "ab", count: 32)

    private func release(assets: [[String: Any]]) -> UpdateChecker.Release? {
        UpdateChecker.release(from: ["tag_name": "v1.2.0", "html_url": page, "assets": assets])
    }

    @Test func readsTheDiskImageAndItsChecksum() {
        let found = release(assets: [
            ["name": "notes.txt", "browser_download_url": "https://github.com/x/notes.txt", "digest": "sha256:\(sha)"],
            ["name": "Vinyl33-1.2.0.dmg", "browser_download_url": dmg, "digest": "sha256:\(sha.uppercased())"],
        ])
        #expect(found?.version == "1.2.0")
        #expect(found?.page.absoluteString == page)
        #expect(found?.download == UpdateChecker.Download(url: URL(string: dmg)!, sha256: sha))
    }

    @Test func aDiskImageWithNoChecksumIsNotInstalled() {
        #expect(release(assets: [["name": "Vinyl33-1.2.0.dmg", "browser_download_url": dmg]])?.download == nil)
        for digest in ["", "sha256:abc", "md5:\(sha)", "sha256:" + String(repeating: "zz", count: 32)] {
            let found = release(assets: [["name": "Vinyl33-1.2.0.dmg", "browser_download_url": dmg, "digest": digest]])
            #expect(found?.version == "1.2.0")
            #expect(found?.download == nil)
        }
    }

    @Test func onlyADiskImageFromGitHubCounts() {
        for (name, url) in [
            ("Vinyl33-1.2.0.zip", "https://github.com/CodeSeeker10065/vinyl33/releases/download/v1.2.0/Vinyl33-1.2.0.zip"),
            ("Vinyl33-1.2.0.dmg", "http://github.com/CodeSeeker10065/vinyl33/releases/download/v1.2.0/Vinyl33-1.2.0.dmg"),
            ("Vinyl33-1.2.0.dmg", "https://example.com/Vinyl33-1.2.0.dmg"),
        ] {
            let found = release(assets: [["name": name, "browser_download_url": url, "digest": "sha256:\(sha)"]])
            #expect(found?.download == nil)
        }
    }

    @Test func aReleaseWithNoAssetsStillShows() {
        let found = UpdateChecker.release(from: ["tag_name": "1.2.0", "html_url": page])
        #expect(found == UpdateChecker.Release(version: "1.2.0", page: URL(string: page)!))
        #expect(UpdateChecker.release(from: ["html_url": page]) == nil)
    }
}

@Suite struct UpdateProgressTests {
    private typealias Step = UpdateInstaller.Step

    @Test func theDownloadMovesOnThenChecks() {
        var step: Step? = .downloading(nil)
        for heard in [Step.downloading(0.1), .downloading(0.55), .downloading(1), .checking] {
            step = UpdateChecker.step(step, then: heard)
            #expect(step == heard)
        }
    }

    @Test func lateReportsDoNotGoBack() {
        #expect(UpdateChecker.step(.downloading(0.6), then: .downloading(0.4)) == .downloading(0.6))
        #expect(UpdateChecker.step(.downloading(0.6), then: .downloading(nil)) == .downloading(0.6))
        #expect(UpdateChecker.step(.checking, then: .downloading(0.9)) == .checking)
        #expect(UpdateChecker.step(.checking, then: .downloading(nil)) == .checking)
    }

    @Test func aFinishedOrFailedInstallStaysGone() {
        #expect(UpdateChecker.step(nil, then: .downloading(0.5)) == nil)
        #expect(UpdateChecker.step(nil, then: .checking) == nil)
    }

    @Test func labels() {
        #expect(UpdateChecker.label(.downloading(nil)) == "Downloading…")
        #expect(UpdateChecker.label(.downloading(0)) == "Downloading 0%")
        #expect(UpdateChecker.label(.downloading(0.427)) == "Downloading 42%")
        #expect(UpdateChecker.label(.downloading(1)) == "Downloading 100%")
        #expect(UpdateChecker.label(.checking) == "Installing…")
    }
}

@Suite struct UpdateInstallerTests {
    private let files = FileManager.default
    private let identifier = "com.example.vinyl33.tests"

    private func folder() throws -> URL {
        let url = files.temporaryDirectory.appendingPathComponent("Vinyl33Tests-\(UUID().uuidString)")
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    private func run(_ tool: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    /// A small signed app bundle, as build-app.sh makes one.
    private func makeApp(named name: String = "Fake.app", in folder: URL, identifier: String? = nil,
                         version: String) throws -> URL {
        let app = folder.appendingPathComponent(name)
        let macOS = app.appendingPathComponent("Contents/MacOS")
        try files.createDirectory(at: macOS, withIntermediateDirectories: true)
        try files.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: macOS.appendingPathComponent("Fake"))
        let info: NSDictionary = [
            "CFBundleExecutable": "Fake",
            "CFBundleIdentifier": identifier ?? self.identifier,
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": version,
        ]
        try info.write(to: app.appendingPathComponent("Contents/Info.plist"))
        #expect(try run("/usr/bin/codesign", ["--force", "--sign", "-", app.path]) == 0)
        return app
    }

    /// A plain folder standing in for an app: the swap only moves folders.
    private func makeFolder(_ url: URL, holding name: String) throws {
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        try Data().write(to: url.appendingPathComponent(name))
    }

    @Test func sha256OfAFile() throws {
        let folder = try folder()
        defer { try? files.removeItem(at: folder) }
        let file = folder.appendingPathComponent("abc")
        try Data("abc".utf8).write(to: file)
        #expect(try UpdateInstaller.sha256(of: file)
            == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test func anAppInAWritableFolderCanBeReplaced() throws {
        let folder = try folder()
        defer {
            try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            try? files.removeItem(at: folder)
        }
        let app = folder.appendingPathComponent("Fake.app")
        try files.createDirectory(at: app, withIntermediateDirectories: true)
        #expect(UpdateInstaller.canReplace(app))
        // Not an app bundle (swift run, the test runner).
        #expect(!UpdateInstaller.canReplace(folder))
        // macOS's translocated copy of an app opened straight from its download.
        #expect(!UpdateInstaller.canReplace(
            URL(fileURLWithPath: "/private/var/folders/ab/T/AppTranslocation/1234/d/Fake.app")))
        // A folder this user can't write to.
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        #expect(!UpdateInstaller.canReplace(app))
    }

    @Test func onlyThisAppAtTheReleasesVersionChecksOut() throws {
        let folder = try folder()
        defer { try? files.removeItem(at: folder) }
        let app = try makeApp(in: folder, version: "1.2.0")
        #expect(UpdateInstaller.verify(app, identifier: identifier, version: "1.2.0"))
        #expect(UpdateInstaller.verify(app, identifier: identifier, version: "1.2"))
        #expect(!UpdateInstaller.verify(app, identifier: identifier, version: "1.2.1"))
        #expect(!UpdateInstaller.verify(app, identifier: identifier, version: "1.1.9"))
        #expect(!UpdateInstaller.verify(app, identifier: "com.example.other", version: "1.2.0"))
        #expect(!UpdateInstaller.verify(folder, identifier: identifier, version: "1.2.0"))
    }

    @Test func anAppChangedAfterSigningDoesNotCheckOut() throws {
        let folder = try folder()
        defer { try? files.removeItem(at: folder) }
        let app = try makeApp(in: folder, version: "1.2.0")
        let resources = app.appendingPathComponent("Contents/Resources")
        try files.createDirectory(at: resources, withIntermediateDirectories: true)
        try Data("added".utf8).write(to: resources.appendingPathComponent("extra.txt"))
        #expect(!UpdateInstaller.verify(app, identifier: identifier, version: "1.2.0"))
    }

    @Test func stagesTheAppFromADiskImage() throws {
        let folder = try folder()
        defer { try? files.removeItem(at: folder) }
        // The disk image as build-app.sh --dmg lays it out.
        let source = folder.appendingPathComponent("image")
        try files.createDirectory(at: source, withIntermediateDirectories: true)
        _ = try makeApp(in: source, version: "1.2.0")
        try files.createSymbolicLink(at: source.appendingPathComponent("Applications"),
                                     withDestinationURL: URL(fileURLWithPath: "/Applications"))
        let dmg = folder.appendingPathComponent("Fake-1.2.0.dmg")
        #expect(try run("/usr/bin/hdiutil", ["create", "-volname", "Fake", "-srcfolder", source.path,
                                             "-fs", "HFS+", "-format", "UDZO", dmg.path]) == 0)
        let target = folder.appendingPathComponent("Installed.app")

        let staged = try UpdateInstaller.stage(dmg, beside: target, identifier: identifier, version: "1.2.0")
        defer { try? files.removeItem(at: staged.deletingLastPathComponent()) }
        #expect(staged.lastPathComponent == "Installed.app")
        #expect(UpdateInstaller.verify(staged, identifier: identifier, version: "1.2.0"))

        // Not the version the release promised: nothing staged.
        #expect(throws: UpdateInstaller.Failure.wrongApp) {
            try UpdateInstaller.stage(dmg, beside: target, identifier: identifier, version: "1.3.0")
        }
        // Not a disk image at all.
        let junk = folder.appendingPathComponent("junk.dmg")
        try Data("not a disk image".utf8).write(to: junk)
        #expect(throws: UpdateInstaller.Failure.mount) {
            try UpdateInstaller.stage(junk, beside: target, identifier: identifier, version: "1.2.0")
        }
    }

    @Test func swapsTheStagedAppInOnceTheAppHasQuit() throws {
        let folder = try folder()
        defer { try? files.removeItem(at: folder) }
        let target = folder.appendingPathComponent("Installed.app")
        let staging = folder.appendingPathComponent("staging")
        let staged = staging.appendingPathComponent("Installed.app")
        try makeFolder(target, holding: "old")
        try makeFolder(staged, holding: "new")

        // The "app": still running for a second.
        let app = Process()
        app.executableURL = URL(fileURLWithPath: "/bin/sleep")
        app.arguments = ["1"]
        try app.run()
        let swap = try UpdateInstaller.swap(staged: staged, target: target,
                                            waitingFor: app.processIdentifier, relaunch: false)
        Thread.sleep(forTimeInterval: 0.4)
        #expect(swap.isRunning)
        #expect(files.fileExists(atPath: target.appendingPathComponent("old").path))

        app.waitUntilExit()
        swap.waitUntilExit()
        #expect(swap.terminationStatus == 0)
        #expect(files.fileExists(atPath: target.appendingPathComponent("new").path))
        #expect(!files.fileExists(atPath: target.appendingPathComponent("old").path))
        #expect(!files.fileExists(atPath: staging.path))
    }

    @Test func aFailedSwapPutsTheOldAppBack() throws {
        let folder = try folder()
        defer { try? files.removeItem(at: folder) }
        let target = folder.appendingPathComponent("Installed.app")
        let staging = folder.appendingPathComponent("staging")
        try makeFolder(target, holding: "old")
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        // The staged app has gone missing; the "app" has already quit.
        let finished = Process()
        finished.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try finished.run()
        finished.waitUntilExit()

        let swap = try UpdateInstaller.swap(staged: staging.appendingPathComponent("Installed.app"),
                                            target: target, waitingFor: finished.processIdentifier,
                                            relaunch: false)
        swap.waitUntilExit()
        #expect(swap.terminationStatus == 1)
        #expect(files.fileExists(atPath: target.appendingPathComponent("old").path))
        #expect(!files.fileExists(atPath: staging.path))
    }
}
