#if !APPSTORE
import AVFoundation
import Foundation
import os

struct ApexSttModelSpec: Equatable, Sendable {
    let url: URL
    let size: String
}

final class ApexSttDaemon: @unchecked Sendable {
    static let shared = ApexSttDaemon()

    private let ioQueue = DispatchQueue(label: "ai.heyapex.eye.apex-stt.io", qos: .userInitiated)
    private let stateLock = NSLock()
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var loadedModelPath: String?
    private var nextId: Int = 1
    private var pending: [Int: (Result<[String: Any], Error>) -> Void] = [:]
    private var partialHandler: (@Sendable (String) -> Void)?

    private init() {}

    static func resolveBinaryURL() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let res = Bundle.main.resourceURL {
            candidates.append(res.appendingPathComponent("bin/apex-stt"))
        }
        candidates.append(URL(fileURLWithPath: "/Applications/HeyApex.app/Contents/Resources/bin/apex-stt"))
        let home = NSHomeDirectory() as NSString
        candidates.append(URL(fileURLWithPath: home.appendingPathComponent("Applications/HeyApex.app/Contents/Resources/bin/apex-stt")))
        candidates.append(URL(fileURLWithPath: home.appendingPathComponent(".heyapex/bin/apex-stt")))
        for url in candidates where fm.isExecutableFile(atPath: url.path) {
            return url
        }
        return nil
    }

    static func resolveModel(modelsDirectories: [URL]? = nil, preferredModel: String? = nil) -> ApexSttModelSpec? {
        let fm = FileManager.default
        let dirs: [URL] = modelsDirectories ?? {
            let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: (NSHomeDirectory() as NSString).appendingPathComponent("Library/Application Support"))
            return [
                appSupport.appendingPathComponent("heyapex/models", isDirectory: true),
                appSupport.appendingPathComponent("HeyApex/models", isDirectory: true),
                URL(fileURLWithPath: "/Applications/HeyApex.app/Contents/Resources/models", isDirectory: true),
                HookServer.supportDir.appendingPathComponent("Models", isDirectory: true)
            ]
        }()

        let preferred: [(file: String, size: String)] = [
            ("ggml-large-v3-turbo-q5_0.bin", "large-v3-turbo"),
            ("ggml-large-v3-turbo.bin", "large-v3-turbo"),
            ("ggml-small.en.bin", "small"),
            ("ggml-small.bin", "small"),
            ("ggml-base.en.bin", "base"),
            ("ggml-base.bin", "base"),
            ("ggml-tiny.en.bin", "tiny"),
            ("ggml-tiny.bin", "tiny")
        ]

        if let rawPref = preferredModel?.trimmingCharacters(in: .whitespacesAndNewlines), !rawPref.isEmpty {
            let prefCandidates = [
                rawPref.hasSuffix(".bin") ? rawPref : "ggml-\(rawPref).bin",
                rawPref
            ].filter { $0.lowercased().hasPrefix("ggml-") && $0.lowercased().hasSuffix(".bin") }
            for dir in dirs {
                for name in prefCandidates {
                    let candidateURL = dir.appendingPathComponent(name)
                    if fm.fileExists(atPath: candidateURL.path) {
                        return ApexSttModelSpec(url: candidateURL, size: Self.inferModelSize(from: name))
                    }
                }
            }
        }

        for dir in dirs {
            let activeTxt = dir.appendingPathComponent("active-model.txt")
            if let raw = try? String(contentsOf: activeTxt, encoding: .utf8) {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    let candidates = [
                        trimmed.hasSuffix(".bin") ? trimmed : "ggml-\(trimmed).bin",
                        trimmed
                    ].filter { $0.lowercased().hasPrefix("ggml-") && $0.lowercased().hasSuffix(".bin") }
                    for name in candidates {
                        let candidateURL = dir.appendingPathComponent(name)
                        if fm.fileExists(atPath: candidateURL.path) {
                            let size = Self.inferModelSize(from: name)
                            return ApexSttModelSpec(url: candidateURL, size: size)
                        }
                    }
                }
            }
            for item in preferred {
                let candidateURL = dir.appendingPathComponent(item.file)
                if fm.fileExists(atPath: candidateURL.path) {
                    return ApexSttModelSpec(url: candidateURL, size: item.size)
                }
            }
        }
        return nil
    }

    static func inferModelSize(from filename: String) -> String {
        let lower = filename.lowercased()
        if lower.contains("large-v3-turbo") || lower.contains("turbo") { return "large-v3-turbo" }
        if lower.contains("large") { return "large" }
        if lower.contains("medium") { return "medium" }
        if lower.contains("small") { return "small" }
        if lower.contains("base") { return "base" }
        return "tiny"
    }

    static var isAvailable: Bool {
        resolveBinaryURL() != nil && resolveModel() != nil
    }

    func setPartialHandler(_ handler: (@Sendable (String) -> Void)?) {
        stateLock.lock()
        partialHandler = handler
        stateLock.unlock()
    }

    func preload() {
        guard Self.isAvailable else { return }
        Task.detached(priority: .utility) { [weak self] in
            _ = try? await self?.ensureWarm()
        }
    }

    func ensureWarm(preferredModel: String? = nil) async throws {
        guard let binURL = Self.resolveBinaryURL(),
              let model = Self.resolveModel(preferredModel: preferredModel) else {
            throw NSError(domain: "ApexSttDaemon", code: 1, userInfo: [NSLocalizedDescriptionKey: "apex-stt binary or Whisper model unavailable"])
        }
        let needsLoad = try ensureProcessRunning(binaryURL: binURL, modelPath: model.url.path)
        if needsLoad {
            _ = try await call(method: "load_model", params: [
                "path": model.url.path,
                "size": model.size
            ])
            markModelLoaded(model.url.path)
        }
    }

    private func markModelLoaded(_ path: String) {
        stateLock.withLock {
            loadedModelPath = path
        }
    }

    private func ensureProcessRunning(binaryURL: URL, modelPath: String) throws -> Bool {
        stateLock.lock()
        if let proc = process, proc.isRunning, stdinHandle != nil {
            let needsModel = (loadedModelPath != modelPath)
            stateLock.unlock()
            return needsModel
        }
        stateLock.unlock()

        let proc = Process()
        proc.executableURL = binaryURL
        proc.arguments = ["serve"]
        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        proc.terminationHandler = { [weak self] _ in
            self?.handleTermination()
        }

        try proc.run()

        stateLock.lock()
        process = proc
        stdinHandle = inPipe.fileHandleForWriting
        loadedModelPath = nil
        stateLock.unlock()

        let readHandle = outPipe.fileHandleForReading
        Thread.detachNewThread { [weak self] in
            self?.readStdoutLoop(handle: readHandle)
        }
        let errHandle = errPipe.fileHandleForReading
        Thread.detachNewThread {
            while true {
                let data = errHandle.availableData
                if data.isEmpty { break }
            }
        }
        return true
    }

    private func readStdoutLoop(handle: FileHandle) {
        var buffer = Data()
        let newline = UInt8(ascii: "\n")
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
            while let idx = buffer.firstIndex(of: newline) {
                let lineData = buffer.subdata(in: 0..<idx)
                buffer.removeSubrange(0...idx)
                if !lineData.isEmpty {
                    consumeStdoutLine(lineData)
                }
            }
        }
        handleTermination()
    }

    func consumeStdoutLine(_ data: Data) {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        if let eventType = obj["type"] as? String {
            if eventType == "stream_partial", let text = obj["text"] as? String {
                stateLock.lock()
                let handler = partialHandler
                stateLock.unlock()
                handler?(text)
            }
            return
        }
        guard let reqId = obj["id"] as? Int else { return }
        stateLock.lock()
        let callback = pending.removeValue(forKey: reqId)
        stateLock.unlock()
        guard let callback else { return }
        let ok = (obj["ok"] as? Bool) ?? false
        if ok {
            let result = (obj["result"] as? [String: Any]) ?? [:]
            callback(.success(result))
        } else {
            let errText = (obj["error"] as? String) ?? "apex-stt error"
            callback(.failure(NSError(domain: "ApexSttDaemon", code: 2, userInfo: [NSLocalizedDescriptionKey: errText])))
        }
    }

    private func handleTermination() {
        stateLock.lock()
        process = nil
        stdinHandle = nil
        loadedModelPath = nil
        let callbacks = Array(pending.values)
        pending.removeAll()
        stateLock.unlock()
        let err = NSError(domain: "ApexSttDaemon", code: 3, userInfo: [NSLocalizedDescriptionKey: "apex-stt exited"])
        for cb in callbacks {
            cb(.failure(err))
        }
    }

    func call(method: String, params: [String: Any]) async throws -> [String: Any] {
        try await withCheckedThrowingContinuation { continuation in
            stateLock.lock()
            guard let stdin = stdinHandle, let proc = process, proc.isRunning else {
                stateLock.unlock()
                continuation.resume(throwing: NSError(domain: "ApexSttDaemon", code: 4, userInfo: [NSLocalizedDescriptionKey: "apex-stt not running"]))
                return
            }
            let id = nextId
            nextId += 1
            pending[id] = { result in
                continuation.resume(with: result)
            }
            stateLock.unlock()

            let payload: [String: Any] = [
                "id": id,
                "method": method,
                "params": params
            ]
            ioQueue.async { [weak self] in
                guard let data = try? JSONSerialization.data(withJSONObject: payload) else {
                    self?.failPending(id: id, message: "failed to encode request")
                    return
                }
                var line = data
                line.append(0x0A)
                do {
                    try stdin.write(contentsOf: line)
                } catch {
                    self?.failPending(id: id, message: error.localizedDescription)
                }
            }
        }
    }

    private func failPending(id: Int, message: String) {
        stateLock.lock()
        let cb = pending.removeValue(forKey: id)
        stateLock.unlock()
        cb?(.failure(NSError(domain: "ApexSttDaemon", code: 5, userInfo: [NSLocalizedDescriptionKey: message])))
    }

    static func encodeFloat32LEBase64(_ samples: [Float]) -> String {
        samples.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return "" }
            return Data(bytes: base, count: buf.count * MemoryLayout<Float>.size).base64EncodedString()
        }
    }
}

final class ApexSttDictation: @unchecked Sendable {
    var bands: FlowAudioBands?
    var onPartial: (@MainActor @Sendable (String) -> Void)?
    private(set) var isRecording = false

    private let engine = AVAudioEngine()
    private var tapInstalled = false
    private let sampleLock = NSLock()
    private var pendingSamples: [Float] = []
    private var latestPartialText: String = ""
    private var feedInFlight = false
    private var feedTask: Task<Void, Never>?

    @MainActor
    func start(language: String?, prompt: String?) async {
        guard !isRecording else { return }
        let micGranted = await AVCaptureDevice.requestAccess(for: .audio)
        guard micGranted else { return }

        latestPartialText = ""
        let preferredModel = HeyApexHudSync.shared.counts.dictationModel
        do {
            try await ApexSttDaemon.shared.ensureWarm(preferredModel: preferredModel)
            var startParams: [String: Any] = [:]
            if let language, !language.isEmpty {
                startParams["language"] = language
            } else {
                startParams["language"] = "en"
            }
            if let prompt, !prompt.isEmpty {
                startParams["prompt"] = String(prompt.prefix(880))
            }
            _ = try await ApexSttDaemon.shared.call(method: "stream_start", params: startParams)
        } catch {
            appendAppLog("nb.log", "[ApexSTT] start failed: \(error.localizedDescription)")
            return
        }

        let partialCb = onPartial
        ApexSttDaemon.shared.setPartialHandler { [weak self] text in
            Task { @MainActor in
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    self?.latestPartialText = trimmed
                }
                partialCb?(text)
            }
        }

        guard installAudioTap() else {
            ApexSttDaemon.shared.setPartialHandler(nil)
            _ = try? await ApexSttDaemon.shared.call(method: "stream_stop", params: [:])
            return
        }

        isRecording = true
        feedTask = Task.detached(priority: .userInitiated) { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(160))
                guard let self, !Task.isCancelled else { break }
                await self.flushSamples(allowWait: false)
            }
        }
    }

    @MainActor
    func finish(prompt: String?) async -> String {
        guard isRecording else { return "" }
        isRecording = false
        feedTask?.cancel()
        feedTask = nil
        stopAudioTap()
        await flushSamples(allowWait: true)
        ApexSttDaemon.shared.setPartialHandler(nil)
        let fallbackPartial = latestPartialText
        var stopParams: [String: Any] = [:]
        if let prompt, !prompt.isEmpty {
            stopParams["prompt"] = String(prompt.prefix(880))
        }
        do {
            let res = try await ApexSttDaemon.shared.call(method: "stream_stop", params: stopParams)
            let final = ((res["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return final.isEmpty ? fallbackPartial : final
        } catch {
            appendAppLog("nb.log", "[ApexSTT] stream_stop failed: \(error.localizedDescription)")
            return fallbackPartial
        }
    }

    @MainActor
    func stop() {
        let wasRecording = isRecording
        isRecording = false
        feedTask?.cancel()
        feedTask = nil
        stopAudioTap()
        sampleLock.lock()
        pendingSamples.removeAll()
        sampleLock.unlock()
        ApexSttDaemon.shared.setPartialHandler(nil)
        if wasRecording {
            Task.detached {
                _ = try? await ApexSttDaemon.shared.call(method: "stream_stop", params: [:])
            }
        }
    }

    @MainActor
    private func installAudioTap() -> Bool {
        let input = engine.inputNode
        let hwFormat = input.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else { return false }
        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: hwFormat, to: targetFormat) else {
            return false
        }
        let bandsRef = bands
        sampleLock.lock()
        pendingSamples.removeAll()
        sampleLock.unlock()

        input.installTap(onBus: 0, bufferSize: 1024, format: hwFormat) { [weak self] buffer, _ in
            bandsRef?.consume(buffer)
            guard let self else { return }
            let ratio = 16_000.0 / hwFormat.sampleRate
            let outCapacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio) + 16)
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else { return }
            var supplied = false
            var convError: NSError?
            let status = converter.convert(to: outBuffer, error: &convError) { _, outStatus in
                if supplied {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                supplied = true
                outStatus.pointee = .haveData
                return buffer
            }
            guard status != .error, convError == nil,
                  let ch = outBuffer.floatChannelData?[0], outBuffer.frameLength > 0 else { return }
            let count = Int(outBuffer.frameLength)
            let slice = Array(UnsafeBufferPointer(start: ch, count: count))
            self.sampleLock.lock()
            self.pendingSamples.append(contentsOf: slice)
            self.sampleLock.unlock()
        }

        do {
            engine.prepare()
            try engine.start()
            tapInstalled = true
            return true
        } catch {
            input.removeTap(onBus: 0)
            tapInstalled = false
            return false
        }
    }

    @MainActor
    private func stopAudioTap() {
        engine.stop()
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
    }

    private func drainPendingSamples() -> [Float] {
        sampleLock.withLock {
            guard !pendingSamples.isEmpty else { return [] }
            let chunk = pendingSamples
            pendingSamples.removeAll(keepingCapacity: true)
            return chunk
        }
    }

    private func flushSamples(allowWait: Bool) async {
        if !allowWait {
            let busy = sampleLock.withLock { () -> Bool in
                if feedInFlight { return true }
                if pendingSamples.isEmpty { return true }
                feedInFlight = true
                return false
            }
            if busy { return }
        } else {
            while sampleLock.withLock({ feedInFlight }) {
                try? await Task.sleep(for: .milliseconds(10))
            }
            sampleLock.withLock { feedInFlight = true }
        }
        defer { sampleLock.withLock { feedInFlight = false } }
        let chunk = drainPendingSamples()
        guard !chunk.isEmpty else { return }
        let b64 = ApexSttDaemon.encodeFloat32LEBase64(chunk)
        guard !b64.isEmpty else { return }
        _ = try? await ApexSttDaemon.shared.call(method: "stream_feed", params: ["pcm_b64": b64])
    }
}
#endif
