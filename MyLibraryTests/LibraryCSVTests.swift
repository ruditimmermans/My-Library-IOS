import Foundation

@main
struct LibraryCSVTests {
    static func main() throws {
        try roundTripDVDFields()
        try acceptsLegacyDVD()
        try rejectsMixedLegacyRows()
        try rejectsAmbiguousLegacyHeaders()
        try rejectsDuplicateHeaders()
        print("DVD CSV tests passed")
    }

    static func roundTripDVDFields() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let item = Book(
            title: "A \"DVD\", part 1",
            mediaType: .dvd,
            director: "Director",
            barcode: "001234567890",
            dvdFormat: "Blu-ray",
            runtimeMinutes: 123,
            genre: "Drama",
            notes: "First line\r\nSecond line",
            coverURL: "https://example.com/cover.jpg",
            publishedYear: 2001,
            isWatched: true,
            isWishlisted: true,
            dateAdded: date
        )
        let csv = LibraryCSV.encode([LibraryCSVRecord(item: item)])
        let records = try LibraryCSV.decode(Data(csv.utf8))
        precondition(records.count == 1, "Expected one DVD after round-trip")
        let result = records[0]
        precondition(result.mediaType == .dvd)
        precondition(result.title == item.title)
        precondition(result.director == item.director)
        precondition(result.barcode == item.barcode)
        precondition(result.dvdFormat == item.dvdFormat)
        precondition(result.runtimeMinutes == item.runtimeMinutes)
        precondition(result.genre == item.genre)
        precondition(result.notes == item.notes)
        precondition(result.coverURL == item.coverURL)
        precondition(result.publishedYear == item.publishedYear)
        precondition(result.isWatched)
        precondition(result.isWishlisted)
        precondition(result.dateAdded == date)
        precondition(csv.hasPrefix("title,director,barcode,dvd_format,runtime_minutes,genre,notes,cover_url,published_year,is_watched,is_wishlisted,date_added\r\n"))
    }

    static func acceptsLegacyDVD() throws {
        let csv = """
        media_type,title,author,director,isbn,barcode,dvd_format,runtime_minutes,genre,notes,cover_url,published_year,is_read,is_watched,is_wishlisted,date_added
         DVD ,Film,Book Author,Director,ISBN,0123,DVD,90,Drama,Notes,https://example.com,2000,true,true,false,2023-11-14T22:13:20Z
        """
        let records = try LibraryCSV.decode(Data(csv.utf8))
        precondition(records.count == 1)
        precondition(records[0].mediaType == .dvd)
        precondition(records[0].title == "Film")
        precondition(records[0].director == "Director")
        precondition(records[0].barcode == "0123")
        precondition(records[0].runtimeMinutes == 90)
        precondition(records[0].isWatched)
    }

    static func rejectsMixedLegacyRows() throws {
        let header = "media_type,title,author\n"
        for invalidType in ["book", "", "unknown"] {
            let csv = header + "dvd,Film,\n\(invalidType),Other,Author"
            try expectError(csv, matching: {
                if case .invalidMediaType = $0 { return true }
                return false
            })
        }
    }

    static func rejectsAmbiguousLegacyHeaders() throws {
        for column in ["author", "isbn", "is_read"] {
            try expectError("title,\(column)\nFilm,value", matching: {
                if case .ambiguousLegacySchema = $0 { return true }
                return false
            })
        }
    }

    static func rejectsDuplicateHeaders() throws {
        try expectError("title, Title \nFilm,Other", matching: {
            if case .invalidHeader = $0 { return true }
            return false
        })
    }

    static func expectError(_ csv: String, matching matches: (CSVError) -> Bool) throws {
        do {
            _ = try LibraryCSV.decode(Data(csv.utf8))
        } catch let error as CSVError {
            precondition(matches(error), "Unexpected CSV error: \(error)")
            return
        }
        preconditionFailure("Expected CSV decoding to fail")
    }
}
