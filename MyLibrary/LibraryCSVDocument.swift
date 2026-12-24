import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct LibraryCSVRecord {
    var mediaType: MediaType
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
    var isWatched: Bool
    var isWishlisted: Bool
    var dateAdded: Date

    init(item: Book) {
        mediaType = item.mediaType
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
        isWatched = item.isWatched ?? false
        isWishlisted = item.isWishlisted
        dateAdded = item.dateAdded
    }

    init(columns: [String: String]) throws {
        guard let title = columns["title"], !title.isEmpty else {
            throw CSVError.missingTitle
        }
        if let value = columns["media_type"]?.lowercased(), !value.isEmpty {
            guard let parsedType = MediaType(rawValue: value) else {
                throw CSVError.invalidMediaType
            }
            mediaType = parsedType
        } else {
            mediaType = .book
        }
        self.title = title
        author = columns["author"] ?? ""
        director = columns["director"]
        isbn = columns["isbn"] ?? ""
        barcode = columns["barcode"]
        dvdFormat = columns["dvd_format"]
        runtimeMinutes = columns["runtime_minutes"].flatMap(Int.init)
        genre = columns["genre"] ?? ""
        notes = columns["notes"] ?? ""
        coverURL = columns["cover_url"] ?? ""
        publishedYear = columns["published_year"].flatMap(Int.init)
        isRead = mediaType == .book && (columns["is_read"].flatMap(Bool.init) ?? false)
        isWatched = mediaType == .dvd && (columns["is_watched"].flatMap(Bool.init) ?? false)
        isWishlisted = columns["is_wishlisted"].flatMap(Bool.init) ?? false
        dateAdded = columns["date_added"].flatMap(ISO8601DateFormatter().date(from:)) ?? .now
    }
}

enum CSVError: LocalizedError {
    case invalidHeader
    case malformedRow
    case missingTitle
    case invalidEncoding
    case invalidMediaType

    var errorDescription: String? {
        switch self {
        case .invalidHeader:
            AppLocalization.string("This CSV file does not have a supported header row.")
        case .malformedRow:
            AppLocalization.string("This CSV file contains a malformed row.")
        case .missingTitle:
            AppLocalization.string("Every imported item needs a title.")
        case .invalidEncoding:
            AppLocalization.string("The selected file is not valid UTF-8 text.")
        case .invalidMediaType:
            AppLocalization.string("The CSV file contains an unknown media type. Use 'book' or 'dvd'.")
        }
    }
}

enum LibraryCSV {
    static let headers = [
        "media_type", "title", "author", "director", "isbn", "barcode",
        "dvd_format", "runtime_minutes", "genre", "notes", "cover_url",
        "published_year", "is_read", "is_watched", "is_wishlisted", "date_added"
    ]

    static func encode(_ records: [LibraryCSVRecord]) -> String {
        var rows = [headers.map(escape).joined(separator: ",")]
        let formatter = ISO8601DateFormatter()
        rows.append(contentsOf: records.map { encodeRow($0, dateFormatter: formatter) })
        return rows.joined(separator: "\r\n")
    }

    private static func encodeRow(
        _ record: LibraryCSVRecord,
        dateFormatter: ISO8601DateFormatter
    ) -> String {
        let fields: [String] = [
            record.mediaType.rawValue,
            record.title,
            record.author,
            record.director ?? "",
            record.isbn,
            record.barcode ?? "",
            record.dvdFormat ?? "",
            record.runtimeMinutes.map(String.init) ?? "",
            record.genre,
            record.notes,
            record.coverURL,
            record.publishedYear.map(String.init) ?? "",
            String(record.isRead),
            String(record.isWatched),
            String(record.isWishlisted),
            dateFormatter.string(from: record.dateAdded)
        ]
        return fields.map(escape).joined(separator: ",")
    }

    static func decode(_ data: Data) throws -> [LibraryCSVRecord] {
        guard let text = String(data: data, encoding: .utf8) else {
            throw CSVError.invalidEncoding
        }
        let rows = try parse(text)
        guard let header = rows.first?.map({ $0.lowercased() }),
              header.contains("title") else {
            throw CSVError.invalidHeader
        }

        return try rows.dropFirst().filter { row in
            row.contains(where: { !$0.isEmpty })
        }.map { row in
            guard row.count == header.count else { throw CSVError.malformedRow }
            return try LibraryCSVRecord(columns: Dictionary(uniqueKeysWithValues: zip(header, row)))
        }
    }

    private static func escape(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") else {
            return value
        }
        return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    private static func parse(_ text: String) throws -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var isQuoted = false
        var index = text.startIndex

        while index < text.endIndex {
            let character = text[index]
            let nextIndex = text.index(after: index)

            if isQuoted {
                if character == "\"" {
                    if nextIndex < text.endIndex, text[nextIndex] == "\"" {
                        field.append("\"")
                        index = text.index(after: nextIndex)
                        continue
                    }
                    isQuoted = false
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"" where field.isEmpty:
                    isQuoted = true
                case ",":
                    row.append(field)
                    field = ""
                case "\n":
                    row.append(field.trimmingCharacters(in: CharacterSet(charactersIn: "\r")))
                    rows.append(row)
                    row = []
                    field = ""
                default:
                    field.append(character)
                }
            }
            index = nextIndex
        }

        guard !isQuoted else { throw CSVError.malformedRow }
        if !field.isEmpty || !row.isEmpty {
            row.append(field.trimmingCharacters(in: CharacterSet(charactersIn: "\r")))
            rows.append(row)
        }
        return rows
    }
}

struct LibraryCSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }

    var records: [LibraryCSVRecord]

    init(records: [LibraryCSVRecord]) {
        self.records = records
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CSVError.invalidEncoding
        }
        records = try LibraryCSV.decode(data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(LibraryCSV.encode(records).utf8))
    }
}
