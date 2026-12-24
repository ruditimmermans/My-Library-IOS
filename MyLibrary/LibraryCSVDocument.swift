import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct LibraryCSVRecord {
    var mediaType: MediaType { .dvd }
    var title: String
    var director: String?
    var barcode: String?
    var dvdFormat: String?
    var runtimeMinutes: Int?
    var genre: String
    var notes: String
    var coverURL: String
    var publishedYear: Int?
    var isWatched: Bool
    var isWishlisted: Bool
    var dateAdded: Date

    init(item: Book) {
        title = item.title
        director = item.director
        barcode = item.barcode
        dvdFormat = item.dvdFormat
        runtimeMinutes = item.runtimeMinutes
        genre = item.genre
        notes = item.notes
        coverURL = item.coverURL
        publishedYear = item.publishedYear
        isWatched = item.isWatched ?? false
        isWishlisted = item.isWishlisted
        dateAdded = item.dateAdded
    }

    init(columns: [String: String]) throws {
        guard let title = columns["title"], !title.isEmpty else {
            throw CSVError.missingTitle
        }
        self.title = title
        director = columns["director"]
        barcode = columns["barcode"]
        dvdFormat = columns["dvd_format"]
        runtimeMinutes = columns["runtime_minutes"].flatMap(Int.init)
        genre = columns["genre"] ?? ""
        notes = columns["notes"] ?? ""
        coverURL = columns["cover_url"] ?? ""
        publishedYear = columns["published_year"].flatMap(Int.init)
        isWatched = columns["is_watched"].flatMap(Bool.init) ?? false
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
    case ambiguousLegacySchema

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
            AppLocalization.string("This CSV contains a non-DVD item. Only rows explicitly marked 'dvd' can be imported.")
        case .ambiguousLegacySchema:
            AppLocalization.string("This CSV has book-only columns but no media_type column, so its rows cannot be identified as DVDs.")
        }
    }
}

enum LibraryCSV {
    static let headers = [
        "title", "director", "barcode", "dvd_format", "runtime_minutes",
        "genre", "notes", "cover_url", "published_year", "is_watched",
        "is_wishlisted", "date_added"
    ]

    private static let bookOnlyHeaders: Set<String> = ["author", "isbn", "is_read"]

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
            record.title,
            record.director ?? "",
            record.barcode ?? "",
            record.dvdFormat ?? "",
            record.runtimeMinutes.map(String.init) ?? "",
            record.genre,
            record.notes,
            record.coverURL,
            record.publishedYear.map(String.init) ?? "",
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
        let rows = try parse(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        guard let rawHeader = rows.first else {
            throw CSVError.invalidHeader
        }

        let header = rawHeader.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        guard header.allSatisfy({ !$0.isEmpty }),
              Set(header).count == header.count,
              header.contains("title") else {
            throw CSVError.invalidHeader
        }
        if !header.contains("media_type"), !bookOnlyHeaders.isDisjoint(with: header) {
            throw CSVError.ambiguousLegacySchema
        }

        return try rows.dropFirst().filter { row in
            row.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        }.map { row in
            guard row.count == header.count else { throw CSVError.malformedRow }
            let columns = Dictionary(uniqueKeysWithValues: zip(header, row))
            if header.contains("media_type") {
                guard columns["media_type"]?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased() == MediaType.dvd.rawValue else {
                    throw CSVError.invalidMediaType
                }
            }
            return try LibraryCSVRecord(columns: columns)
        }
    }

    private static func escape(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n")
                || value.contains("\r") || value.contains("\r\n") else {
            return value
        }
        return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    private static func parse(_ text: String) throws -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var afterQuote = false
        let characters = Array(text)
        var index = 0

        func finishRow() {
            row.append(field)
            rows.append(row)
            row = []
            field = ""
            afterQuote = false
        }

        while index < characters.count {
            let character = characters[index]
            if inQuotes {
                if character == "\"" {
                    if index + 1 < characters.count, characters[index + 1] == "\"" {
                        field.append("\"")
                        index += 2
                        continue
                    }
                    inQuotes = false
                    afterQuote = true
                } else {
                    field.append(character)
                }
            } else if afterQuote {
                switch character {
                case ",":
                    row.append(field)
                    field = ""
                    afterQuote = false
                case "\n", "\r", "\r\n":
                    finishRow()
                    if character == "\r", index + 1 < characters.count, characters[index + 1] == "\n" {
                        index += 1
                    }
                default:
                    throw CSVError.malformedRow
                }
            } else {
                switch character {
                case "\"" where field.isEmpty:
                    inQuotes = true
                case "\"":
                    throw CSVError.malformedRow
                case ",":
                    row.append(field)
                    field = ""
                case "\n", "\r", "\r\n":
                    finishRow()
                    if character == "\r", index + 1 < characters.count, characters[index + 1] == "\n" {
                        index += 1
                    }
                default:
                    field.append(character)
                }
            }
            index += 1
        }

        guard !inQuotes else { throw CSVError.malformedRow }
        if !field.isEmpty || !row.isEmpty || afterQuote {
            row.append(field)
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
