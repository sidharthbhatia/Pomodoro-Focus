// Is someone in front of the Mac: input idle time, then a short on-device face check.
import AVFoundation
import CoreGraphics
import Vision

/// Seconds since the last keyboard, mouse or trackpad input. Needs no permission.
func inputIdleSeconds() -> Double {
    guard let anyInput = CGEventType(rawValue: UInt32.max) else { return 0 }
    return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
}

enum Presence: Equatable {
    case present, absent
    case unavailable(String)
}

/// Opens the built-in camera for a few seconds. Frames stay in memory: nothing is saved or sent.
final class CameraCheck: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "pomodorofocus.camera")
    private var session: AVCaptureSession?
    private var done: ((Presence) -> Void)?
    private var frames = 0
    private var run = 0

    static func requestAccess() {
        AVCaptureDevice.requestAccess(for: .video) { _ in }
    }

    /// `done` is called once, on the main queue.
    func look(seconds: Double = 5, done: @escaping (Presence) -> Void) {
        queue.async {
            guard self.session == nil else { return }
            self.done = done
            self.frames = 0
            self.run += 1
            let run = self.run
            guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
                return self.finish(.unavailable("Allow Camera to check if you are there"))
            }
            // Built-in only, so an iPhone used as a camera is never picked.
            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified),
                  let input = try? AVCaptureDeviceInput(device: camera) else {
                return self.finish(.unavailable("Built-in camera not available"))
            }
            let session = AVCaptureSession()
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: self.queue)
            guard session.canAddInput(input), session.canAddOutput(output) else {
                return self.finish(.unavailable("Camera could not start"))
            }
            session.addInput(input)
            session.addOutput(output)
            self.session = session
            session.startRunning()
            self.queue.asyncAfter(deadline: .now() + seconds) {
                guard self.run == run, self.done != nil else { return }
                // No frames means the camera did not work, not that nobody is there.
                self.finish(self.frames > 10 ? .absent : .unavailable("Camera gave no picture"))
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard done != nil, let image = CMSampleBufferGetImageBuffer(buffer) else { return }
        frames += 1
        guard frames % 5 == 0 else { return }
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cvPixelBuffer: image).perform([request])
        if request.results?.isEmpty == false { finish(.present) }
    }

    private func finish(_ result: Presence) {
        session?.stopRunning()
        session = nil
        guard let done else { return }
        self.done = nil
        DispatchQueue.main.async { done(result) }
    }
}
