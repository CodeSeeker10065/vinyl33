import AppKit
import UniformTypeIdentifiers

/// File → Export Shelf… / Import Shelf…: the shelf as a JSON file, to keep
/// a copy or carry it to another Mac. Importing only ever adds records.
enum ShelfTransfer {
    static let app = "Vinyl 33⅓"
    /// Raised when the file changes in a way an older app couldn't read.
    static let format = 1

    struct File: Codable {
        var app: String
        var format: Int
        var exportedAt: Date
        var records: [ShelfRecord]
        /// What friends sent, apart from the rest: an app from before that
        /// was kept leaves them out and takes the others, rather than take
        /// them for mixtapes with the note gone.
        var friends: [ShelfRecord]? = nil
    }

    enum Failure: Error, Equatable {
        /// Not an exported shelf (nor a shelf.json copied out of the app's folder).
        case notAShelf
        /// Exported by a newer Vinyl 33⅓ in a format this one doesn't know.
        case newer(Int)
    }

    static func export(_ records: [ShelfRecord], friends: [ShelfRecord] = [], at date: Date = .now) throws -> Data {
        let file = File(app: app, format: format, exportedAt: date,
                        records: records.filter { $0.fromLibrary != true },
                        friends: friends.isEmpty ? nil : friends)
        return try ShelfStore.coder().0.encode(file)
    }

    /// The records in an exported shelf. A plain shelf.json (the app's own
    /// file, copied from another Mac) is taken too.
    static func records(from data: Data) throws(Failure) -> [ShelfRecord] {
        let decoder = ShelfStore.coder().1
        if let file = try? decoder.decode(File.self, from: data) {
            guard file.app == app else { throw .notAShelf }
            guard file.format <= format else { throw .newer(file.format) }
            return file.records + (file.friends ?? [])
        }
        if let records = try? decoder.decode([ShelfRecord].self, from: data) { return records }
        throw .notAShelf
    }

    /// `incoming` filed onto `records` one by one as Keep files them
    /// (`ShelfStore.file`): a record already on the shelf is left as it is,
    /// a song already on a shelved album isn't added again, and an album
    /// takes in the songs from it that are on as singles. Nothing else is
    /// taken off. Returns the shelf and how many records were added.
    static func merge(_ incoming: [ShelfRecord], into records: [ShelfRecord]) -> (records: [ShelfRecord], added: Int) {
        var merged = records
        var added = 0
        for var record in incoming {
            record.fromLibrary = nil
            if ShelfStore.file(record, into: &merged) != nil { added += 1 }
        }
        return (merged, added)
    }
}

// MARK: - Panels

@MainActor
extension ShelfTransfer {
    static func exportFromMenu() {
        let store = ShelfStore.shared
        let panel = NSSavePanel()
        panel.title = "Export Shelf"
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Vinyl 33⅓ Shelf \(Date.now.formatted(.iso8601.year().month().day())).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try export(store.records, friends: store.friends).write(to: url, options: .atomic)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't export your shelf"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    static func importFromMenu() {
        let panel = NSOpenPanel()
        panel.title = "Import Shelf"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let alert = NSAlert()
        do throws(Failure) {
            guard let data = try? Data(contentsOf: url) else { throw .notAShelf }
            let added = ShelfStore.shared.importRecords(try records(from: data))
            alert.messageText = added == 0
                ? "Everything in it is already on your shelf"
                : "Added \(added) record\(added == 1 ? "" : "s") to your shelf"
        } catch {
            switch error {
            case .newer(let format):
                alert.messageText = "This shelf needs a newer Vinyl 33⅓"
                alert.informativeText = "It was exported in format \(format). Update Vinyl 33⅓ and import it again."
            case .notAShelf:
                alert.messageText = "This isn't a Vinyl 33⅓ shelf"
                alert.informativeText = "Choose a file made with File → Export Shelf…."
            }
        }
        alert.runModal()
    }
}
