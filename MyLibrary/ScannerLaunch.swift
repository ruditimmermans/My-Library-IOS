enum AddDVDEntry: String, Identifiable {
    case manual, barcode, title

    var id: String { rawValue }

    var scanner: ScannerKind? {
        switch self {
        case .manual: nil
        case .barcode: .barcode
        case .title: .title
        }
    }
}

enum ScannerKind {
    case barcode, title
}

enum ScannerReadiness: Equatable {
    case ready, unsupported, denied, unavailable

    static func check(
        supported: Bool,
        requestAccess: () async -> Bool,
        available: () -> Bool
    ) async -> ScannerReadiness {
        guard supported else { return .unsupported }
        guard await requestAccess() else { return .denied }
        return available() ? .ready : .unavailable
    }
}
