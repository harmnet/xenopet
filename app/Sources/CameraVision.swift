import Foundation
import AVFoundation
import Vision
import CoreImage
import AppKit

// ------------------------------------------------------------
//  Camera + local Vision face detection + cloud VLM analysis
//  for 焰光桌宠 0.4.0
// ------------------------------------------------------------

final class CameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.qkzz.xenopet.camera.queue")
    private let ciContext = CIContext(options: nil)
    private var latestBuffer: CVPixelBuffer?
    private var configured = false
    private(set) var running = false
    private(set) var deviceName = ""
    private(set) var frameCount = 0
    let device: AVCaptureDevice

    init(device: AVCaptureDevice) { self.device = device; super.init() }

    static func allDevices() -> [AVCaptureDevice] {
        let ds = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external],
                                                   mediaType: .video, position: .unspecified)
        var seen = Set<String>(); var out: [AVCaptureDevice] = []
        for d in ds.devices where !seen.contains(d.uniqueID) { seen.insert(d.uniqueID); out.append(d) }
        return out
    }

    static func preferredDevice() -> AVCaptureDevice? {
        return allDevices().first ?? AVCaptureDevice.default(for: .video)
    }

    func start() -> Bool {
        if running { return true }
        if !configured {
            session.beginConfiguration()
            session.sessionPreset = .vga640x480
            let dev = device
            deviceName = dev.localizedName
            guard let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) else { return false }
            session.addInput(input)
            let out = AVCaptureVideoDataOutput()
            out.alwaysDiscardsLateVideoFrames = true
            out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)]
            out.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddOutput(out) else { return false }
            session.addOutput(out)
            session.commitConfiguration()
            configured = true
        }
        session.startRunning()
        running = session.isRunning
        return running
    }

    func stop() {
        if running { session.stopRunning(); running = false }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if let pb = CMSampleBufferGetImageBuffer(sampleBuffer) { latestBuffer = pb; frameCount += 1 }
    }

    /// Latest camera frame, optionally downscaled so the longest side <= maxSide.
    func snapshot(maxSide: CGFloat = 640) -> CGImage? {
        guard let pb = latestBuffer else { return nil }
        let ci = CIImage(cvPixelBuffer: pb)
        guard let cg = ciContext.createCGImage(ci, from: ci.extent) else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let s = min(1, maxSide / max(w, h))
        if s >= 1 { return cg }
        let nw = max(1, Int(w * s)), nh = max(1, Int(h * s))
        guard let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return cg }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        return ctx.makeImage() ?? cg
    }
}

func jpegData(from cg: CGImage, quality: CGFloat = 0.72) -> Data? {
    let rep = NSBitmapImageRep(cgImage: cg)
    return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
}

struct FaceInfo {
    let faceRect: CGRect   // pixel coords, top-left origin
    let faceImage: CGImage
}

/// Largest face in the frame, cropped with a little padding.
func detectLargestFace(in cg: CGImage) -> FaceInfo? {
    let req = VNDetectFaceRectanglesRequest()
    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    do { try handler.perform([req]) } catch { return nil }
    guard let results = req.results, !results.isEmpty else { return nil }
    let obs = results.sorted {
        $0.boundingBox.width * $0.boundingBox.height > $1.boundingBox.width * $1.boundingBox.height
    }.first!
    let W = CGFloat(cg.width), H = CGFloat(cg.height)
    let bb = obs.boundingBox
    var r = CGRect(x: bb.minX * W, y: (1 - bb.maxY) * H, width: bb.width * W, height: bb.height * H)
    let padW = r.width * 0.25, padH = r.height * 0.25
    r = r.insetBy(dx: -padW, dy: -padH).intersection(CGRect(x: 0, y: 0, width: W, height: H))
    guard let cropped = cg.cropping(to: r) else { return nil }
    return FaceInfo(faceRect: r, faceImage: cropped)
}

func featurePrint(of cg: CGImage) -> VNFeaturePrintObservation? {
    let req = VNGenerateImageFeaturePrintRequest()
    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    do { try handler.perform([req]) } catch { return nil }
    return (req.results ?? []).first
}

struct VisionAnalysis {
    var present: Bool = false
    var state: String = "unknown"
    var confidence: Double = 0
    var summary: String = ""
    var suggestion: String = ""
    var activity: String = ""
    var activities: [String] = []
    var emotion: String = "neutral"
    var emotionConfidence: Double = 0
    var emotionIntensity: Double = 0
}

enum OpenDesignVision {
    static let endpoint = URL(string: "http://127.0.0.1:8899/v1/chat/completions")!
    static let model = "deepseek-v4.1-flash-1214"

    /// API key saved by DSH for the open-design provider.
    static func apiKey() -> String? {
        if let env = ProcessInfo.processInfo.environment["OPEN_DESIGN_API_KEY"], !env.isEmpty { return env }
        let p = NSHomeDirectory() + "/.dsh/.credentials.yaml"
        guard let text = try? String(contentsOfFile: p, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("OPEN_DESIGN_API_KEY:") {
                var v = String(t.dropFirst("OPEN_DESIGN_API_KEY:".count)).trimmingCharacters(in: .whitespaces)
                v = v.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                return v.isEmpty ? nil : v
            }
        }
        return nil
    }

    static let prompt = """
    你是桌宠的“眼睛”。这张图来自主人电脑的摄像头，可能拍到桌面和房间。
    请只根据画面中看得见的线索判断，不要猜身份、年龄、性别、种族，也不要做医学诊断。
    只输出一个 JSON 对象，不要 markdown，不要解释：
    {"present": true/false, "state": "focus|tired|happy|stressed|distracted|away", "confidence": 0.0,
     "emotion": "neutral|calm|happy|excited|content|amused|focused|tired|sleepy|stressed|frustrated|sad|bored|surprised|anxious|confused|annoyed|thoughtful",
     "emotion_confidence": 0.0, "emotion_intensity": 0.0,
     "activities": ["最多 2 个，从下面的列表里选，按主要程度排序"],
     "summary": "不超过18个字的中文观察", "suggestion": "一句不超过24字的关心话，没有就空字符串"}

    activities 只能从这些词里选：
    typing=打字; reading=阅读; phone=看手机; drinking=喝水; eating=吃东西; video=看视频; gaming=打游戏;
    thinking=思考; stretching=伸懒腰; yawning=打哈欠; rubbing_eyes=揉眼睛; touching_face=摸脸/扶额;
    leaning_back=往后靠; looking_away=看向别处; talking=说话; listening=听/戴耳机听; laughing=笑;
    smiling=微笑; frowning=皱眉; sneezing=打喷嚏; covering_mouth=捂嘴; resting_chin=托腮;
    head_down=低头; head_prone=趴着; wearing_headphones=戴耳机; none=没明显动作

    state 是较粗的整体状态：focus=看屏幕/工作；tired=打哈欠、揉眼、低头、闭眼；happy=微笑；stressed=皱眉、托腮、烦躁；distracted=看手机、东张西望；away=画面里没人。
    emotion 是根据表情和姿态推断的情绪，不确定就填 neutral 并降低 confidence；
    activities 是具体动作（0-2 个），看不清就用 ["none"]；emotion_intensity 是情绪强度 0.0-1.0。
    """

    static func analyze(jpeg: Data, completion: @escaping (Result<VisionAnalysis, Error>) -> Void) {
        guard let key = apiKey() else {
            completion(.failure(NSError(domain: "xenopet", code: 1,
                                        userInfo: [NSLocalizedDescriptionKey: "没有找到 OPEN_DESIGN_API_KEY"])))
            return
        }
        var req = URLRequest(url: endpoint, timeoutInterval: 120)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let dataURL = "data:image/jpeg;base64," + jpeg.base64EncodedString()
        let payload: [String: Any] = [
            "model": model,
            "max_tokens": 1500,
            "temperature": 0.2,
            "messages": [
                ["role": "user", "content": [
                    ["type": "text", "text": prompt],
                    ["type": "image_url", "image_url": ["url": dataURL]]
                ]]
            ]
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return }
        req.httpBody = body
        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error { completion(.failure(error)); return }
            guard let data = data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(.failure(NSError(domain: "xenopet", code: 2,
                                            userInfo: [NSLocalizedDescriptionKey: "云端返回无法解析"])))
                return
            }
            if let err = obj["error"] as? [String: Any] {
                let msg = (err["message"] as? String) ?? "云端错误"
                completion(.failure(NSError(domain: "xenopet", code: 3,
                                            userInfo: [NSLocalizedDescriptionKey: msg])))
                return
            }
            if let choices = obj["choices"] as? [[String: Any]],
               let message = choices.first?["message"] as? [String: Any],
               let content = message["content"] as? String, !content.isEmpty {
                completion(.success(parseContent(content)))
                return
            }
            let snippet = String(data: data, encoding: .utf8)?.prefix(300) ?? ""
            completion(.failure(NSError(domain: "xenopet", code: 4,
                                        userInfo: [NSLocalizedDescriptionKey: "云端没有返回内容: \(snippet)"])))
        }.resume()
    }

    static func parseContent(_ content: String) -> VisionAnalysis {
        var s = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if let a = s.range(of: "{"), let b = s.range(of: "}", options: .backwards) {
            s = String(s[a.lowerBound...b.lowerBound])
        }
        guard let d = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            return VisionAnalysis(present: false, state: "unknown", confidence: 0, summary: content.prefix(40).description, suggestion: "")
        }
        let present = (obj["present"] as? Bool) ?? ((obj["state"] as? String) != "away")
        let state = (obj["state"] as? String) ?? "unknown"
        let conf = (obj["confidence"] as? NSNumber)?.doubleValue ?? 0
        let summary = (obj["summary"] as? String) ?? ""
        let suggestion = (obj["suggestion"] as? String) ?? ""
        let activity = (obj["activity"] as? String) ?? ""
        var activities: [String] = []
        if let arr = obj["activities"] as? [String] { activities = arr }
        else if let arr = obj["activities"] as? [[String: Any]] { activities = arr.compactMap { $0["name"] as? String } }
        if activities.isEmpty, !activity.isEmpty { activities = [activity] }
        if activities.isEmpty { activities = ["none"] }
        let emotion = (obj["emotion"] as? String)?.lowercased() ?? "neutral"
        let emoConf = (obj["emotion_confidence"] as? NSNumber)?.doubleValue ?? 0
        let emoInt = (obj["emotion_intensity"] as? NSNumber)?.doubleValue ?? 0
        return VisionAnalysis(present: present, state: state, confidence: conf, summary: summary, suggestion: suggestion,
                              activity: activity.isEmpty ? activities[0] : activity, activities: activities,
                              emotion: emotion, emotionConfidence: emoConf, emotionIntensity: emoInt)
    }
}
