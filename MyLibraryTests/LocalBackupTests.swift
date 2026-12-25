import Foundation
import SwiftData

@main
struct LocalBackupTests {
    enum Injected: Error { case failure }

    static func check(_ value: Bool) { precondition(value) }

    @MainActor
    static func main() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".local-backup-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = LocalBackup.Storage(backups: root.appendingPathComponent("Backups"),
                                          covers: root.appendingPathComponent("Covers"))
        try roundTripAndFailures(storage)
        try retention(root)
        try deletion(root)
        print("Local backup tests passed")
    }

    @MainActor
    static func container() throws -> ModelContainer {
        try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @MainActor
    static func fetch(_ container: ModelContainer) throws -> [Book] {
        try ModelContext(container).fetch(FetchDescriptor<Book>())
    }

    @MainActor
    static func roundTripAndFailures(_ storage: LocalBackup.Storage) throws {
        let fm = FileManager.default
        let source = try container()
        let context = ModelContext(source)
        let date = Date(timeIntervalSince1970: 1_700_000_000.25)
        let item = Book(title: "Film", author: "Legacy author", director: "Director",
                        isbn: "Legacy ISBN", barcode: "001234", dvdFormat: "Blu-ray",
                        runtimeMinutes: 122, genre: "Drama", notes: "Notes",
                        coverURL: "local-cover:cover.jpg", publishedYear: 2001,
                        isRead: true, isWatched: nil, isWishlisted: true, dateAdded: date)
        context.insert(item)
        context.insert(Book(title: "Book", mediaType: .book))
        try context.save()
        try check(try LocalBackup.list(storage: storage).isEmpty)
        do {
            _ = try LocalBackup.create(container: source, automatic: false, storage: storage)
            preconditionFailure("Missing cover accepted")
        } catch {}
        try check(try LocalBackup.list(storage: storage).isEmpty)
        try fm.createDirectory(at: storage.covers, withIntermediateDirectories: true)
        let image = Data([1, 2, 3, 4])
        let cover = storage.covers.appendingPathComponent("cover.jpg")
        try image.write(to: cover)
        let snapshot = try LocalBackup.create(container: source, automatic: false, storage: storage)
        try check(try LocalBackup.list(storage: storage) == [snapshot])
        let auto = try LocalBackup.create(container: source, automatic: true, storage: storage)
        let secondCover = storage.covers.appendingPathComponent("second.jpg")
        try image.write(to: secondCover)
        item.coverURL = "local-cover:second.jpg"
        try context.save()
        let unchanged = try LocalBackup.create(container: source, automatic: true, storage: storage)
        precondition(unchanged == auto)
        try Data([5, 6]).write(to: secondCover)
        let changed = try LocalBackup.create(container: source, automatic: true, storage: storage)
        precondition(changed != auto)
        try Data(repeating: 0, count: LocalBackup.maximumImageBytes + 1).write(to: secondCover)
        do {
            _ = try LocalBackup.create(container: source, automatic: true, storage: storage)
            preconditionFailure("Oversized cover accepted")
        } catch LocalBackupError.invalidBackup {}
        try check(try LocalBackup.list(storage: storage).contains(changed))
        let target = try container()
        let targetContext = ModelContext(target)
        let existing = Book(title: "Existing")
        targetContext.insert(existing)
        try targetContext.save()
        try check(try LocalBackup.restore(container: target, from: snapshot, storage: storage) == 1)
        try check(try LocalBackup.restore(container: target, from: snapshot, storage: storage) == 1)
        let records = try fetch(target)
        let restored = records.filter { $0.title == "Film" }
        precondition(records.count == 3 && restored.count == 2)
        precondition(Set(restored.map(\.id)).count == 2 && restored.allSatisfy { $0.id != item.id })
        precondition(Set(restored.map(\.coverURL)).count == 2 && restored.allSatisfy { $0.coverURL != item.coverURL })
        for copy in restored {
            precondition(copy.mediaTypeRaw == item.mediaTypeRaw && copy.author == item.author)
            precondition(copy.director == item.director && copy.isbn == item.isbn && copy.barcode == item.barcode)
            precondition(copy.dvdFormat == item.dvdFormat && copy.runtimeMinutes == item.runtimeMinutes)
            precondition(copy.genre == item.genre && copy.notes == item.notes && copy.publishedYear == item.publishedYear)
            precondition(copy.isRead == item.isRead && copy.isWatched == item.isWatched)
            precondition(copy.isWishlisted == item.isWishlisted && copy.dateAdded == date)
            let name = String(copy.coverURL.dropFirst("local-cover:".count))
            try check(try Data(contentsOf: storage.covers.appendingPathComponent(name)) == image)
        }
        try check(try Data(contentsOf: cover) == image)

        let original = try Data(contentsOf: snapshot)
        var object = try JSONSerialization.jsonObject(with: original) as! [String: Any]
        object["version"] = 42
        let invalid = snapshot.deletingLastPathComponent().appendingPathComponent("invalid.dvdbackup")
        try JSONSerialization.data(withJSONObject: object).write(to: invalid)
        do {
            _ = try LocalBackup.restore(container: target, from: invalid, storage: storage)
            preconditionFailure("Unknown version accepted")
        } catch LocalBackupError.unsupportedVersion(42) {}

        object["version"] = 1
        var rows = object["records"] as! [[String: Any]]
        rows[0]["coverURL"] = "local-cover:../escape.jpg"
        object["records"] = rows
        try JSONSerialization.data(withJSONObject: object).write(to: invalid)
        do {
            _ = try LocalBackup.restore(container: target, from: invalid, storage: storage)
            preconditionFailure("Traversal accepted")
        } catch LocalBackupError.invalidCover(_) {}
        try check(try fetch(target).count == 3)

        let before = Set(try fm.contentsOfDirectory(atPath: storage.covers.path))
        var failing = storage
        failing.save = { _ in throw Injected.failure }
        do {
            _ = try LocalBackup.restore(container: target, from: snapshot, storage: failing)
            preconditionFailure("Save failure ignored")
        } catch Injected.failure {}
        try check(try fetch(target).count == 3)
        try check(Set(try fm.contentsOfDirectory(atPath: storage.covers.path)) == before)

        failing.remove = { path in
            if path.lastPathComponent.hasPrefix(".backup-restore-") {
                try fm.removeItem(at: path)
            } else {
                throw Injected.failure
            }
        }
        do {
            _ = try LocalBackup.restore(container: target, from: snapshot, storage: failing)
            preconditionFailure("Cleanup failure ignored")
        } catch LocalBackupError.cleanupFailed(_, let failures) {
            precondition(!failures.isEmpty)
        }
        try check(try fetch(target).count == 3)
    }

    @MainActor
    static func retention(_ root: URL) throws {
        let storage = LocalBackup.Storage(backups: root.appendingPathComponent("Retention"),
                                          covers: root.appendingPathComponent("Unused"))
        let source = try container()
        let manual = try LocalBackup.create(container: source, automatic: false, storage: storage)
        let context = ModelContext(source)
        let record = Book(title: "Version")
        context.insert(record)
        try context.save()
        let first = try LocalBackup.create(container: source, automatic: true, storage: storage)
        let repeated = try LocalBackup.create(container: source, automatic: true, storage: storage)
        precondition(first == repeated)
        for version in 1...6 {
            record.notes = "\(version)"
            try context.save()
            _ = try LocalBackup.create(container: source, automatic: true, storage: storage)
        }
        let backups = try LocalBackup.list(storage: storage)
        precondition(backups.count == 6 && backups.contains(manual))
        var failing = storage
        record.notes = "Write failure"
        try context.save()
        failing.writeBackup = { _, _ in throw Injected.failure }
        do {
            _ = try LocalBackup.create(container: source, automatic: true, storage: failing)
            preconditionFailure("Write failure ignored")
        } catch Injected.failure {}
        try check(Set(try LocalBackup.list(storage: storage)) == Set(backups))
        failing = storage
        failing.remove = { _ in throw Injected.failure }
        var newBackup: URL?
        do {
            _ = try LocalBackup.create(container: source, automatic: true, storage: failing)
            preconditionFailure("Retention failure ignored")
        } catch LocalBackupError.retentionFailed(let url, _) {
            newBackup = url
        }
        let after = try LocalBackup.list(storage: storage)
        precondition(after.count == 7 && after.contains(manual) && after.contains(newBackup!))
        try Data("invalid".utf8).write(to: newBackup!)
        do {
            _ = try LocalBackup.create(container: source, automatic: true, storage: storage)
            preconditionFailure("Corrupt latest backup ignored")
        } catch is DecodingError {}
        try check(try LocalBackup.list(storage: storage).count == 7)
    }

    @MainActor
    static func deletion(_ root: URL) throws {
        let fm = FileManager.default
        let storage = LocalBackup.Storage(backups: root.appendingPathComponent("DeleteBackups"),
                                          covers: root.appendingPathComponent("DeleteCovers"))
        let source = try container()
        let context = ModelContext(source)
        context.insert(Book(title: "Kept", coverURL: "local-cover:cover.jpg"))
        try context.save()
        try fm.createDirectory(at: storage.covers, withIntermediateDirectories: true)
        let cover = storage.covers.appendingPathComponent("cover.jpg")
        try Data([1, 2, 3]).write(to: cover)
        let first = try LocalBackup.create(container: source, automatic: false, storage: storage)
        let second = try LocalBackup.create(container: source, automatic: false, storage: storage)

        var failing = storage
        failing.remove = { _ in throw Injected.failure }
        do {
            try LocalBackup.delete(first, storage: failing)
            preconditionFailure("Delete failure ignored")
        } catch Injected.failure {}
        try check(Set(try LocalBackup.list(storage: storage)) == Set([first, second]))

        do {
            try LocalBackup.delete(cover, storage: storage)
            preconditionFailure("Non-backup file accepted")
        } catch LocalBackupError.invalidBackup {}
        try LocalBackup.delete(first, storage: storage)
        try check(try LocalBackup.list(storage: storage) == [second])
        try check(try fetch(source).map(\.title) == ["Kept"])
        try check(try Data(contentsOf: cover) == Data([1, 2, 3]))
        do {
            try LocalBackup.delete(first, storage: storage)
            preconditionFailure("Missing backup accepted")
        } catch LocalBackupError.invalidBackup {}
    }
}
