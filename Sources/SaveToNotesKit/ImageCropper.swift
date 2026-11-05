import AppKit
import Foundation

public enum ImageCropper {
    /// Crops using a selection expressed in the overlay's lower-left coordinate system.
    public static func crop(_ image: CGImage, selection: CGRect?, overlaySize: CGSize) -> CGImage? {
        guard let selection, selection.width >= 3, selection.height >= 3,
              overlaySize.width > 0, overlaySize.height > 0 else { return image }

        let scaleX = CGFloat(image.width) / overlaySize.width
        let scaleY = CGFloat(image.height) / overlaySize.height
        // CGImage uses a top-left origin, while AppKit view coordinates here are lower-left.
        let pixelRect = CGRect(
            x: selection.minX * scaleX,
            y: (overlaySize.height - selection.maxY) * scaleY,
            width: selection.width * scaleX,
            height: selection.height * scaleY
        ).integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard pixelRect.width > 0, pixelRect.height > 0 else { return nil }
        return image.cropping(to: pixelRect)
    }

    public static func pngData(from image: CGImage) -> Data? {
        let bitmap = NSBitmapImageRep(cgImage: image)
        return bitmap.representation(using: .png, properties: [:])
    }
}
