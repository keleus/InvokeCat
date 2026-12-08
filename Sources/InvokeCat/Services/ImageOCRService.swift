import Foundation
import Vision

enum ImageOCRService {
    private static let queue = DispatchQueue(label: "com.invokecat.ocr", qos: .utility)

    /// Recognizes Chinese & English text inside an image file offline via Apple Vision.
    static func recognizeText(at imageURL: URL, completion: @escaping (String) -> Void) {
        queue.async {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(url: imageURL, options: [:])
            do {
                try handler.perform([request])
                let lines = (request.results ?? []).compactMap { obs in
                    obs.topCandidates(1).first?.string
                }
                let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                DispatchQueue.main.async {
                    completion(text)
                }
            } catch {
                DispatchQueue.main.async {
                    completion("")
                }
            }
        }
    }
}
