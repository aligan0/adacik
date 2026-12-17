import AppKit
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Everything here runs on the Mac itself: no text or image leaves the computer.
enum OnDeviceAI {
    // MARK: Text in images (Vision, macOS 14+)

    static func recognizeText(in url: URL) async -> String? {
        guard let image = NSImage(contentsOf: url),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> String? in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let supported = (try? request.supportedRecognitionLanguages()) ?? []
            request.recognitionLanguages = ["tr-TR", "en-US"].filter { supported.contains($0) }
            if #available(macOS 13.0, *) { request.automaticallyDetectsLanguage = request.recognitionLanguages.isEmpty }
            let handler = VNImageRequestHandler(cgImage: cg)
            try? handler.perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            let text = lines.joined(separator: "\n")
            return text.isEmpty ? nil : text
        }.value
    }

    // MARK: Apple Intelligence (Foundation Models, macOS 26+)

    enum Job { case summarize, toEnglish, toTurkish, fix }

    /// nil when the on-device model can be used; otherwise a short Turkish reason.
    static var unavailableReason: String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(.deviceNotEligible): return "Bu Mac Apple Intelligence'ı desteklemiyor."
            case .unavailable(.appleIntelligenceNotEnabled): return "Sistem Ayarları'ndan Apple Intelligence'ı aç."
            case .unavailable(.modelNotReady): return "Apple Intelligence modeli hâlâ indiriliyor."
            default: return "Apple Intelligence şu an kullanılamıyor."
            }
        }
        #endif
        return "Bu özellik macOS 26 ve Apple Intelligence gerektirir."
    }

    static func run(_ task: Job, text: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let instructions: String
            switch task {
            case .summarize:
                instructions = "Verilen metni metnin kendi dilinde, en fazla 3 kısa madde halinde özetle. Yalnızca özeti yaz."
            case .toEnglish:
                instructions = "Translate the given text into natural English. Output only the translation."
            case .toTurkish:
                instructions = "Verilen metni doğal bir Türkçeye çevir. Yalnızca çeviriyi yaz."
            case .fix:
                instructions = "Verilen metnin yazım ve dil bilgisi hatalarını düzelt, anlamını ve dilini değiştirme. Yalnızca düzeltilmiş metni yaz."
            }
            let session = LanguageModelSession(instructions: instructions)
            let clipped = String(text.prefix(6000))
            let response = try await session.respond(to: clipped)
            return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #endif
        throw NSError(domain: "Adacik", code: 2, userInfo: [NSLocalizedDescriptionKey: unavailableReason ?? ""])
    }
}
