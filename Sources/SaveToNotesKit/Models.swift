import Foundation

public enum NoteCategory: String, CaseIterable, Codable, Sendable {
    case keyConcept = "key-concept"
    case commonMistake = "common-mistake"
    case example = "example"

    public var title: String {
        switch self {
        case .keyConcept: return "Key concept"
        case .commonMistake: return "Common mistake"
        case .example: return "Example"
        }
    }

    public var sectionTitle: String {
        switch self {
        case .keyConcept: return "Key concepts"
        case .commonMistake: return "Common mistakes"
        case .example: return "Examples"
        }
    }

    public var symbol: String {
        switch self {
        case .keyConcept: return "✓"
        case .commonMistake: return "!"
        case .example: return "▣"
        }
    }

}

public struct SessionManifest: Codable, Sendable {
    public let createdAt: Date
    public let appVersion: String
    public var captures: [CaptureRecord]

    public init(createdAt: Date = Date(), appVersion: String, captures: [CaptureRecord] = []) {
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.captures = captures
    }
}

public struct CaptureRecord: Codable, Equatable, Sendable {
    public let sequence: Int
    public let category: NoteCategory
    public let imageFilename: String
    public let sha256: String
    public let capturedAt: Date

    public init(sequence: Int, category: NoteCategory, imageFilename: String, sha256: String, capturedAt: Date) {
        self.sequence = sequence
        self.category = category
        self.imageFilename = imageFilename
        self.sha256 = sha256
        self.capturedAt = capturedAt
    }
}

public enum SaveOutcome: Equatable, Sendable {
    case saved(CaptureRecord)
    case duplicate(existing: CaptureRecord)
}

public enum SessionError: LocalizedError {
    case invalidImage
    case cannotCreatePDF

    public var errorDescription: String? {
        switch self {
        case .invalidImage: return "The captured image could not be decoded."
        case .cannotCreatePDF: return "The categorized PDF could not be created."
        }
    }
}
