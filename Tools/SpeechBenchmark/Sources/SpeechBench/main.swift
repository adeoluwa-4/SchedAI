import Foundation
import AppKit
import Speech
import WhisperKit

struct Clip: Decodable { let id: String; let audio: String }
struct Observation: Encodable {
    let id: String
    let engine: String
    let status: String
    let transcript: String?
    let seconds: Double?
    let error: String?
    var errorDomain: String? = nil
    var errorCode: Int? = nil
}

// One owner serializes timeout and recognizer callbacks so each continuation finishes once.
final class AppleJob: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    private var task: SFSpeechRecognitionTask?
    private var timer: DispatchWorkItem?
    private var continuation: CheckedContinuation<String, Error>?

    func run(_ recognizer: SFSpeechRecognizer, url: URL) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let request = SFSpeechURLRecognitionRequest(url: url)
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = false
            let timeout = DispatchWorkItem { self.finish(.failure(NSError(
                domain: "SpeechBench", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "No final Apple result within 30 seconds"]))) }
            timer = timeout
            DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: timeout)
            let recognitionTask = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    self.finish(.success(result.bestTranscription.formattedString))
                } else if let error { self.finish(.failure(error)) }
            }
            lock.lock()
            if finished { recognitionTask.cancel() } else { task = recognitionTask }
            lock.unlock()
        }
    }

    private func finish(_ result: Result<String, Error>) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        let pending = continuation
        continuation = nil
        let activeTask = task
        task = nil
        let activeTimer = timer
        timer = nil
        lock.unlock()
        activeTimer?.cancel()
        activeTask?.cancel()
        pending?.resume(with: result)
    }
}

@MainActor
final class BenchmarkApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            do {
                try await SpeechBench.run()
                NSApplication.shared.terminate(nil)
            } catch {
                SpeechBench.fail(error)
            }
        }
    }
}

@main struct SpeechBench {
    @MainActor static func main() {
        // Apple authorization needs an application lifecycle, not an async CLI main.
        if CommandLine.arguments.dropFirst().first == "apple",
           Bundle.main.bundleURL.pathExtension == "app" {
            let application = NSApplication.shared
            let delegate = BenchmarkApplicationDelegate()
            application.delegate = delegate
            application.setActivationPolicy(.accessory)
            application.run()
            withExtendedLifetime(delegate) {}
        } else {
            Task { @MainActor in
                do { try await run(); exit(0) }
                catch { fail(error) }
            }
            dispatchMain()
        }
    }

    static func fail(_ error: Error) -> Never {
        FileHandle.standardError.write(Data(("SpeechBench failed: \(error)\n").utf8))
        exit(1)
    }

    @MainActor static func run() async throws {
        let bootstrap = "SpeechBench launched; bundle=\(Bundle.main.bundleURL.path); id=\(Bundle.main.bundleIdentifier ?? "none"); speechUsageDescription=\(Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil); argc=\(CommandLine.arguments.count)\n"
        FileHandle.standardError.write(Data(bootstrap.utf8))
        let args = CommandLine.arguments
        guard args.count == 7, ["apple", "whisper"].contains(args[1]) else {
            throw NSError(domain: "Usage: SpeechBench apple|whisper manifest.json output.json model cache-directory timeout-seconds", code: 2)
        }
        guard let deadline = Double(args[6]), deadline > 0 else {
            throw NSError(domain: "Invalid engine timeout", code: 2)
        }
        // LaunchServices children must terminate even if their waiting `open` process times out.
        DispatchQueue.global().asyncAfter(deadline: .now() + deadline) { exit(124) }
        let engine = args[1]
        let clips = try JSONDecoder().decode([Clip].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
        var rows = [Observation]()
        var pipe: WhisperKit?
        var recognizer: SFSpeechRecognizer?
        var unavailable: String?
        func state(_ message: String) {
            try? message.write(toFile: args[3] + ".state", atomically: true, encoding: .utf8)
        }
        state("Initializing " + engine)
        let setupStart = Date()
        if engine == "whisper" {
            do {
                pipe = try await WhisperKit(WhisperKitConfig(
                    model: args[4], downloadBase: URL(fileURLWithPath: args[5]),
                    verbose: false, prewarm: true, load: true, download: true))
            } catch { unavailable = "Whisper setup failed: \(error.localizedDescription)" }
        } else {
            // Fail with a useful error before TCC can abort a misconfigured host.
            guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") is String else {
                throw NSError(domain: "SpeechBench", code: 4, userInfo: [NSLocalizedDescriptionKey:
                    "Apple Speech must be launched from the packaged app with its speech usage description"])
            }
            NSApplication.shared.activate(ignoringOtherApps: true)
            // Never upload test audio or silently fall back to Apple servers.
            state("Waiting for macOS Apple Speech authorization")
            let permission = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            state("Apple authorization status: \(permission.rawValue)")
            recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
            if permission != .authorized { unavailable = "Apple speech authorization not granted (\(permission.rawValue))" }
            else if recognizer?.supportsOnDeviceRecognition != true { unavailable = "Apple on-device recognition unsupported" }
            else if recognizer?.isAvailable != true { unavailable = "Apple recognizer unavailable" }
        }
        let setupSeconds = Date().timeIntervalSince(setupStart)
        for clip in clips {
            state("Recognizing " + clip.id)
            if let unavailable {
                rows.append(Observation(id: clip.id, engine: engine, status: "unavailable", transcript: nil, seconds: nil, error: unavailable))
                continue
            }
            let start = Date()
            do {
                let text: String
                if let pipe {
                    let results: [TranscriptionResult] = try await pipe.transcribe(
                        audioPath: clip.audio,
                        decodeOptions: DecodingOptions(language: "en", temperature: 0,
                                                       skipSpecialTokens: true, withoutTimestamps: true))
                    text = results.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                } else if let recognizer {
                    text = try await AppleJob().run(recognizer, url: URL(fileURLWithPath: clip.audio))
                } else { throw NSError(domain: "Missing engine", code: 3) }
                rows.append(Observation(id: clip.id, engine: engine, status: "ok", transcript: text,
                                        seconds: Date().timeIntervalSince(start), error: nil))
            } catch {
                let failure = error as NSError
                // Apple's explicit empty-audio result is a valid rejection, not a launch failure.
                let noSpeech = engine == "apple" && failure.domain == "kAFAssistantErrorDomain" && failure.code == 1110
                rows.append(Observation(id: clip.id, engine: engine, status: noSpeech ? "no_speech" : "error",
                                        transcript: noSpeech ? "" : nil, seconds: Date().timeIntervalSince(start),
                                        error: error.localizedDescription, errorDomain: failure.domain, errorCode: failure.code))
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let payload = try JSONSerialization.jsonObject(with: encoder.encode(rows))
        let report: [String: Any] = ["engine": engine, "model": engine == "whisper" ? args[4] : "Apple en-US on-device",
                                   "setupSeconds": setupSeconds, "host": ProcessInfo.processInfo.operatingSystemVersionString,
                                   "platform": "macOS, not iPhone", "rows": payload]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: args[3]), options: .atomic)
    }
}
