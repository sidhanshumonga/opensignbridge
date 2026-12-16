import AVFoundation
import OSBCore
import Vision

/// Webcam → Apple Vision hand pose → `HandFrame`, all on-device. Frames are never stored or sent
/// anywhere; only landmark coordinates leave this class.
final class CameraPipeline: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum CameraError: LocalizedError {
        case noCamera
        case cannotAdd
        var errorDescription: String? {
            switch self {
            case .noCamera: "No camera found."
            case .cannotAdd: "Couldn't attach to the camera."
            }
        }
    }

    var onFrame: ((HandFrame) -> Void)?
    /// Also find the signer's nose and eyes each frame (for the pretrained ASL model, which needs to
    /// know where a sign is made). Off by default: it costs extra Vision work per frame.
    var tracksFace = false

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "org.opensignbridge.camera")
    private var configured = false
    private let request: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 2
        return r
    }()

    private let faceRequest = VNDetectFaceLandmarksRequest()

    static var authorization: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }

    static func requestAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    func start() throws {
        if !configured { try configure() }
        queue.async { [session] in
            if !session.isRunning { session.startRunning() }
        }
    }

    func stop() {
        queue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    private func configure() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }

        guard let device = AVCaptureDevice.default(for: .video) else { throw CameraError.noCamera }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraError.cannotAdd }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else { throw CameraError.cannotAdd }
        session.addOutput(output)
        configured = true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let aspect = CGFloat(CVPixelBufferGetWidth(pixels)) / CGFloat(max(1, CVPixelBufferGetHeight(pixels)))
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
        let trackFace = tracksFace
        try? handler.perform(trackFace ? [request, faceRequest] : [request])

        let hands: [HandPose] = (request.results ?? []).map { obs in
            var pts = [CGPoint?](repeating: nil, count: OSBCore.Joint.allCases.count)
            if let all = try? obs.recognizedPoints(.all) {
                for joint in OSBCore.Joint.allCases {
                    if let p = all[joint.visionName], p.confidence > 0.3 {
                        pts[joint.rawValue] = CGPoint(x: p.location.x * aspect, y: p.location.y)
                    }
                }
            }
            return HandPose(points: pts, confidence: obs.confidence)
        }
        let size = CGSize(width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels))
        let face = trackFace ? Self.facePoints(faceRequest.results ?? [], imageSize: size) : nil
        let frame = HandFrame(time: ProcessInfo.processInfo.systemUptime, aspect: aspect, hands: hands, face: face)
        DispatchQueue.main.async { [weak self] in self?.onFrame?(frame) }
    }
}

extension CameraPipeline {
    /// The largest face's nose and eye centres, in OSB coordinates (x in 0...aspect, y up, both in
    /// image heights). Each is the mean of Vision's outline points for that region, which lines up
    /// with the MediaPipe points the model was trained on (see `training/asl/build_notebook.py`).
    static func facePoints(_ faces: [VNFaceObservation], imageSize: CGSize) -> FacePoints? {
        guard let face = faces.max(by: { $0.boundingBox.width < $1.boundingBox.width }),
              let lm = face.landmarks,
              let nose = centre(lm.nose, imageSize), let left = centre(lm.leftEye, imageSize),
              let right = centre(lm.rightEye, imageSize)
        else { return nil }
        return FacePoints(nose: nose, leftEye: left, rightEye: right)
    }

    private static func centre(_ region: VNFaceLandmarkRegion2D?, _ size: CGSize) -> CGPoint? {
        guard let pts = region?.pointsInImage(imageSize: size), !pts.isEmpty, size.height > 0 else { return nil }
        let sum = pts.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        let n = CGFloat(pts.count)
        // Vision image points have a bottom-left origin, like OSB; divide by height for OSB units.
        return CGPoint(x: sum.x / n / size.height, y: sum.y / n / size.height)
    }
}

extension OSBCore.Joint {
    var visionName: VNHumanHandPoseObservation.JointName {
        switch self {
        case .wrist: .wrist
        case .thumbCMC: .thumbCMC
        case .thumbMP: .thumbMP
        case .thumbIP: .thumbIP
        case .thumbTip: .thumbTip
        case .indexMCP: .indexMCP
        case .indexPIP: .indexPIP
        case .indexDIP: .indexDIP
        case .indexTip: .indexTip
        case .middleMCP: .middleMCP
        case .middlePIP: .middlePIP
        case .middleDIP: .middleDIP
        case .middleTip: .middleTip
        case .ringMCP: .ringMCP
        case .ringPIP: .ringPIP
        case .ringDIP: .ringDIP
        case .ringTip: .ringTip
        case .littleMCP: .littleMCP
        case .littlePIP: .littlePIP
        case .littleDIP: .littleDIP
        case .littleTip: .littleTip
        }
    }
}
