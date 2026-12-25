import AppKit
import WebKit
import ApplicationServices
import AVFoundation
import Vision

// ------------------------------------------------------------
//  焰光桌宠 — a small, native macOS desktop companion
//  Swift + AppKit (transparent panel) + WKWebView (UI)
//  It listens to global key-down events (Input Monitoring) and
//  turns them into little key bubbles, bounces and voice lines.
// ------------------------------------------------------------

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class PetWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, NSMenuDelegate {
    var panel: PetPanel!
    var webView: WKWebView!
    var statusItem: NSStatusItem?
    var eventTap: CFMachPort?
    var eventTapSource: CFRunLoopSource?
    var mouseTimer: Timer?
    var permissionTimer: Timer?

    var lastPermission: Bool = false
    var pageReady = false
    var lastGazeX: Double = 9
    var lastGazeY: Double = 9
    var dragging = false
    var dragOffset = NSPoint.zero
    var snapshotPath: String?
    var snapshotDelay: TimeInterval = 2.8
    var queryString: String = ""

    let defaults = UserDefaults.standard
    let W: CGFloat = 430
    let H: CGFloat = 600
    var petScale: CGFloat = 1

    // ---- camera + cloud vision ----
    var camera: CameraController?
    var cameraDeviceUID: String?
    var cameraEnabled = false
    var visionTimer: Timer?
    var visionBusy = false
    var ownerFeature: VNFeaturePrintObservation?
    var lastVisionState: String = ""
    var lastVisionPayload: [String: Any] = [:]

    private func appLog(_ message: String) {
        let line = "[xenopet] " + message + "\n"
        if let data = line.data(using: .utf8) {
            let url = URL(fileURLWithPath: "/tmp/xenopet.log")
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(data); try? h.close()
            } else {
                try? data.write(to: url)
            }
        }
        FileHandle.standardError.write(Data(line.utf8))
    }

    // ---------------- lifecycle ----------------
    func applicationDidFinishLaunching(_ notification: Notification) {
        parseArguments()
        createWindow()
        createStatusItem()
        startMouseTracking()
        startPermissionWatch()
        cameraDeviceUID = defaults.string(forKey: "cameraDeviceUID")
        loadOwnerFaceIfAny()
        appLog("cameras: \(CameraController.allDevices().map { $0.localizedName + "/" + $0.uniqueID.prefix(8) })")
        appLog("camera boot: enabled=\(defaults.bool(forKey: "cameraEnabled")) auth=\(cameraAuthString()) owner=\(ownerFeature != nil)")
        if defaults.bool(forKey: "cameraEnabled"), AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
            enableCamera()
        }

        if !CGPreflightListenEventAccess() {
            // System prompt: System Settings → Privacy & Security → Input Monitoring.
            _ = CGRequestListenEventAccess()
        }
        refreshPermission(force: true)
        appLog("launched; permission=\(CGPreflightListenEventAccess()) snapshot=\(snapshotPath ?? "-")")
    }

    func applicationWillTerminate(_ notification: Notification) {
        saveWindowOrigin()
        if let timer = mouseTimer { timer.invalidate() }
        if let timer = permissionTimer { timer.invalidate() }
        if let timer = visionTimer { timer.invalidate() }
        camera?.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func parseArguments() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            snapshotPath = args[i + 1]
        }
        if let i = args.firstIndex(of: "--snapshot-delay"), i + 1 < args.count, let v = Double(args[i + 1]) {
            snapshotDelay = v
        }
        if let i = args.firstIndex(of: "--query"), i + 1 < args.count {
            queryString = args[i + 1]
        }
    }

    // ---------------- window ----------------
    func defaultOrigin() -> NSPoint {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: vf.maxX - W * petScale - 26, y: vf.minY + 92)
    }

    func frameIsReachable(_ f: NSRect) -> Bool {
        for s in NSScreen.screens {
            let i = s.visibleFrame.intersection(f)
            if !i.isNull && i.width >= 80 && i.height >= 80 { return true }
        }
        return false
    }

    func savedOrigin() -> NSPoint? {
        guard defaults.object(forKey: "windowX") != nil, defaults.object(forKey: "windowY") != nil else { return nil }
        let p = NSPoint(x: defaults.double(forKey: "windowX"), y: defaults.double(forKey: "windowY"))
        return p
    }

    func createWindow() {
        if defaults.object(forKey: "petScale") != nil {
            petScale = CGFloat(max(0.7, min(1.5, defaults.double(forKey: "petScale"))))
        }
        let startW = W * petScale
        let startH = H * petScale
        let screenRect = NSRect(x: 0, y: 0, width: startW, height: startH)
        let style: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        panel = PetPanel(contentRect: screenRect, styleMask: style, backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.ignoresMouseEvents = false
        panel.title = "焰光桌宠"

        if let saved = savedOrigin() {
            let f = NSRect(origin: saved, size: NSSize(width: startW, height: startH))
            if frameIsReachable(f) {
                panel.setFrame(f, display: false)
            } else {
                appLog("saved origin is off-screen; resetting to default position")
                panel.setFrame(NSRect(origin: defaultOrigin(), size: NSSize(width: startW, height: startH)), display: false)
            }
        } else {
            panel.setFrame(NSRect(origin: defaultOrigin(), size: NSSize(width: startW, height: startH)), display: false)
        }

        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(self, name: "pet")
        let wv = PetWebView(frame: NSRect(x: 0, y: 0, width: startW, height: startH), configuration: config)
        wv.autoresizingMask = [.width, .height]
        wv.navigationDelegate = self
        wv.setValue(false, forKey: "drawsBackground")
        wv.underPageBackgroundColor = .clear
        if wv.responds(to: Selector(("setInspectable:"))) { wv.setValue(true, forKey: "inspectable") }
        webView = wv

        panel.contentView = wv

        var htmlURL = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web")
        if htmlURL == nil {
            // development fallback: app/build/焰光桌宠.app → ../web
            let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
            let candidate = exe.deletingLastPathComponent().appendingPathComponent("web/index.html")
            if FileManager.default.fileExists(atPath: candidate.path) { htmlURL = candidate }
        }
        guard let url = htmlURL else {
            appLog("ERROR: index.html not found")
            return
        }
        var loadURL = url
        if !queryString.isEmpty, var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            c.query = queryString
            if let qurl = c.url { loadURL = qurl }
        }
        webView.loadFileURL(loadURL, allowingReadAccessTo: url.deletingLastPathComponent())
        panel.orderFrontRegardless()
        appLog("frame=\(panel.frame) visible=\(panel.isVisible) active=\(NSApp.isActive)")
    }

    func saveWindowOrigin() {
        guard panel != nil else { return }
        defaults.set(panel.frame.origin.x, forKey: "windowX")
        defaults.set(panel.frame.origin.y, forKey: "windowY")
    }

    // Resize from the JS slider / Ctrl-wheel. Anchor the bottom-centre so she
    // grows upward instead of drifting sideways.
    func setScaleFromJS(_ value: Double) {
        let s = CGFloat(max(0.7, min(1.5, value)))
        petScale = s
        defaults.set(Double(s), forKey: "petScale")
        guard panel != nil else { return }
        let old = panel.frame
        let nw = W * s
        let nh = H * s
        let r = NSRect(x: old.midX - nw / 2, y: old.origin.y, width: nw, height: nh)
        panel.setFrame(r, display: true)
        saveWindowOrigin()
        appLog("scale=\(s) frame=\(r)")
    }

    // ---------------- JS bridge ----------------
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageReady = true
        appLog("web did finish")
        if !panel.isVisible {
            panel.orderFrontRegardless()
            appLog("orderFrontRegardless retry; frontmost=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "nil") visible=\(panel.isVisible) active=\(NSApp.isActive)")
        }
        refreshPermission(force: true)
        if snapshotPath != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + snapshotDelay) { [weak self] in
                self?.takeSnapshot()
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        appLog("navigation error: \(error)")
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        appLog("provisional navigation error: \(error)")
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "pet", let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "ready":
            refreshPermission(force: true)
        case "checkPermission":
            refreshPermission(force: true)
        case "relaunch":
            relaunchApp()
        case "setScale":
            if let n = body["scale"] as? NSNumber { setScaleFromJS(n.doubleValue) }
        case "openPermissionSettings":
            openPermissionSettings()
        case "quit":
            NSApp.terminate(nil)
        case "dragBegan":
            dragBegan()
        case "dragMove":
            dragMove()
        case "dragEnd":
            dragEnd()
        case "cameraToggle":
            cameraToggle()
        case "cameraEnroll":
            cameraEnroll()
        case "cameraLook":
            cameraLook()
        case "cameraNext":
            cameraNext()
        case "cameraState":
            sendCameraState()
        case "cameraPermissionSettings":
            openCameraSettings()
        default:
            appLog("unknown message: \(type)")
        }
    }

    func relaunchApp() {
        saveWindowOrigin()
        let url = URL(fileURLWithPath: Bundle.main.bundlePath)
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { NSApp.terminate(nil) }
        }
    }

    func sendJS(_ code: String) {
        guard pageReady, webView != nil else { return }
        webView.evaluateJavaScript(code, completionHandler: nil)
    }

    // ---------------- status bar menu ----------------
    func createStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "焰光"
        item.button?.toolTip = "焰光桌宠"
        let menu = NSMenu()
        menu.delegate = self

        let showItem = NSMenuItem(title: "显示 / 隐藏桌宠", action: #selector(menuToggleShow), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)

        let switchItem = NSMenuItem(title: "切换到下一位角色", action: #selector(menuSwitch), keyEquivalent: "")
        switchItem.target = self
        menu.addItem(switchItem)

        let touchItem = NSMenuItem(title: "摸摸头", action: #selector(menuTouch), keyEquivalent: "")
        touchItem.target = self
        menu.addItem(touchItem)

        let talkItem = NSMenuItem(title: "说句话", action: #selector(menuTalk), keyEquivalent: "")
        talkItem.target = self
        menu.addItem(talkItem)

        let playItem = NSMenuItem(title: "逗逗她", action: #selector(menuPlay), keyEquivalent: "")
        playItem.target = self
        menu.addItem(playItem)

        let cameraItem = NSMenuItem(title: "摄像头：开 / 关", action: #selector(menuCameraToggle), keyEquivalent: "")
        cameraItem.target = self
        menu.addItem(cameraItem)

        menu.addItem(NSMenuItem.separator())

        let permItem = NSMenuItem(title: "输入监控设置…", action: #selector(menuOpenPermission), keyEquivalent: "")
        permItem.target = self
        menu.addItem(permItem)

        let quitItem = NSMenuItem(title: "退出焰光桌宠", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        statusItem = item
    }

    @objc func menuToggleShow() {
        guard let p = panel else { return }
        if p.isVisible { p.orderOut(nil) } else { p.orderFrontRegardless() }
    }
    @objc func menuSwitch() { sendJS("window.petSwitch()") }
    @objc func menuTouch() { sendJS("window.petTouch()") }
    @objc func menuTalk() { sendJS("window.petTalk()") }
    @objc func menuPlay() { sendJS("window.petPlay()") }
    @objc func menuCameraToggle() { cameraToggle() }
    @objc func menuOpenPermission() { openPermissionSettings() }
    @objc func menuQuit() { NSApp.terminate(nil) }

    func openPermissionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    // ---------------- permission + event tap ----------------
    func refreshPermission(force: Bool = false) {
        let ok = CGPreflightListenEventAccess()
        if force || ok != lastPermission {
            lastPermission = ok
            appLog("permission=\(ok)")
            sendJS("window.petOnPermission(\(ok ? "true" : "false"))")
        }
        if ok && eventTap == nil {
            installEventTapIfPossible()
        }
    }

    func startPermissionWatch() {
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refreshPermission()
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    @discardableResult
    func installEventTapIfPossible() -> Bool {
        guard eventTap == nil else { return true }
        guard CGPreflightListenEventAccess() else { return false }

        let keyDownMask = CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue)
        let timeoutMask = CGEventMask(1) << CGEventMask(CGEventType.tapDisabledByTimeout.rawValue)
        let userInputMask = CGEventMask(1) << CGEventMask(CGEventType.tapDisabledByUserInput.rawValue)
        let mask = keyDownMask | timeoutMask | userInputMask

        let tap = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                    place: .headInsertEventTap,
                                    options: .listenOnly,
                                    eventsOfInterest: mask,
                                    callback: petEventTapCallback,
                                    userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else {
            appLog("event tap creation failed")
            return false
        }
        eventTap = tap
        if let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
            eventTapSource = src
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        appLog("event tap installed")
        return true
    }

    func reenableEventTap() {
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
    }

    func handleKey(code: Int, isRepeat: Bool) {
        sendJS("window.petOnKey(\(code), \(isRepeat ? "true" : "false"))")
    }

    // ---------------- pointer gaze ----------------
    func startMouseTracking() {
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.sampleMouse()
        }
        RunLoop.main.add(timer, forMode: .common)
        mouseTimer = timer
    }

    func sampleMouse() {
        guard pageReady, let f = panel?.frame else { return }
        let p = NSEvent.mouseLocation
        let nx = max(-1.0, min(1.0, (p.x - f.midX) / 280.0))
        let ny = max(-1.0, min(1.0, (p.y - f.midY) / 300.0))
        if abs(nx - lastGazeX) > 0.025 || abs(ny - lastGazeY) > 0.025 {
            lastGazeX = nx
            lastGazeY = ny
            sendJS(String(format: "window.petOnGaze(%.3f, %.3f)", nx, ny))
        }
    }

    // ---------------- custom drag (JS pointer events) ----------------
    func dragBegan() {
        dragging = true
        dragOffset = NSPoint(x: NSEvent.mouseLocation.x - panel.frame.origin.x,
                             y: NSEvent.mouseLocation.y - panel.frame.origin.y)
    }

    func dragMove() {
        guard dragging, let p = panel else { return }
        let m = NSEvent.mouseLocation
        p.setFrameOrigin(NSPoint(x: m.x - dragOffset.x, y: m.y - dragOffset.y))
    }

    func dragEnd() {
        dragging = false
        saveWindowOrigin()
    }

    // ---------------- camera + cloud vision ----------------
    func cameraAuthString() -> String {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return "authorized"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .notDetermined: return "notDetermined"
        @unknown default: return "unknown"
        }
    }

    func sendCameraState(toast: String? = nil) {
        appLog("camera state enabled=\(cameraEnabled) auth=\(cameraAuthString()) enrolled=\(ownerFeature != nil)")
        var d: [String: Any] = [
            "enabled": cameraEnabled,
            "permission": cameraAuthString(),
            "enrolled": ownerFeature != nil,
            "lastState": lastVisionState
        ]
        if let t = toast { d["toast"] = t }
        if !lastVisionPayload.isEmpty { d["last"] = lastVisionPayload }
        if let data = try? JSONSerialization.data(withJSONObject: d), let s = String(data: data, encoding: .utf8) {
            sendJS("window.petOnCamera(\(s))")
        }
    }

    func cameraToggle() {
        if cameraEnabled { disableCamera(); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            enableCamera()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted { self.enableCamera() } else { self.sendCameraState(toast: "没有摄像头权限") }
                }
            }
        default:
            sendCameraState(toast: "摄像头权限未开启：已打开系统设置")
            openCameraSettings()
        }
    }

    func enableCamera() {
        if camera == nil {
            let devices = CameraController.allDevices()
            guard !devices.isEmpty else { sendCameraState(toast: "没有摄像头"); return }
            let dev = devices.first(where: { $0.uniqueID == cameraDeviceUID })
                ?? devices.first(where: { $0.deviceType == .builtInWideAngleCamera })
                ?? devices[0]
            camera = CameraController(device: dev)
            cameraDeviceUID = dev.uniqueID
            defaults.set(dev.uniqueID, forKey: "cameraDeviceUID")
        }
        if camera?.start() == true {
            cameraEnabled = true
            defaults.set(true, forKey: "cameraEnabled")
            startVisionTimer()
            sendCameraState()
            appLog("camera started: \(camera?.deviceName ?? "?")")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.runVisionAnalysis(manual: false) }
        } else {
            cameraEnabled = false
            sendCameraState(toast: "摄像头启动失败")
        }
    }

    func cameraNext() {
        let devices = CameraController.allDevices()
        guard devices.count > 1 else { sendCameraState(toast: "只检测到一个摄像头"); return }
        let cur = camera?.device.uniqueID ?? cameraDeviceUID ?? ""
        let i = devices.firstIndex(where: { $0.uniqueID == cur }) ?? -1
        let next = devices[(i + 1) % devices.count]
        cameraDeviceUID = next.uniqueID
        defaults.set(next.uniqueID, forKey: "cameraDeviceUID")
        camera?.stop()
        camera = CameraController(device: next)
        appLog("camera switched: \(next.localizedName)")
        if cameraEnabled {
            _ = camera?.start()
            sendCameraState(toast: "摄像头：\(next.localizedName)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.runVisionAnalysis(manual: false) }
        } else {
            sendCameraState(toast: "已选：\(next.localizedName)（摄像头还没开）")
        }
    }

    func disableCamera() {
        visionTimer?.invalidate(); visionTimer = nil
        camera?.stop()
        cameraEnabled = false
        defaults.set(false, forKey: "cameraEnabled")
        sendCameraState(toast: "摄像头已关")
    }

    func startVisionTimer() {
        visionTimer?.invalidate()
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.runVisionAnalysis(manual: false)
        }
        RunLoop.main.add(t, forMode: .common)
        visionTimer = t
    }

    func openCameraSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    func ownerFacePath() -> String {
        let dir = NSHomeDirectory() + "/Library/Application Support/焰光桌宠"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        return dir + "/owner.jpg"
    }

    func loadOwnerFaceIfAny() {
        guard let img = NSImage(contentsOfFile: ownerFacePath()) else { return }
        var r = CGRect(origin: .zero, size: img.size)
        guard let cg = img.cgImage(forProposedRect: &r, context: nil, hints: nil) else { return }
        ownerFeature = featurePrint(of: cg)
    }

    func cameraEnroll() {
        guard cameraEnabled else { sendCameraState(toast: "先打开摄像头"); return }
        guard let cg = camera?.snapshot(maxSide: 640), let face = detectLargestFace(in: cg) else {
            sendCameraState(toast: "没看到脸，正对摄像头再试")
            return
        }
        if let data = jpegData(from: face.faceImage, quality: 0.8) {
            try? data.write(to: URL(fileURLWithPath: ownerFacePath()))
        }
        ownerFeature = featurePrint(of: face.faceImage)
        sendCameraState(toast: "主人档案已保存")
        appLog("owner enrolled feature=\(ownerFeature != nil)")
    }

    func cameraLook() {
        if !cameraEnabled {
            cameraToggle()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in self?.runVisionAnalysis(manual: true) }
            return
        }
        runVisionAnalysis(manual: true)
    }

    func runVisionAnalysis(manual: Bool) {
        appLog("vision called manual=\(manual) enabled=\(cameraEnabled) busy=\(visionBusy) frames=\(camera?.frameCount ?? -1)")
        guard cameraEnabled, !visionBusy else { return }
        guard let cg = camera?.snapshot(maxSide: 640) else {
            appLog("vision: no frame yet, retry in 2s")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self = self, self.cameraEnabled else { return }
                self.runVisionAnalysis(manual: manual)
            }
            return
        }
        visionBusy = true
        let face = detectLargestFace(in: cg)
        var distance: Double? = nil
        if let f = face, let of = ownerFeature, let fp = featurePrint(of: f.faceImage) {
            var d: Float = 0
            if (try? fp.computeDistance(&d, to: of)) != nil, d.isFinite { distance = Double(d) }
        }
        if face == nil {
            if let dbg = jpegData(from: cg, quality: 0.7) { try? dbg.write(to: URL(fileURLWithPath: "/tmp/xenopet_vision_last.jpg")) }
            appLog("vision: no face (saved /tmp/xenopet_vision_last.jpg)")
            visionBusy = false
            lastVisionState = "away"
            let payload: [String: Any] = ["present": false, "state": "away", "confidence": 1.0,
                                          "summary": "没人在电脑前", "suggestion": "", "manual": manual]
            lastVisionPayload = payload
            pushVision(payload)
            return
        }
        guard let jpeg = jpegData(from: cg, quality: 0.72) else { visionBusy = false; return }
        appLog("vision request start manual=\(manual) distance=\(distance.map { String(format: "%.3f", $0) } ?? "-")")
        OpenDesignVision.analyze(jpeg: jpeg) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.visionBusy = false
                switch result {
                case .success(let a):
                    var payload: [String: Any] = [
                        "present": a.present, "state": a.state, "confidence": a.confidence,
                        "summary": a.summary, "suggestion": a.suggestion, "activity": a.activity,
                        "activities": a.activities, "emotion": a.emotion,
                        "emotionConfidence": a.emotionConfidence, "emotionIntensity": a.emotionIntensity,
                        "manual": manual
                    ]
                    if let d = distance, d.isFinite { payload["distance"] = d; payload["isMaster"] = d < 0.55 }
                    self.lastVisionState = a.state
                    self.lastVisionPayload = payload
                    self.pushVision(payload)
                    self.appLog("vision state=\(a.state) conf=\(a.confidence) summary=\(a.summary) dist=\(distance.map { String(format: "%.3f", $0) } ?? "-")")
                case .failure(let err):
                    self.appLog("vision error: \(err.localizedDescription)")
                    self.sendJS("window.petToast(\(self.jsQuote("摄像头分析失败：" + err.localizedDescription)))")
                }
            }
        }
    }

    func jsQuote(_ s: String) -> String {
        if let d = try? JSONSerialization.data(withJSONObject: s), let out = String(data: d, encoding: .utf8) { return out }
        return "\"\""
    }

    func pushVision(_ payload: [String: Any]) {
        if JSONSerialization.isValidJSONObject(payload) {
            if let data = try? JSONSerialization.data(withJSONObject: payload), let s = String(data: data, encoding: .utf8) {
                sendJS("window.petOnVision(\(s))")
            }
        } else {
            appLog("pushVision: invalid payload \(payload)")
        }
        sendCameraState()
    }

    // ---------------- snapshot (dev/test) ----------------
    func takeSnapshot() {
        guard let path = snapshotPath, webView != nil else { return }
        webView.evaluateJavaScript("JSON.stringify({t:Date.now(), speech:document.querySelector('#speech').className, cn:document.querySelector('#speechCn').textContent, jp:document.querySelector('#speechJp').textContent, op:getComputedStyle(document.querySelector('#speech')).opacity, vis:document.visibilityState, hidden:document.hidden, focus:document.hasFocus(), keys:document.querySelectorAll('.keybubble').length, q:location.search, body:document.body.className, audio:window.__lastAudio||'', audioErr:window.__lastAudioError||'', audioReady:(window.__audioEl?window.__audioEl.readyState:-1), audioPaused:(window.__audioEl?window.__audioEl.paused:null)})") { r, e in self.appLog("DOMSTATE \(String(describing: r)) \(String(describing: e))") }
        appLog("WINSTATE visible=\(panel.isVisible) active=\(NSApp.isActive) occlusion=\(panel.occlusionState.rawValue) key=\(panel.isKeyWindow)")
        let cfg = WKSnapshotConfiguration()
        let snapSize = webView.bounds.size
        cfg.rect = CGRect(x: 0, y: 0, width: snapSize.width, height: snapSize.height)
        cfg.afterScreenUpdates = true
        webView.takeSnapshot(with: cfg) { image, error in
            if let image = image, let tiff = image.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                do {
                    try png.write(to: URL(fileURLWithPath: path))
                    self.appLog("snapshot written: \(path) \(rep.pixelsWide)x\(rep.pixelsHigh)")
                } catch { self.appLog("snapshot write error: \(error)") }
            } else {
                self.appLog("snapshot failed: \(String(describing: error))")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                NSApp.terminate(nil)
            }
        }
    }
}

// C callback for the global listen-only keyboard event tap.
func petEventTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let me = Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        me.reenableEventTap()
        return Unmanaged.passUnretained(event)
    }
    if type == .keyDown {
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        DispatchQueue.main.async {
            me.handleKey(code: code, isRepeat: isRepeat)
        }
    }
    return Unmanaged.passUnretained(event)
}

// ---------------- main ----------------
let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.accessory)
app.run()
