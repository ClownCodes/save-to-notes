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

public enum BehaviorConcern: String, CaseIterable, Codable, Sendable {
    case disruption = "disruption"
    case harassment = "harassment-or-bullying"
    case discrimination = "hate-or-discrimination"
    case sexualContent = "sexual-or-inappropriate-content"
    case threat = "threat-or-safety-concern"
    case academicIntegrity = "academic-integrity"
    case other = "other"

    public var title: String {
        switch self {
        case .disruption: return "Disruptive behavior"
        case .harassment: return "Harassment or bullying"
        case .discrimination: return "Hate or discrimination"
        case .sexualContent: return "Sexual or inappropriate content"
        case .threat: return "Threat or safety concern"
        case .academicIntegrity: return "Academic integrity concern"
        case .other: return "Other"
        }
    }
}

public enum BehaviorUrgency: String, CaseIterable, Codable, Sendable {
    case low
    case moderate
    case high
    case immediate

    public var title: String {
        switch self {
        case .low: return "Low — document for awareness"
        case .moderate: return "Moderate — follow-up recommended"
        case .high: return "High — prompt review needed"
        case .immediate: return "Immediate safety concern"
        }
    }
}

public struct BehaviorReport: Codable, Equatable, Sendable {
    public let id: UUID
    public let reportedAt: Date
    public let concerns: [BehaviorConcern]
    public let urgency: BehaviorUrgency
    public let personInvolved: String
    public let details: String
    public let actionTaken: String

    public init(
        id: UUID = UUID(),
        reportedAt: Date = Date(),
        concerns: [BehaviorConcern],
        urgency: BehaviorUrgency,
        personInvolved: String,
        details: String,
        actionTaken: String
    ) {
        self.id = id
        self.reportedAt = reportedAt
        self.concerns = concerns
        self.urgency = urgency
        self.personInvolved = personInvolved
        self.details = details
        self.actionTaken = actionTaken
    }
}

public struct BehaviorReportRecord: Codable, Equatable, Sendable {
    public let sequence: Int
    public let jsonFilename: String
    public let textFilename: String
    public let reportedAt: Date
    public let concerns: [BehaviorConcern]
    public let urgency: BehaviorUrgency

    public init(sequence: Int, jsonFilename: String, textFilename: String, reportedAt: Date, concerns: [BehaviorConcern], urgency: BehaviorUrgency) {
        self.sequence = sequence
        self.jsonFilename = jsonFilename
        self.textFilename = textFilename
        self.reportedAt = reportedAt
        self.concerns = concerns
        self.urgency = urgency
    }
}

public struct SessionManifest: Codable, Sendable {
    public let createdAt: Date
    public let appVersion: String
    public var captures: [CaptureRecord]
    public var behaviorReports: [BehaviorReportRecord]

    public init(createdAt: Date = Date(), appVersion: String, captures: [CaptureRecord] = [], behaviorReports: [BehaviorReportRecord] = []) {
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.captures = captures
        self.behaviorReports = behaviorReports
    }
}

public struct CaptureRecord: Codable, Equatable, Sendable {
    public let sequence: Int
    public let category: NoteCategory
    public let imageFilename: String
    public let sha256: String
    public let capturedAt: Date
    public let comment: String?

    public init(sequence: Int, category: NoteCategory, imageFilename: String, sha256: String, capturedAt: Date, comment: String? = nil) {
        self.sequence = sequence
        self.category = category
        self.imageFilename = imageFilename
        self.sha256 = sha256
        self.capturedAt = capturedAt
        self.comment = comment
    }
}

public enum SaveOutcome: Equatable, Sendable {
    case saved(CaptureRecord)
    case duplicate(existing: CaptureRecord)
}

public enum SessionError: LocalizedError {
    case invalidImage
    case cannotCreatePDF
    case invalidBehaviorReport(String)
    case noCaptures
    case commentTooLong

    public var errorDescription: String? {
        switch self {
        case .invalidImage: return "The captured image could not be decoded."
        case .cannotCreatePDF: return "The categorized PDF could not be created."
        case .invalidBehaviorReport(let message): return message
        case .noCaptures: return "Take at least one screenshot before finishing the session."
        case .commentTooLong: return "Notes are limited to 750 characters per screenshot."
        }
    }
}
