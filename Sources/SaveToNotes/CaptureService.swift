import AppKit
import OSLog
import ScreenCaptureKit
import SaveToNotesKit

enum CaptureService {
    private static let logger = Logger(subsystem: "local.savetonotes.app", category: "Capture")

    struct SourceUnavailable: LocalizedError {
        var errorDescription: String? {
            "Capture unavailable. Click a category to choose the tutoring view again."
        }
    }

    static func sourceFrame(for filter: SCContentFilter) -> CGRect {
        if #available(macOS 15.2, *) {
            if let display = filter.includedDisplays.first,
               let screen = NSScreen.screens.first(where: {
                   ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display.displayID
               }) {
                return screen.frame
            }
            if let window = filter.includedWindows.first {
                return appKitFrame(fromQuartzFrame: window.frame)
            }
        }
        return appKitFrame(fromQuartzFrame: filter.contentRect)
    }

    private static func appKitFrame(fromQuartzFrame frame: CGRect) -> CGRect {
        let bestScreen = NSScreen.screens.max { lhs, rhs in
            intersectionArea(frame, quartzBounds(for: lhs)) < intersectionArea(frame, quartzBounds(for: rhs))
        }
        guard let screen = bestScreen else { return .zero }
        let quartz = quartzBounds(for: screen)
        return CGRect(
            x: screen.frame.minX + (frame.minX - quartz.minX),
            y: screen.frame.minY + (quartz.maxY - frame.maxY),
            width: frame.width,
            height: frame.height
        )
    }

    private static func quartzBounds(for screen: NSScreen) -> CGRect {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return .zero }
        return CGDisplayBounds(number.uint32Value)
    }

    private static func intersectionArea(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }

    static func capture(filter: SCContentFilter, selection: CGRect?, overlaySize: CGSize) async throws -> Data {
        let width = filter.contentRect.width * CGFloat(filter.pointPixelScale)
        let height = filter.contentRect.height * CGFloat(filter.pointPixelScale)
        guard width.isFinite, height.isFinite, width >= 1, height >= 1,
              width < CGFloat(Int.max), height < CGFloat(Int.max) else {
            throw SourceUnavailable()
        }
        let configuration = SCStreamConfiguration()
        configuration.width = Int(width)
        configuration.height = Int(height)
        configuration.showsCursor = true
        configuration.ignoreShadowsSingleWindow = true
        configuration.captureResolution = .best
        configuration.queueDepth = 3
        let image: CGImage
        do {
            image = try await OneShotStreamCapture.capture(filter: filter, configuration: configuration)
        } catch {
            let streamError = error as NSError
            logger.error("Stream capture failed: \(streamError.domain, privacy: .public) (\(streamError.code))")
            do {
                image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            } catch {
                let screenshotError = error as NSError
                logger.error("Single-frame capture failed: \(screenshotError.domain, privacy: .public) (\(screenshotError.code))")
                throw SourceUnavailable()
            }
        }
        guard let cropped = ImageCropper.crop(image, selection: selection, overlaySize: overlaySize),
              let data = ImageCropper.pngData(from: cropped) else {
            throw NSError(domain: "SaveToNotes.Capture", code: 2, userInfo: [NSLocalizedDescriptionKey: "The selected area could not be converted to a PNG image."])
        }
        return data
    }
}
