import CryptoKit
import Foundation

/// Puts a newer release in this app's place, so nobody has to download the
/// disk image and drag the app over again. The disk image must match the
/// SHA-256 GitHub lists for it, and the app inside must be this app (same
/// bundle identifier) at the release's version with its code seal unbroken.
/// The swap itself waits until the running app has quit. Anything that
/// doesn't add up throws and leaves the installed app as it was.
enum UpdateInstaller {
    enum Failure: Error {
        case download, checksum, mount, wrongApp, copy, swap
    }

    /// Whether the app at `app` can be swapped where it stands: not when it
    /// runs from the disk image or from macOS's translocated (read-only)
    /// copy, nor from a folder this user can't write to.
    static func canReplace(_ app: URL) -> Bool {
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/") else { return false }
        let files = FileManager.default
        return files.isWritableFile(atPath: app.path)
            && files.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    /// Downloads the release's disk image, checks it and leaves its app,
    /// checked too, in a temporary folder on `target`'s volume, ready to swap.
    static func fetch(_ download: UpdateChecker.Download, version: String, identifier: String,
                      beside target: URL) async throws -> URL {
        var request = URLRequest(url: download.url, timeoutInterval: 60)
        request.setValue("Vinyl33", forHTTPHeaderField: "User-Agent")
        guard let (file, response) = try? await URLSession.shared.download(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { throw Failure.download }
        defer { try? FileManager.default.removeItem(at: file) }
        guard (try? sha256(of: file)) == download.sha256 else { throw Failure.checksum }
        return try stage(file, beside: target, identifier: identifier, version: version)
    }

    /// The file's SHA-256, in lowercase hex.
    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Opens the disk image and copies its app into a temporary folder on
    /// `target`'s volume (so the swap is a rename), under `target`'s name.
    /// An app that isn't `identifier` at `version`, or whose seal is broken,
    /// is thrown away.
    static func stage(_ dmg: URL, beside target: URL, identifier: String, version: String) throws -> URL {
        let files = FileManager.default
        let mount = files.temporaryDirectory.appendingPathComponent("Vinyl33-\(UUID().uuidString)")
        do { try files.createDirectory(at: mount, withIntermediateDirectories: true) } catch { throw Failure.mount }
        defer { try? files.removeItem(at: mount) }
        guard run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen",
                                       "-mountpoint", mount.path])
        else { throw Failure.mount }
        defer { run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }

        guard let source = try? files.contentsOfDirectory(at: mount, includingPropertiesForKeys: nil)
            .first(where: { $0.pathExtension == "app" })
        else { throw Failure.wrongApp }
        guard let folder = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                          appropriateFor: target, create: true)
        else { throw Failure.copy }
        let staged = folder.appendingPathComponent(target.lastPathComponent)
        do { try files.copyItem(at: source, to: staged) } catch {
            try? files.removeItem(at: folder)
            throw Failure.copy
        }
        guard verify(staged, identifier: identifier, version: version) else {
            try? files.removeItem(at: folder)
            throw Failure.wrongApp
        }
        return staged
    }

    /// Whether the bundle is `identifier` at `version` ("1.2" is "1.2.0")
    /// and nothing in it has changed since it was signed.
    static func verify(_ app: URL, identifier: String, version: String) -> Bool {
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == identifier,
              let found = info["CFBundleShortVersionString"] as? String,
              !UpdateChecker.isNewer(found, than: version), !UpdateChecker.isNewer(version, than: found)
        else { return false }
        return run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
    }

    /// Run by /bin/sh with: the app's process ID, the staged app, the
    /// installed app, 1 to open it afterwards. Waits (up to 30 s) for the app
    /// to quit, moves the installed app aside and the staged one in, and puts
    /// the old one back if that fails. The staging folder is cleared either way.
    private static let swapScript = """
        pid="$1"; new="$2"; app="$3"; relaunch="$4"
        stage="$(dirname "$new")"; old="$stage/old.app"
        tries=0
        while kill -0 "$pid" 2>/dev/null; do
            tries=$((tries + 1))
            if [ "$tries" -gt 300 ]; then rm -rf "$stage"; exit 1; fi
            sleep 0.1
        done
        status=0
        if mv "$app" "$old"; then
            if ! mv "$new" "$app"; then mv "$old" "$app"; status=1; fi
        else
            status=1
        fi
        rm -rf "$stage"
        if [ "$relaunch" = 1 ]; then open "$app"; fi
        exit "$status"
        """

    /// Starts the swap of `staged` for `target`; it happens once the process
    /// `pid` has gone, so quit right after. The returned process outlives
    /// this app.
    @discardableResult
    static func swap(staged: URL, target: URL, waitingFor pid: Int32, relaunch: Bool) throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", swapScript, "sh", String(pid), staged.path, target.path, relaunch ? "1" : "0"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw Failure.swap }
        return process
    }

    @discardableResult
    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
