import CoreImage
import CoreMedia
import Foundation
import ScreenCaptureKit

final class OneShotStreamCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let stream: SCStream
    private let outputQueue = DispatchQueue(label: "local.savetonotes.frame-output", qos: .userInitiated)
    private let lock = NSLock()
    private var continuation: CheckedContinuation<CGImage, Error>?

    private init(filter: SCContentFilter, configuration: SCStreamConfiguration) {
        stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        super.init()
    }

    static func capture(filter: SCContentFilter, configuration: SCStreamConfiguration) async throws -> CGImage {
        let capture = OneShotStreamCapture(filter: filter, configuration: configuration)
        return try await capture.start()
    }

    private func start() async throws -> CGImage {
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: outputQueue)
        return try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            self.continuation = continuation
            lock.unlock()

            Task {
                do {
                    try await stream.startCapture()
                } catch {
                    finish(.failure(error))
                }
            }

            outputQueue.asyncAfter(deadline: .now() + 8) { [weak self] in
                self?.finish(.failure(NSError(
                    domain: "SaveToNotes.Capture",
                    code: 5,
                    userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for a frame from the selected tutoring view."]
                )))
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              sampleBuffer.isValid,
              let pixelBuffer = sampleBuffer.imageBuffer else { return }
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        let context = CIContext(options: [.cacheIntermediates: false])
        guard let cgImage = context.createCGImage(image, from: image.extent) else { return }
        finish(.success(cgImage))
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        finish(.failure(error))
    }

    private func finish(_ result: Result<CGImage, Error>) {
        lock.lock()
        guard let continuation else {
            lock.unlock()
            return
        }
        self.continuation = nil
        lock.unlock()

        continuation.resume(with: result)
        Task { try? await stream.stopCapture() }
    }
}
