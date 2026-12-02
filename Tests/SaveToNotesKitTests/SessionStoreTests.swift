import AppKit
import PDFKit
import SaveToNotesKit

enum SessionStoreTests {
    static func run() async throws {
        try await savesOrderedImagesThenFinalizesCategorizedPDFWithCommentsAndSkipsDuplicates()
        try await rejectsInvalidImageWithoutIncrementingSequence()
        try await savesBehaviorReportLocallyAndRejectsInvalidReport()
    }

    private static func savesOrderedImagesThenFinalizesCategorizedPDFWithCommentsAndSkipsDuplicates() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        guard let startedAt = Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2026, month: 11, day: 26, hour: 14, minute: 5, second: 9)
        ) else { throw TestFailure.message("Unable to create session start time") }
        let store = try SessionStore(outputFolder: root, now: startedAt)

        let blue = try png(color: .systemBlue)
        let red = try png(color: .systemRed)
        let green = try png(color: .systemGreen)
        let first = try await store.save(pngData: blue, category: .keyConcept)
        let duplicate = try await store.save(pngData: blue, category: .commonMistake)
        let second = try await store.save(pngData: red, category: .commonMistake)
        let third = try await store.save(pngData: green, category: .example)

        guard case .saved(let firstRecord) = first else { throw TestFailure.message("Expected first save") }
        guard case .duplicate(let existing) = duplicate else { throw TestFailure.message("Expected duplicate") }
        guard case .saved(let secondRecord) = second else { throw TestFailure.message("Expected second save") }
        guard case .saved(let thirdRecord) = third else { throw TestFailure.message("Expected third save") }
        try expect(firstRecord.sequence == 1, "First sequence should be 1")
        try expect(existing.sequence == 1, "Duplicate should reference sequence 1")
        try expect(secondRecord.sequence == 2, "Second unique capture should be sequence 2")
        try expect(thirdRecord.sequence == 3, "Third unique capture should be sequence 3")
        let count = await store.captureCount()
        try expect(count == 3, "Expected three unique captures")

        let session = await store.sessionURL
        try expect(session.lastPathComponent.hasPrefix("Save to Notes 2026-11-26_14-05-09 "), "Folder name should use the session start date and time")
        try expect(FileManager.default.fileExists(atPath: session.appendingPathComponent("images/0001-key-concept.png").path), "Missing first PNG")
        try expect(FileManager.default.fileExists(atPath: session.appendingPathComponent("images/0002-common-mistake.png").path), "Missing second PNG")
        try expect(FileManager.default.fileExists(atPath: session.appendingPathComponent("images/0003-example.png").path), "Missing third PNG")
        try expect(!FileManager.default.fileExists(atPath: session.appendingPathComponent("notes.pdf").path), "PDF must not be generated until the session is finished")

        let note = "This formula is the key step. Check the sign before simplifying."
        let updated = try await store.updateComment(sequence: 1, comment: note)
        try expect(updated.comment == note, "Updated comment should be returned")
        let records = await store.captureRecords()
        try expect(records.first?.comment == note, "Comment should remain attached to its screenshot")
        var longCommentRejected = false
        do {
            _ = try await store.updateComment(sequence: 1, comment: String(repeating: "x", count: 751))
        } catch {
            longCommentRejected = true
        }
        try expect(longCommentRejected, "Comments longer than 750 characters should be rejected")
        let manifestData = try Data(contentsOf: session.appendingPathComponent("session.json"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(SessionManifest.self, from: manifestData)
        try expect(manifest.createdAt == startedAt, "Manifest should record the same session start used to name the folder")
        try expect(manifest.captures.first?.comment == note, "Comment should be saved in the session manifest")

        let finalizedURL = try await store.finalizePDF()
        try expect(finalizedURL == session.appendingPathComponent("notes.pdf"), "Finalization should return the combined PDF URL")
        let notesPDF = PDFDocument(url: session.appendingPathComponent("notes.pdf"))
        try expect(notesPDF?.pageCount == 3, "Combined PDF should categorize captures without adding divider pages")
        let initialVisibility = try finalizedURL.resourceValues(forKeys: [.isHiddenKey])
        try expect(initialVisibility.isHidden == false, "A new PDF should be visible in Finder")

        var hiddenURL = finalizedURL
        var visibility = URLResourceValues()
        visibility.isHidden = true
        try hiddenURL.setResourceValues(visibility)
        let reopenedURL = session.appendingPathComponent("notes.pdf")
        let hiddenVisibility = try reopenedURL.resourceValues(forKeys: [.isHiddenKey])
        try expect(hiddenVisibility.isHidden == true, "The regression fixture should start hidden")
        let regeneratedURL = try await store.finalizePDF()
        let regeneratedVisibility = try regeneratedURL.resourceValues(forKeys: [.isHiddenKey])
        try expect(regeneratedVisibility.isHidden == false, "Regeneration should replace the hidden PDF with a visible one")
        try expect(PDFDocument(url: regeneratedURL)?.pageCount == 3, "The regenerated PDF should still contain every capture")

        if let fixturePath = ProcessInfo.processInfo.environment["SAVE_TO_NOTES_PDF_FIXTURE"] {
            let fixtureURL = URL(fileURLWithPath: fixturePath)
            try FileManager.default.createDirectory(at: fixtureURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: fixtureURL)
            try FileManager.default.copyItem(at: session.appendingPathComponent("notes.pdf"), to: fixtureURL)
        }
    }

    private static func rejectsInvalidImageWithoutIncrementingSequence() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = try SessionStore(outputFolder: root)
        var rejected = false
        do {
            _ = try await store.save(pngData: Data("not an image".utf8), category: .example)
        } catch {
            rejected = true
        }
        try expect(rejected, "Expected invalid image error")
        let count = await store.captureCount()
        try expect(count == 0, "Invalid image must not increment capture count")
        var emptyFinalizationRejected = false
        do {
            _ = try await store.finalizePDF()
        } catch {
            emptyFinalizationRejected = true
        }
        try expect(emptyFinalizationRejected, "An empty session must not create a PDF")
    }

    private static func savesBehaviorReportLocallyAndRejectsInvalidReport() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = try SessionStore(outputFolder: root, now: Date(timeIntervalSince1970: 1_700_000_000))
        let reportedAt = Date(timeIntervalSince1970: 1_700_000_100)
        let report = BehaviorReport(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            reportedAt: reportedAt,
            concerns: [.harassment, .threat],
            urgency: .high,
            personInvolved: "Student A",
            details: "Repeated insulting messages and a threat.",
            actionTaken: "Paused the session and informed the coordinator."
        )
        let record = try await store.saveBehaviorReport(report)
        try expect(record.sequence == 1, "First behavior report should be sequence 1")
        let session = await store.sessionURL
        let jsonURL = session.appendingPathComponent(record.jsonFilename)
        let textURL = session.appendingPathComponent(record.textFilename)
        try expect(FileManager.default.fileExists(atPath: jsonURL.path), "Missing structured behavior report")
        try expect(FileManager.default.fileExists(atPath: textURL.path), "Missing readable behavior report")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(BehaviorReport.self, from: Data(contentsOf: jsonURL))
        try expect(decoded == report, "Saved behavior report should round-trip through JSON")
        let readable = try String(contentsOf: textURL, encoding: .utf8)
        try expect(readable.contains("Harassment or bullying"), "Readable report should include selected behavior types")
        try expect(readable.contains("Repeated insulting messages"), "Readable report should include the description")

        var rejected = false
        do {
            _ = try await store.saveBehaviorReport(BehaviorReport(
                concerns: [],
                urgency: .low,
                personInvolved: "",
                details: "",
                actionTaken: ""
            ))
        } catch {
            rejected = true
        }
        try expect(rejected, "An incomplete behavior report should be rejected")
        let count = await store.behaviorReportCount()
        try expect(count == 1, "Rejected behavior report must not advance report order")
    }

    private static func png(color: NSColor) throws -> Data {
        let image = NSImage(size: NSSize(width: 120, height: 80))
        image.lockFocus()
        color.setFill()
        NSRect(x: 0, y: 0, width: 120, height: 80).fill()
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let data = bitmap.representation(using: .png, properties: [:]) else {
            throw TestFailure.message("Unable to create test PNG")
        }
        return data
    }
}
