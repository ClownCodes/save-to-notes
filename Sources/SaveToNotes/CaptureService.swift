import AppKit
import ScreenCaptureKit
import SaveToNotesKit

enum CaptureService {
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
        let configuration = SCStreamConfiguration()
        configuration.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
        configuration.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
        configuration.showsCursor = true
        configuration.ignoreShadowsSingleWindow = true
        configuration.captureResolution = .best
        configuration.queueDepth = 3
        let image = try await OneShotStreamCapture.capture(filter: filter, configuration: configuration)
        guard let cropped = ImageCropper.crop(image, selection: selection, overlaySize: overlaySize),
              let data = ImageCropper.pngData(from: cropped) else {
            throw NSError(domain: "SaveToNotes.Capture", code: 2, userInfo: [NSLocalizedDescriptionKey: "The selected area could not be converted to a PNG image."])
        }
        return data
    }
}
