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
        manifest.captures.append(record)
        do {
            try Self.writeManifest(manifest, to: sessionURL, fileManager: fileManager)
            return .saved(record)
        } catch {
            manifest.captures.removeAll { $0.sequence == sequence }
            // Keep the original PNG as a recoverable copy if metadata saving fails.
            throw error
        }
    }

    public func captureCount() -> Int { manifest.captures.count }

    public func captureRecords() -> [CaptureRecord] {
        manifest.captures.sorted { $0.sequence < $1.sequence }
    }

    @discardableResult
    public func updateComment(sequence: Int, comment: String) throws -> CaptureRecord {
        guard let index = manifest.captures.firstIndex(where: { $0.sequence == sequence }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let normalized = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count <= 750 else { throw SessionError.commentTooLong }
        let existing = manifest.captures[index]
        let updated = CaptureRecord(
            sequence: existing.sequence,
            category: existing.category,
            imageFilename: existing.imageFilename,
            sha256: existing.sha256,
            capturedAt: existing.capturedAt,
            comment: normalized.isEmpty ? nil : normalized
        )
        manifest.captures[index] = updated
        do {
            try Self.writeManifest(manifest, to: sessionURL, fileManager: fileManager)
            return updated
        } catch {
            manifest.captures[index] = existing
            throw error
        }
    }

    @discardableResult
    public func finalizePDF() throws -> URL {
        guard !manifest.captures.isEmpty else { throw SessionError.noCaptures }
        try rebuildCategorizedPDF(records: manifest.captures)
        return sessionURL.appendingPathComponent("notes.pdf")
    }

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
        var destination = sessionURL.appendingPathComponent("notes.pdf")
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
                        startsCategory: index == 0,
                        comment: record.comment
                      ),
                      let page = PDFPage(image: pageImage) else {
                    throw SessionError.cannotCreatePDF
                }
                document.insert(page, at: document.pageCount)
            }
        }

        // Some macOS file providers retain the hidden flag when a dotfile is renamed.
        let temporary = sessionURL.appendingPathComponent("Notes export-\(UUID().uuidString).pdf")
        defer { try? fileManager.removeItem(at: temporary) }
        guard document.write(to: temporary) else { throw SessionError.cannotCreatePDF }
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: temporary, options: .usingNewMetadataOnly)
        } else {
            try fileManager.moveItem(at: temporary, to: destination)
        }
        if try destination.resourceValues(forKeys: [.isHiddenKey]).isHidden == true {
            var visibility = URLResourceValues()
            visibility.isHidden = false
            try destination.setResourceValues(visibility)
        }
    }

    private func makePageImage(for image: NSImage, category: NoteCategory, sequence: Int, capturedAt: Date, startsCategory: Bool, comment: String?) -> NSImage? {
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

        let normalizedComment = comment?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let commentFont = NSFont.systemFont(ofSize: 11)
        let commentParagraph = NSMutableParagraphStyle()
        commentParagraph.lineSpacing = 2
        let commentAttributes: [NSAttributedString.Key: Any] = [
            .font: commentFont,
            .foregroundColor: NSColor(calibratedWhite: 0.18, alpha: 1),
            .paragraphStyle: commentParagraph
        ]
        let commentWidth = pageSize.width - margin * 2 - 20
        let measuredCommentHeight = normalizedComment.isEmpty ? 0 : ceil((normalizedComment as NSString).boundingRect(
            with: NSSize(width: commentWidth, height: 180),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: commentAttributes
        ).height)
        let commentBoxHeight = normalizedComment.isEmpty ? 0 : min(180, measuredCommentHeight + 50)
        let available = NSSize(
            width: pageSize.width - margin * 2,
            height: pageSize.height - margin * 2 - headerHeight - commentBoxHeight
        )
        let scale = min(available.width / image.size.width, available.height / image.size.height)
        let drawSize = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let drawRect = NSRect(
            x: margin + (available.width - drawSize.width) / 2,
            y: margin + commentBoxHeight + (available.height - drawSize.height) / 2,
            width: drawSize.width,
            height: drawSize.height
        )
        image.draw(in: drawRect, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])

        if !normalizedComment.isEmpty {
            let boxRect = NSRect(x: margin, y: margin, width: pageSize.width - margin * 2, height: commentBoxHeight)
            NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
            NSBezierPath(roundedRect: boxRect, xRadius: 7, yRadius: 7).fill()
            "Notes / comments".draw(
                at: NSPoint(x: boxRect.minX + 10, y: boxRect.maxY - 24),
                withAttributes: [
                    .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
                    .foregroundColor: NSColor(calibratedRed: 0.08, green: 0.27, blue: 0.65, alpha: 1)
                ]
            )
            (normalizedComment as NSString).draw(
                with: NSRect(x: boxRect.minX + 10, y: boxRect.minY + 10, width: commentWidth, height: boxRect.height - 40),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: commentAttributes
            )
        }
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
