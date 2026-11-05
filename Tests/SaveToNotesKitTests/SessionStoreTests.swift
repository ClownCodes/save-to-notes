import AppKit
import PDFKit
import SaveToNotesKit

enum SessionStoreTests {
    static func run() async throws {
        try await savesOrderedImagesAndCategoryPDFsAndSkipsDuplicates()
        try await rejectsInvalidImageWithoutIncrementingSequence()
    }

    private static func savesOrderedImagesAndCategoryPDFsAndSkipsDuplicates() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = try SessionStore(outputFolder: root, now: Date(timeIntervalSince1970: 1_700_000_000))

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
        try expect(FileManager.default.fileExists(atPath: session.appendingPathComponent("images/0001-key-concept.png").path), "Missing first PNG")
        try expect(FileManager.default.fileExists(atPath: session.appendingPathComponent("images/0002-common-mistake.png").path), "Missing second PNG")
        try expect(FileManager.default.fileExists(atPath: session.appendingPathComponent("images/0003-example.png").path), "Missing third PNG")
        let notesPDF = PDFDocument(url: session.appendingPathComponent("notes.pdf"))
        try expect(notesPDF?.pageCount == 3, "Combined PDF should categorize captures without adding divider pages")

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
