import AppKit
import SaveToNotesKit

enum ImageCropperTests {
    static func run() throws {
        try convertsBottomLeftSelectionToImageCoordinates()
        try emptySelectionReturnsFullImage()
    }

    private static func convertsBottomLeftSelectionToImageCoordinates() throws {
        let image = try makeImage(width: 100, height: 100)
        let crop = try require(ImageCropper.crop(
            image,
            selection: CGRect(x: 10, y: 20, width: 30, height: 40),
            overlaySize: CGSize(width: 100, height: 100)
        ), "Expected crop")
        try expect(crop.width == 30, "Expected crop width 30, got \(crop.width)")
        try expect(crop.height == 40, "Expected crop height 40, got \(crop.height)")
    }

    private static func emptySelectionReturnsFullImage() throws {
        let image = try makeImage(width: 80, height: 60)
        let crop = try require(ImageCropper.crop(image, selection: nil, overlaySize: CGSize(width: 80, height: 60)), "Expected full image")
        try expect(crop.width == 80, "Expected full width")
        try expect(crop.height == 60, "Expected full height")
    }

    private static func makeImage(width: Int, height: Int) throws -> CGImage {
        let context = try require(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), "Unable to make bitmap context")
        context.setFillColor(NSColor.systemBlue.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try require(context.makeImage(), "Unable to make image")
    }
}
