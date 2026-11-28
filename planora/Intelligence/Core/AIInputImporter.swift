import Foundation
import Vision
import PDFKit
import ImageIO

nonisolated enum AIInputImporter {
    static func read(_ url: URL) async throws -> String {
        let worker = Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true, let size = values.fileSize, size <= 20_000_000 else {
                throw LocalAIError.invalidRequest
            }
            let text: String
            switch url.pathExtension.lowercased() {
            case "txt":
                text = try String(contentsOf: url, encoding: .utf8)
            case "pdf":
                guard let document = PDFDocument(url: url), document.pageCount <= 30 else { throw LocalAIError.invalidRequest }
                text = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined(separator: "\n")
            case "png", "jpg", "jpeg", "heic", "tiff":
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: 3_000,
                        kCGImageSourceCreateThumbnailWithTransform: true
                      ] as CFDictionary) else { throw LocalAIError.invalidRequest }
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["zh-Hans", "en-US"]
                request.usesLanguageCorrection = true
                try VNImageRequestHandler(cgImage: image).perform([request])
                text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            default: throw LocalAIError.invalidRequest
            }
            try Task.checkCancellation()
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw LocalAIError.invalidRequest }
            guard text.utf8.count <= 12_000 else { throw LocalAIError.contextTooLong }
            return text
        }
        return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }

    static func readImage(_ data: Data) async throws -> String {
        guard data.count <= 20_000_000 else { throw LocalAIError.invalidRequest }
        let worker = Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 3_000,
                    kCGImageSourceCreateThumbnailWithTransform: true
                  ] as CFDictionary) else { throw LocalAIError.invalidRequest }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.usesLanguageCorrection = true
            try Task.checkCancellation()
            try VNImageRequestHandler(cgImage: image).perform([request])
            try Task.checkCancellation()
            let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            guard !text.isEmpty, text.utf8.count <= 12_000 else { throw LocalAIError.invalidRequest }
            return text
        }
        return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }
}
