import Foundation
import SwiftData

enum LocalBackupError: LocalizedError {
    case unavailableDirectory
    case invalidBackup
    case unsupportedVersion(Int)
    case invalidCover(String)
    case cleanupFailed(original: Error, failures: [Error])
    case retentionFailed(backup: URL, underlying: Error)

    var errorDescription: String? {
        switch self {
        case .unavailableDirectory:
            return AppLocalization.string("The backup folder is unavailable on this device.")
        case .invalidBackup:
            return AppLocalization.string("The backup is invalid, unreadable, or too large.")
        case let .unsupportedVersion(version):
            return AppLocalization.format("This backup uses an unsupported version: %lld.", Int64(version))
        case let .invalidCover(reference):
            return AppLocalization.format("A local cover is invalid or missing: %@", reference)
        case let .cleanupFailed(original, failures):
            return AppLocalization.format("Restore failed: %@ Cleanup also failed: %@", original.localizedDescription,
                                          failures.map(\.localizedDescription).joined(separator: "; "))
        case let .retentionFailed(backup, underlying):
            return AppLocalization.format("Backup %@ was saved, but old backups could not be removed: %@",
                                          backup.lastPathComponent, underlying.localizedDescription)
        }
    }
}

@MainActor
enum LocalBackup {
    static let fileExtension = "dvdbackup"
    static let maximumImageBytes = 10 * 1024 * 1024
    private static let maximumBackupBytes = 512 * 1024 * 1024
    private static let prefix = "local-cover:"
    private static let retentionCount = 5

    struct Storage {
        var backups: URL
        var covers: URL
        var writeBackup: (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }
        var remove: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
        var save: (ModelContext) throws -> Void = { try $0.save() }

        static func standard() throws -> Storage {
            let fm = FileManager.default
            guard let documents = fm.urls(for: .documentDirectory, in: .userDomainMask).first,
                  let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
                throw LocalBackupError.unavailableDirectory
            }
            return Storage(
                backups: documents.appendingPathComponent("Backups", isDirectory: true),
                covers: support.appendingPathComponent("CoverImages", isDirectory: true)
            )
        }
    }

    private struct Archive: Codable {
        var version: Int
        var records: [Record]
    }

    private struct Record: Codable, Equatable {
        var id: UUID
        var mediaTypeRaw: String?
        var title: String
        var author: String
        var director: String?
        var isbn: String
        var barcode: String?
        var dvdFormat: String?
        var runtimeMinutes: Int?
        var genre: String
        var notes: String
        var coverURL: String
        var publishedYear: Int?
        var isRead: Bool
        var isWatched: Bool?
        var isWishlisted: Bool
        var dateAdded: Date
        var coverData: Data?

        init(_ item: Book, coverData: Data?) {
            id = item.id
            mediaTypeRaw = item.mediaTypeRaw
            title = item.title
            author = item.author
            director = item.director
            isbn = item.isbn
            barcode = item.barcode
            dvdFormat = item.dvdFormat
            runtimeMinutes = item.runtimeMinutes
            genre = item.genre
            notes = item.notes
            coverURL = item.coverURL
            publishedYear = item.publishedYear
            isRead = item.isRead
            isWatched = item.isWatched
            isWishlisted = item.isWishlisted
            dateAdded = item.dateAdded
            self.coverData = coverData
        }

        func makeBook(cover: String) -> Book {
            let item = Book(title: title, mediaType: .dvd, author: author, director: director,
                            isbn: isbn, barcode: barcode, dvdFormat: dvdFormat,
                            runtimeMinutes: runtimeMinutes, genre: genre, notes: notes,
                            coverURL: cover, publishedYear: publishedYear, isRead: isRead,
                            isWatched: isWatched, isWishlisted: isWishlisted, dateAdded: dateAdded)
            item.mediaTypeRaw = mediaTypeRaw
            return item
        }

        var logicalRecord: Record {
            var result = self
            if coverData != nil { result.coverURL = "local-cover:" }
            return result
        }
    }

    static func create(container: ModelContainer, automatic: Bool) throws -> URL {
        try create(container: container, automatic: automatic, storage: .standard())
    }

    static func list() throws -> [URL] {
        try list(storage: .standard())
    }

    static func delete(_ url: URL) throws {
        try delete(url, storage: .standard())
    }

    static func restore(container: ModelContainer, from: URL) throws -> Int {
        try restore(container: container, from: from, storage: .standard())
    }

    static func create(container: ModelContainer, automatic: Bool, storage: Storage) throws -> URL {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let items = try context.fetch(FetchDescriptor<Book>()).filter { $0.mediaType == .dvd }
        let records = try items.map { item -> Record in
            var image: Data?
            if item.coverURL.hasPrefix(prefix) {
                let name = try safeName(item.coverURL)
                let url = storage.covers.appendingPathComponent(name)
                image = try readFile(url, limit: maximumImageBytes)
                guard let image, !image.isEmpty else { throw LocalBackupError.invalidCover(item.coverURL) }
            }
            return Record(item, coverData: image)
        }.sorted { $0.id.uuidString < $1.id.uuidString }
        let latest = automatic ? try list(storage: storage).first(where: { isAutomatic($0) }) : nil
        if let latest {
            let previous = try decode(readFile(latest, limit: maximumBackupBytes))
            if previous.records.map(\.logicalRecord).sorted(by: { $0.id.uuidString < $1.id.uuidString })
                == records.map(\.logicalRecord) {
                return latest
            }
        }
        let data = try JSONEncoder().encode(Archive(version: 1, records: records))
        guard data.count <= maximumBackupBytes else { throw LocalBackupError.invalidBackup }
        _ = try decode(data)
        let fm = FileManager.default
        try fm.createDirectory(at: storage.backups, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMddHHmmssSSS"
        let kind = automatic ? "Automatic" : "Manual"
        var timestamp = formatter.string(from: Date())
        if let latest {
            let previousTimestamp = String(latest.lastPathComponent.split(separator: "-")[1])
            if timestamp <= previousTimestamp {
                guard let previousDate = formatter.date(from: previousTimestamp),
                      formatter.string(from: previousDate) == previousTimestamp else {
                    throw LocalBackupError.invalidBackup
                }
                timestamp = formatter.string(from: previousDate.addingTimeInterval(0.01))
                guard timestamp > previousTimestamp else { throw LocalBackupError.invalidBackup }
            }
        }
        let url = storage.backups.appendingPathComponent("\(kind)-\(timestamp)-\(UUID().uuidString).\(fileExtension)")
        guard !fm.fileExists(atPath: url.path) else { throw LocalBackupError.invalidBackup }
        try storage.writeBackup(data, url)
        if automatic {
            do {
                let others = try list(storage: storage).filter { $0 != url && isAutomatic($0) }
                for old in others.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).dropFirst(retentionCount - 1) {
                    try storage.remove(old)
                }
            } catch {
                throw LocalBackupError.retentionFailed(backup: url, underlying: error)
            }
        }
        return url
    }

    static func list(storage: Storage) throws -> [URL] {
        let fm = FileManager.default
        do {
            return try fm.contentsOfDirectory(at: storage.backups, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                .filter { $0.pathExtension == fileExtension }
                .filter {
                    let values = try $0.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                    guard values.isRegularFile == true, values.isSymbolicLink != true else {
                        throw LocalBackupError.invalidBackup
                    }
                    return true
                }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return []
        }
    }

    static func delete(_ url: URL, storage: Storage) throws {
        guard let backup = try list(storage: storage).first(where: {
            $0.standardizedFileURL == url.standardizedFileURL
        }) else {
            throw LocalBackupError.invalidBackup
        }
        try storage.remove(backup)
    }

    static func restore(container: ModelContainer, from url: URL, storage: Storage) throws -> Int {
        let archive = try decode(readFile(url, limit: maximumBackupBytes))
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let fm = FileManager.default
        var created: [URL] = []
        var staging: URL?
        do {
            if archive.records.contains(where: { $0.coverData != nil }) {
                try fm.createDirectory(at: storage.covers, withIntermediateDirectories: true)
                let directory = storage.covers.appendingPathComponent(".backup-restore-\(UUID().uuidString)", isDirectory: true)
                try fm.createDirectory(at: directory, withIntermediateDirectories: false)
                staging = directory
            }
            for record in archive.records {
                var cover = record.coverURL
                if let image = record.coverData, let directory = staging {
                    let original = try safeName(record.coverURL)
                    let ext = (original as NSString).pathExtension
                    let name = UUID().uuidString + (ext.isEmpty ? "" : ".\(ext)")
                    let staged = directory.appendingPathComponent(name)
                    let destination = storage.covers.appendingPathComponent(name)
                    try image.write(to: staged, options: .atomic)
                    try fm.moveItem(at: staged, to: destination)
                    created.append(destination)
                    cover = prefix + name
                }
                context.insert(record.makeBook(cover: cover))
            }
            if let directory = staging {
                try storage.remove(directory)
                staging = nil
            }
            try storage.save(context)
            return archive.records.count
        } catch {
            context.rollback()
            var failures: [Error] = []
            for path in Array(created.reversed()) + (staging.map { [$0] } ?? []) {
                do { try storage.remove(path) } catch { failures.append(error) }
            }
            if !failures.isEmpty { throw LocalBackupError.cleanupFailed(original: error, failures: failures) }
            throw error
        }
    }

    private static func decode(_ data: Data) throws -> Archive {
        let archive = try JSONDecoder().decode(Archive.self, from: data)
        guard archive.version == 1 else { throw LocalBackupError.unsupportedVersion(archive.version) }
        var ids = Set<UUID>()
        for record in archive.records {
            guard record.mediaTypeRaw == MediaType.dvd.rawValue,
                  ids.insert(record.id).inserted, record.dateAdded.timeIntervalSinceReferenceDate.isFinite else {
                throw LocalBackupError.invalidBackup
            }
            if record.coverURL.hasPrefix(prefix) {
                _ = try safeName(record.coverURL)
                guard let image = record.coverData, !image.isEmpty, image.count <= maximumImageBytes else {
                    throw LocalBackupError.invalidCover(record.coverURL)
                }
            } else if record.coverData != nil {
                throw LocalBackupError.invalidBackup
            }
        }

        return archive
    }

    private static func safeName(_ reference: String) throws -> String {
        let name = String(reference.dropFirst(prefix.count))
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"),
              !name.contains("\\"), !name.contains("\0"),
              ["jpg", "png", "gif", "webp", "heic", "heif", "tiff"]
                .contains((name as NSString).pathExtension.lowercased()) else {
            throw LocalBackupError.invalidCover(reference)
        }
        return name
    }

    private static func readFile(_ url: URL, limit: Int) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size > 0, size <= limit else { throw LocalBackupError.invalidBackup }
        let data = try Data(contentsOf: url)
        guard !data.isEmpty, data.count <= limit else { throw LocalBackupError.invalidBackup }
        return data
    }

    private static func isAutomatic(_ url: URL) -> Bool {
        let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-", maxSplits: 2)
        return parts.count == 3 && parts[0] == "Automatic" && parts[1].count == 17
            && parts[1].allSatisfy { $0 >= "0" && $0 <= "9" }
            && UUID(uuidString: String(parts[2])) != nil
    }
}
