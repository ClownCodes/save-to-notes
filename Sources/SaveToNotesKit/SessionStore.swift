import AppKit
import CryptoKit
import Foundation
import PDFKit

public actor SessionStore {
    public let sessionURL: URL
    private let fileManager: FileManager
    private var manifest: SessionManifest

    public init(
        outputFolder: URL,
        now: Date = Date(),
        appVersion: String = "1.0.0",
        fileManager: FileManager = .default
    ) throws {
        self.fileManager = fileManager
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let suffix = UUID().uuidString.prefix(8)
        self.sessionURL = outputFolder.appendingPathComponent("Save to Notes \(formatter.string(from: now)) \(suffix)", isDirectory: true)
        self.manifest = SessionManifest(createdAt: now, appVersion: appVersion)
        try fileManager.createDirectory(at: sessionURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: sessionURL.appendingPathComponent("images", isDirectory: true), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: sessionURL.appendingPathComponent("reports", isDirectory: true), withIntermediateDirectories: true)
        try Self.writeManifest(manifest, to: sessionURL, fileManager: fileManager)
    }

    public func save(pngData: Data, category: NoteCategory, capturedAt: Date = Date()) throws -> SaveOutcome {
        guard NSImage(data: pngData) != nil else { throw SessionError.invalidImage }
        let digest = SHA256.hash(data: pngData).map { String(format: "%02x", $0) }.joined()
        if let existing = manifest.captures.first(where: { $0.sha256 == digest }) {
            return .duplicate(existing: existing)
        }

        let sequence = manifest.captures.count + 1
        let filename = String(format: "%04d-%@.png", sequence, category.rawValue)
        let imageURL = sessionURL.appendingPathComponent("images", isDirectory: true).appendingPathComponent(filename)
        try pngData.write(to: imageURL, options: .atomic)

        let record = CaptureRecord(
            sequence: sequence,
            category: category,
            imageFilename: "images/\(filename)",
            sha256: digest,
            capturedAt: capturedAt
        )
        do {
            try rebuildCategorizedPDF(records: manifest.captures + [record])
            manifest.captures.append(record)
            try Self.writeManifest(manifest, to: sessionURL, fileManager: fileManager)
            return .saved(record)
        } catch {
            // The original PNG remains intact if PDF generation fails.
            throw error
        }
    }

    public func captureCount() -> Int { manifest.captures.count }

    public func saveBehaviorReport(_ report: BehaviorReport) throws -> BehaviorReportRecord {
        let details = report.details.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !report.concerns.isEmpty else {
            throw SessionError.invalidBehaviorReport("Choose at least one behavior type.")
        }
        guard !details.isEmpty else {
            throw SessionError.invalidBehaviorReport("Describe what happened before saving the report.")
        }

        let sequence = manifest.behaviorReports.count + 1
        let basename = String(format: "%04d-behavior-report", sequence)
        let jsonRelativePath = "reports/\(basename).json"
        let textRelativePath = "reports/\(basename).txt"
        let jsonURL = sessionURL.appendingPathComponent(jsonRelativePath)
        let textURL = sessionURL.appendingPathComponent(textRelativePath)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode(report)
        let textData = Data(Self.readableReport(report, sequence: sequence).utf8)
        let record = BehaviorReportRecord(
            sequence: sequence,
            jsonFilename: jsonRelativePath,
            textFilename: textRelativePath,
            reportedAt: report.reportedAt,
            concerns: report.concerns,
            urgency: report.urgency
        )

        do {
            try jsonData.write(to: jsonURL, options: .atomic)
            try textData.write(to: textURL, options: .atomic)
            manifest.behaviorReports.append(record)
            try Self.writeManifest(manifest, to: sessionURL, fileManager: fileManager)
            return record
        } catch {
            manifest.behaviorReports.removeAll { $0.sequence == sequence }
            try? fileManager.removeItem(at: jsonURL)
            try? fileManager.removeItem(at: textURL)
            throw error
        }
    }

    public func behaviorReportCount() -> Int { manifest.behaviorReports.count }

    private func rebuildCategorizedPDF(records: [CaptureRecord]) throws {
        let destination = sessionURL.appendingPathComponent("notes.pdf")
        let document = PDFDocument()

        for category in NoteCategory.allCases {
            let categoryRecords = records
                .filter { $0.category == category }
                .sorted { $0.sequence < $1.sequence }
            guard !categoryRecords.isEmpty else { continue }

            for (index, record) in categoryRecords.enumerated() {
                let imageURL = sessionURL.appendingPathComponent(record.imageFilename)
                guard let image = NSImage(contentsOf: imageURL),
                      let pageImage = makePageImage(
                        for: image,
                        category: record.category,
                        sequence: record.sequence,
                        capturedAt: record.capturedAt,
                        startsCategory: index == 0
                      ),
                      let page = PDFPage(image: pageImage) else {
                    throw SessionError.cannotCreatePDF
                }
                document.insert(page, at: document.pageCount)
            }
        }

        let temporary = sessionURL.appendingPathComponent(".notes-\(UUID().uuidString).pdf")
        guard document.write(to: temporary) else { throw SessionError.cannotCreatePDF }
        do {
            if fileManager.fileExists(atPath: destination.path) {
                _ = try fileManager.replaceItemAt(destination, withItemAt: temporary)
            } else {
                try fileManager.moveItem(at: temporary, to: destination)
            }
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw error
        }
    }

    private func makePageImage(for image: NSImage, category: NoteCategory, sequence: Int, capturedAt: Date, startsCategory: Bool) -> NSImage? {
        let pageSize = NSSize(width: 612, height: 792)
        let margin: CGFloat = 36
        let headerHeight: CGFloat = startsCategory ? 78 : 54
        let output = NSImage(size: pageSize)
        output.lockFocus()
        defer { output.unlockFocus() }

        NSColor.white.setFill()
        NSRect(origin: .zero, size: pageSize).fill()

        let title = startsCategory ? category.sectionTitle : category.title
        let headingColor = startsCategory
            ? NSColor(calibratedRed: 0.08, green: 0.27, blue: 0.65, alpha: 1)
            : NSColor(calibratedWhite: 0.12, alpha: 1)
        title.draw(
            at: NSPoint(x: margin, y: pageSize.height - margin - 24),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: startsCategory ? 22 : 16, weight: startsCategory ? .bold : .semibold),
                .foregroundColor: headingColor
            ]
        )
        let dateText = "Capture \(sequence) · \(capturedAt.formatted(date: .abbreviated, time: .standard))"
        dateText.draw(
            at: NSPoint(x: margin, y: pageSize.height - margin - 44),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: 9),
                .foregroundColor: NSColor(calibratedWhite: 0.40, alpha: 1)
            ]
        )

        let available = NSSize(width: pageSize.width - margin * 2, height: pageSize.height - margin * 2 - headerHeight)
        let scale = min(available.width / image.size.width, available.height / image.size.height)
        let drawSize = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let drawRect = NSRect(
            x: margin + (available.width - drawSize.width) / 2,
            y: margin + (available.height - drawSize.height) / 2,
            width: drawSize.width,
            height: drawSize.height
        )
        image.draw(in: drawRect, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
        return output
    }

    private static func writeManifest(_ manifest: SessionManifest, to sessionURL: URL, fileManager: FileManager) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(manifest)
        try data.write(to: sessionURL.appendingPathComponent("session.json"), options: .atomic)
    }

    private static func readableReport(_ report: BehaviorReport, sequence: Int) -> String {
        let formatter = ISO8601DateFormatter()
        let person = report.personInvolved.trimmingCharacters(in: .whitespacesAndNewlines)
        let action = report.actionTaken.trimmingCharacters(in: .whitespacesAndNewlines)
        let concernList = report.concerns.map { "- \($0.title)" }.joined(separator: "\n")
        return """
        Behavior report #\(sequence)
        Reported: \(formatter.string(from: report.reportedAt))
        Urgency: \(report.urgency.title)

        Behavior type
        \(concernList)

        Person involved
        \(person.isEmpty ? "Not provided" : person)

        What happened
        \(report.details.trimmingCharacters(in: .whitespacesAndNewlines))

        Action already taken
        \(action.isEmpty ? "None provided" : action)
        """
    }
}
