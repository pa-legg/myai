import Foundation
import PDFKit
import Vision
import UIKit

enum AttachmentProcessor {
    static func extractPDFText(from data: Data, maxCharacters: Int = 12_000) -> String {
        guard let doc = PDFDocument(data: data) else {
            return "[Could not read PDF document]"
        }
        var text = ""
        for index in 0..<doc.pageCount {
            guard let page = doc.page(at: index), let pageText = page.string else { continue }
            text += pageText + "\n\n"
            if text.count >= maxCharacters { break }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "[PDF contains no extractable text — try a vision-capable model or a text-based PDF]"
        }
        if trimmed.count > maxCharacters {
            return String(trimmed.prefix(maxCharacters)) + "\n\n[PDF truncated for context length]"
        }
        return trimmed
    }

    static func extractImageText(from data: Data) async -> String {
        guard let image = UIImage(data: data), let cgImage = image.cgImage else {
            return "[Could not load image]"
        }

        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if error != nil {
                    continuation.resume(returning: "[OCR failed]")
                    return
                }
                let strings = (request.results as? [VNRecognizedTextObservation])?
                    .compactMap { $0.topCandidates(1).first?.string }
                    .joined(separator: "\n") ?? ""
                if strings.isEmpty {
                    continuation.resume(returning: "[No text detected in image — describe what you want analyzed in your message]")
                } else {
                    continuation.resume(returning: strings)
                }
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: "[OCR error: \(error.localizedDescription)]")
            }
        }
    }

    static func processAttachment(
        kind: AttachmentKind,
        data: Data,
        fileName: String?,
        model: LLMModelConfiguration
    ) async -> AttachmentProcessingResult? {
        let capabilities = model.capabilities
        let label = fileName ?? kind.rawValue.capitalized

        switch kind {
        case .pdf:
            guard capabilities.supportsPDFAnalysis else { return nil }
            let body = extractPDFText(from: data)
            let mode = capabilities.pdfAnalysisMode
            return AttachmentProcessingResult(
                contextBlock: """
                --- Attached PDF (\(mode.displayName)): \(label) ---
                \(body)
                --- End PDF ---
                """,
                mode: mode,
                summary: "PDF analyzed with \(mode.displayName)"
            )

        case .image:
            guard capabilities.supportsImageAnalysis else { return nil }
            let mode = capabilities.imageAnalysisMode
            if mode == .nativeMultimodal {
                let ocr = await extractImageText(from: data)
                let weightsNote = ModelVisionSupport.hasMMProjOnDisk(model)
                    ? "Vision projector (mmproj) is installed for this model."
                    : "Vision projector file is missing; using OCR only."
                return AttachmentProcessingResult(
                    contextBlock: """
                    --- Attached Image (vision model · OCR context): \(label) ---
                    \(weightsNote)
                    Extracted text from the image (Vision OCR):
                    \(ocr)

                    Use the OCR text and the user's question together. For charts or photos, describe what you infer from the text and context.
                    --- End Image ---
                    """,
                    mode: mode,
                    summary: "Image · vision model + OCR"
                )
            } else {
                let ocr = await extractImageText(from: data)
                return AttachmentProcessingResult(
                    contextBlock: """
                    --- Attached Image (Vision OCR): \(label) ---
                    \(ocr)
                    --- End Image ---
                    """,
                    mode: .visionOCR,
                    summary: "Image analyzed with Vision OCR"
                )
            }
        }
    }

    /// Legacy helper kept for compatibility.
    static func buildAttachmentContext(
        kind: AttachmentKind,
        data: Data,
        fileName: String?
    ) async -> String {
        let label = fileName ?? kind.rawValue.capitalized
        switch kind {
        case .pdf:
            let body = extractPDFText(from: data)
            return """
            --- Attached PDF: \(label) ---
            \(body)
            --- End PDF ---
            """
        case .image:
            let ocr = await extractImageText(from: data)
            return """
            --- Attached Image: \(label) ---
            Extracted content (OCR):
            \(ocr)
            --- End Image ---
            """
        }
    }
}
