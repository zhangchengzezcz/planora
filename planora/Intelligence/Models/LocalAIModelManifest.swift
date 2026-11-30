import Foundation

nonisolated struct LocalAIModelFile: Codable, Equatable, Sendable {
    let path: String
    let downloadURL: URL?
    let size: Int64
    let sha256: String
    var downloadPartSize: Int64? = nil

    func location(for requested: Range<Int64>) throws -> (url: URL, range: Range<Int64>, total: Int64) {
        guard let downloadURL, requested.lowerBound >= 0, requested.upperBound <= size, !requested.isEmpty else {
            throw LocalAIError.invalidManifest
        }
        guard let part = downloadPartSize else { return (downloadURL, requested, size) }
        guard part > 0 else { throw LocalAIError.invalidManifest }
        let index = requested.lowerBound / part
        let offset = index * part
        let total = min(part, size - offset)
        guard requested.upperBound <= offset + total else { throw LocalAIError.invalidManifest }
        let name = path + String(format: ".part-%03lld", index)
        return (downloadURL.deletingLastPathComponent().appendingPathComponent(name),
                (requested.lowerBound - offset)..<(requested.upperBound - offset), total)
    }
}

nonisolated struct LocalAIModelManifest: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let displayName: String
    let version: String
    let parameterCount: String
    let quantization: String
    let minimumMemoryGB: Int
    let recommendedMemoryGB: Int
    let capabilities: AIModelCapabilities
    let files: [LocalAIModelFile]
    let license: String
    let sourceURL: URL

    var downloadSize: Int64 { files.reduce(0) { $0 + $1.size } }
    var isLocalImport: Bool { files.allSatisfy { $0.downloadURL == nil } }

    /// Leading numeric revision parsed from semantic version strings like "10.0-6bit-body-4bit-emb" -> 10.
    var revisionNumber: Int? {
        let digits = version.prefix { $0.isNumber }
        return digits.isEmpty ? nil : Int(digits)
    }

    func isNewer(than other: Self) -> Bool {
        guard id == other.id, !containsSameArtifact(as: other) else { return false }
        if let lhs = revisionNumber, let rhs = other.revisionNumber {
            return lhs > rhs
        }
        return version.compare(other.version, options: .numeric) == .orderedDescending
    }

    func isOlder(than other: Self) -> Bool {
        guard id == other.id, !containsSameArtifact(as: other) else { return false }
        if let lhs = revisionNumber, let rhs = other.revisionNumber {
            return lhs < rhs
        }
        return version.compare(other.version, options: .numeric) == .orderedAscending
    }

    func containsSameArtifact(as other: Self) -> Bool {
        id == other.id && version == other.version && files.count == other.files.count
            && files.allSatisfy { file in
                other.files.contains { $0.path == file.path && $0.size == file.size && $0.sha256 == file.sha256 }
            }
    }

    func validate() throws {
        guard Self.isSafeComponent(id), Self.isSafeComponent(version), !files.isEmpty, files.count <= 64,
              Set(files.map(\.path)).count == files.count,
              isLocalImport || files.allSatisfy({ $0.downloadURL != nil }) else { throw LocalAIError.invalidManifest }
        var total: Int64 = 0
        for file in files {
            guard Self.isSafeComponent(file.path), file.path != "manifest.json", !file.path.hasPrefix(".ranges-"), file.size > 0,
                  file.size <= 4_000_000_000,
                  file.sha256.count == 64,
                  file.sha256.allSatisfy({ "0123456789abcdef".contains($0) }) else {
                throw LocalAIError.invalidManifest
            }
            if let url = file.downloadURL, url.scheme != "https" || url.host == nil {
                throw LocalAIError.invalidManifest
            }
            if let part = file.downloadPartSize {
                guard file.downloadURL != nil, part >= LocalAIDownloadPolicy.rangeSize, part <= file.size,
                      part % LocalAIDownloadPolicy.rangeSize == 0 else { throw LocalAIError.invalidManifest }
            }
            let sum = total.addingReportingOverflow(file.size)
            guard !sum.overflow, sum.partialValue <= 8_000_000_000 else { throw LocalAIError.invalidManifest }
            total = sum.partialValue
        }
    }

    static func isSafeComponent(_ value: String) -> Bool {
        !value.isEmpty && value != "." && value != ".." && value.count <= 160
            && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }
    }
}

nonisolated struct InstalledAIModel: Equatable, Sendable {
    let manifest: LocalAIModelManifest
    let directory: URL
}

nonisolated enum LocalAIError: LocalizedError, Sendable {
    case invalidManifest, insufficientStorage, verificationFailed(String), invalidResponse
    case modelNotInstalled, invalidRequest, runtimeUnavailable, unsafeStorage
    case runtimeBusy, contextTooLong

    var errorDescription: String? {
        switch self {
        case .invalidManifest: "The model manifest is invalid."
        case .insufficientStorage: "There is not enough free storage to install this model."
        case .verificationFailed(let file): "Model verification failed: \(file). Check the model package and try again."
        case .invalidResponse: "The model server returned an unexpected response. Please retry."
        case .modelNotInstalled: "Download and verify this model before selecting it."
        case .invalidRequest: "The Intelligence request is invalid."
        case .runtimeUnavailable:
            AILocalized.text("Local inference is unavailable on this device. Your data was not changed.",
                             "此设备暂不支持本地模型。你的数据没有更改。")
        case .unsafeStorage: "The AI storage location contains an unexpected symbolic link."
        case .runtimeBusy: "Another local AI operation is running. Please wait or cancel it."
        case .contextTooLong: "This input is too long. Please select a smaller excerpt."
        }
    }
}

nonisolated struct LocalAIPreferences: Codable, Equatable, Sendable {
    var selectedModelID: String?
    var automaticSelection = true
}

nonisolated struct AIStorageUsage: Equatable, Sendable {
    var models: Int64 = 0
    var cache: Int64 = 0
    var total: Int64 { models + cache }
}
