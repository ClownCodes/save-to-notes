import AppKit
import Foundation
import ScreenCaptureKit

enum CaptureKind: String, Codable {
    case display
    case window
}

struct CapturePreference: Codable {
    let kind: CaptureKind
    let id: UInt32
    let name: String
    let ownerName: String?
    let windowTitle: String?
}

struct AppSettings: Codable {
    let source: CapturePreference?
    let outputPath: String
    let outputBookmark: Data?
}

final class SettingsStore {
    private let defaults: UserDefaults
    private let key = "SaveToNotes.settings.v1"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func load() -> AppSettings? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(AppSettings.self, from: data)
    }

    func save(source: CapturePreference? = nil, outputURL: URL) throws {
        let bookmark = try? outputURL.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        let settings = AppSettings(source: source, outputPath: outputURL.path, outputBookmark: bookmark)
        defaults.set(try JSONEncoder().encode(settings), forKey: key)
    }

    func resolveOutputURL(from settings: AppSettings) -> URL {
        if let bookmark = settings.outputBookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) {
                _ = url.startAccessingSecurityScopedResource()
                return url
            }
        }
        return URL(fileURLWithPath: settings.outputPath, isDirectory: true)
    }
}

enum AvailableSource {
    case display(SCDisplay, String)
    case window(SCWindow, String)

    var label: String {
        switch self {
        case .display(_, let label), .window(_, let label): return label
        }
    }

    var preference: CapturePreference {
        switch self {
        case .display(let display, let label):
            return CapturePreference(kind: .display, id: display.displayID, name: label, ownerName: nil, windowTitle: nil)
        case .window(let window, let label):
            return CapturePreference(
                kind: .window,
                id: window.windowID,
                name: label,
                ownerName: window.owningApplication?.applicationName,
                windowTitle: window.title
            )
        }
    }
}

enum SourceResolver {
    static func availableSources() async throws -> ([AvailableSource], SCShareableContent) {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        var sources: [AvailableSource] = []
        for (index, display) in content.displays.enumerated() {
            let name = displayName(for: display.displayID) ?? "Display \(index + 1)"
            sources.append(.display(display, "Entire display — \(name)"))
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let windows = content.windows
            .filter { window in
                window.owningApplication?.processID != ownPID &&
                window.frame.width >= 160 && window.frame.height >= 100 &&
                !(window.title ?? "").isEmpty
            }
            .sorted {
                let a = "\($0.owningApplication?.applicationName ?? "") \($0.title ?? "")"
                let b = "\($1.owningApplication?.applicationName ?? "") \($1.title ?? "")"
                return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
            }
        for window in windows {
            let owner = window.owningApplication?.applicationName ?? "Application"
            sources.append(.window(window, "Window — \(owner): \(window.title ?? "Untitled")"))
        }
        return (sources, content)
    }

    static func resolve(_ preference: CapturePreference) async throws -> (AvailableSource, SCShareableContent) {
        let (sources, content) = try await availableSources()
        if let exact = sources.first(where: {
            switch $0 {
            case .display(let display, _): return preference.kind == .display && display.displayID == preference.id
            case .window(let window, _): return preference.kind == .window && window.windowID == preference.id
            }
        }) { return (exact, content) }

        if preference.kind == .window,
           let matched = sources.first(where: {
               guard case .window(let window, _) = $0 else { return false }
               return window.owningApplication?.applicationName == preference.ownerName && window.title == preference.windowTitle
           }) { return (matched, content) }
        throw NSError(domain: "SaveToNotes.Source", code: 1, userInfo: [NSLocalizedDescriptionKey: "The configured tutoring view is no longer available. Open it, then choose it again in Settings."])
    }

    private static func displayName(for id: CGDirectDisplayID) -> String? {
        NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        })?.localizedName
    }
}
