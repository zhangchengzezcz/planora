#if os(macOS)
import AppKit
import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox

nonisolated enum WritingProcessExportError: LocalizedError {
    case noSelectedFrames
    case unreadableFrame(String)
    case writerInitializationFailed(String)
    case writerAppendFailed
    case writerFailed(String)
    case storyboardFailed(String)

    var errorDescription: String? {
        let isChinese = PlanoraLocalization.preferredLocale.language.languageCode?.identifier == "zh"
        switch self {
        case .noSelectedFrames:
            return isChinese ? "请至少选择一张截图后再导出。" : "Select at least one frame before exporting."
        case .unreadableFrame(let name):
            return isChinese ? "无法读取截图文件：\(name)" : "Could not read captured frame: \(name)"
        case .writerInitializationFailed(let reason):
            return isChinese ? "无法初始化 H.265 视频编码器：\(reason)" : "Unable to initialize H.265 video encoder: \(reason)"
        case .writerAppendFailed:
            return isChinese ? "写入视频帧时发生错误。" : "Failed to append frame buffer to video writer."
        case .writerFailed(let reason):
            return isChinese ? "H.265 视频导出失败：\(reason)" : "H.265 video export failed: \(reason)"
        case .storyboardFailed(let reason):
            return isChinese ? "生成 Storyboard 失败：\(reason)" : "Failed to generate storyboard: \(reason)"
        }
    }
}

enum WritingProcessExporter {
    // MARK: - H.265 (HEVC) Video Export

    nonisolated static func exportHEVCVideo(
        project: WritingProject,
        frames: [WritingFrame],
        storage: WritingProcessStorage,
        options: WritingVideoExportOptions,
        outputURL: URL,
        onProgress: @Sendable (Double) -> Void = { _ in }
    ) async throws -> WritingVideoExportResult {
        guard !frames.isEmpty else {
            throw WritingProcessExportError.noSelectedFrames
        }

        let orderedFrames = frames.sorted {
            if $0.capturedAt != $1.capturedAt { return $0.capturedAt < $1.capturedAt }
            return $0.id.uuidString < $1.id.uuidString
        }

        guard let firstImage = loadCGImage(at: storage.frameURL(projectID: project.id, fileName: orderedFrames[0].fileName)) else {
            throw WritingProcessExportError.unreadableFrame(orderedFrames[0].fileName)
        }

        let targetSize = WritingProcessStorage.evenDimensions(
            sourceWidth: firstImage.width,
            sourceHeight: firstImage.height,
            maxWidth: options.resolution.maxWidth
        )
        let width = targetSize.width
        let height = targetSize.height

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        } catch {
            throw WritingProcessExportError.writerInitializationFailed(error.localizedDescription)
        }

        let compressionProperties: [String: Any] = [
            AVVideoAverageBitRateKey: options.resolution.averageBitRate,
            AVVideoMaxKeyFrameIntervalKey: 30,
            AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main_AutoLevel as String
        ]
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compressionProperties
        ]

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let bufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: bufferAttributes
        )

        guard writer.canAdd(input) else {
            throw WritingProcessExportError.writerInitializationFailed("AVAssetWriter cannot accept HEVC input.")
        }
        writer.add(input)

        guard writer.startWriting() else {
            throw WritingProcessExportError.writerInitializationFailed(writer.error?.localizedDescription ?? "Unknown error")
        }
        writer.startSession(atSourceTime: .zero)

        let timescale: CMTimeScale = 600
        let frameTicks = max(60, Int64((options.secondsPerFrame * Double(timescale)).rounded()))
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var lastPixelBuffer: CVPixelBuffer?
        var lastPresentationTick: Int64 = 0

        for (index, frame) in orderedFrames.enumerated() {
            try Task.checkCancellation()

            let image: CGImage
            if index == 0 {
                image = firstImage
            } else {
                let url = storage.frameURL(projectID: project.id, fileName: frame.fileName)
                guard let loaded = loadCGImage(at: url) else {
                    throw WritingProcessExportError.unreadableFrame(frame.fileName)
                }
                image = loaded
            }

            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                try await Task.sleep(for: .milliseconds(5))
            }

            let caption = "\(project.title) · \(dateFormatter.string(from: frame.capturedAt)) · #\(index + 1)/\(orderedFrames.count)"
            let pixelBuffer = try renderPixelBuffer(
                pool: adaptor.pixelBufferPool,
                width: width,
                height: height,
                image: image,
                watermarkText: options.showTimestampWatermark ? caption : nil
            )

            let tick = Int64(index) * frameTicks
            let pts = CMTime(value: tick, timescale: timescale)
            guard adaptor.append(pixelBuffer, withPresentationTime: pts) else {
                writer.cancelWriting()
                throw WritingProcessExportError.writerFailed(writer.error?.localizedDescription ?? "Append failed")
            }

            lastPixelBuffer = pixelBuffer
            lastPresentationTick = tick
            onProgress(Double(index + 1) / Double(orderedFrames.count))
        }

        let totalTicks = Int64(orderedFrames.count) * frameTicks
        if let tailBuffer = lastPixelBuffer {
            let holdTick = max(lastPresentationTick + 1, totalTicks - min(60, frameTicks / 2))
            if holdTick > lastPresentationTick {
                while !input.isReadyForMoreMediaData {
                    try Task.checkCancellation()
                    try await Task.sleep(for: .milliseconds(5))
                }
                _ = adaptor.append(tailBuffer, withPresentationTime: CMTime(value: holdTick, timescale: timescale))
            }
        }

        writer.endSession(atSourceTime: CMTime(value: totalTicks, timescale: timescale))
        input.markAsFinished()
        await writer.finishWriting()

        if writer.status != .completed {
            throw WritingProcessExportError.writerFailed(writer.error?.localizedDescription ?? "Writer did not complete")
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: outputURL.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        return WritingVideoExportResult(
            url: outputURL,
            frameCount: orderedFrames.count,
            byteSize: fileSize,
            durationSeconds: Double(orderedFrames.count) * options.secondsPerFrame,
            codec: "H.265 (HEVC)"
        )
    }

    nonisolated private static func renderPixelBuffer(
        pool: CVPixelBufferPool?,
        width: Int,
        height: Int,
        image: CGImage,
        watermarkText: String?
    ) throws -> CVPixelBuffer {
        var bufferOut: CVPixelBuffer?
        let status: CVReturn
        if let pool {
            status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &bufferOut)
        } else {
            let attrs: [String: Any] = [
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]
            status = CVPixelBufferCreate(
                kCFAllocatorDefault,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                attrs as CFDictionary,
                &bufferOut
            )
        }

        guard status == kCVReturnSuccess, let pixelBuffer = bufferOut else {
            throw WritingProcessExportError.writerAppendFailed
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            throw WritingProcessExportError.writerAppendFailed
        }

        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo
        ) else {
            throw WritingProcessExportError.writerAppendFailed
        }

        ctx.interpolationQuality = .high
        ctx.setFillColor(red: 18.0 / 255.0, green: 19.0 / 255.0, blue: 23.0 / 255.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let fitRect = aspectFitRect(
            imageSize: CGSize(width: image.width, height: image.height),
            bounds: CGRect(x: 0, y: 0, width: width, height: height)
        )
        ctx.draw(image, in: fitRect)

        if let watermarkText, !watermarkText.isEmpty {
            drawWatermark(in: ctx, canvasWidth: CGFloat(width), text: watermarkText)
        }

        return pixelBuffer
    }

    nonisolated private static func drawWatermark(in ctx: CGContext, canvasWidth: CGFloat, text: String) {
        let scale = max(0.75, canvasWidth / 1920.0)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 20.0 * scale, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let attrString = NSAttributedString(string: text, attributes: attributes)
        let textSize = attrString.size()
        let padX: CGFloat = 14.0 * scale
        let padY: CGFloat = 8.0 * scale
        let margin: CGFloat = 24.0 * scale
        let pillWidth = min(canvasWidth - margin * 2, ceil(textSize.width) + padX * 2)
        let pillHeight = ceil(textSize.height) + padY * 2
        let pillRect = CGRect(
            x: canvasWidth - margin - pillWidth,
            y: margin,
            width: pillWidth,
            height: pillHeight
        )

        let path = CGPath(roundedRect: pillRect, cornerWidth: 10.0 * scale, cornerHeight: 10.0 * scale, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 0.70)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setStrokeColor(red: 1, green: 1, blue: 1, alpha: 0.22)
        ctx.setLineWidth(1.0 * scale)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let textRect = CGRect(
            x: pillRect.minX + padX,
            y: pillRect.minY + (pillHeight - textSize.height) / 2.0,
            width: pillRect.width - padX * 2,
            height: textSize.height
        )
        attrString.draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: - Storyboard Export (PDF & PNG)

    nonisolated static func exportStoryboard(
        project: WritingProject,
        frames: [WritingFrame],
        storage: WritingProcessStorage,
        options: WritingStoryboardExportOptions,
        outputURL: URL,
        onProgress: @Sendable (Double) -> Void = { _ in }
    ) async throws -> WritingStoryboardExportResult {
        guard !frames.isEmpty else {
            throw WritingProcessExportError.noSelectedFrames
        }

        let orderedFrames = frames.sorted {
            if $0.capturedAt != $1.capturedAt { return $0.capturedAt < $1.capturedAt }
            return $0.id.uuidString < $1.id.uuidString
        }

        let perPage = max(1, options.layout.framesPerPage)
        let pageCount = Int(ceil(Double(orderedFrames.count) / Double(perPage)))
        let pageWidth: CGFloat = 842
        let pageHeight: CGFloat = 595

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }

        switch options.format {
        case .pdf:
            var mediaBox = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
            guard let consumer = CGDataConsumer(url: outputURL as CFURL),
                  let pdfContext = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
                throw WritingProcessExportError.storyboardFailed("Unable to create PDF context.")
            }

            for pageIndex in 0..<pageCount {
                try Task.checkCancellation()
                let start = pageIndex * perPage
                let end = min(orderedFrames.count, start + perPage)
                let slice = Array(orderedFrames[start..<end])

                pdfContext.beginPDFPage(nil)
                drawStoryboardPage(
                    in: pdfContext,
                    pageWidth: pageWidth,
                    pageHeight: pageHeight,
                    project: project,
                    allFrames: orderedFrames,
                    pageFrames: slice,
                    startNumber: start + 1,
                    pageIndex: pageIndex,
                    pageCount: pageCount,
                    layout: options.layout,
                    storage: storage,
                    dateFormatter: dateFormatter
                )
                pdfContext.endPDFPage()
                onProgress(Double(pageIndex + 1) / Double(pageCount))
            }
            pdfContext.closePDF()

            let attrs = try? FileManager.default.attributesOfItem(atPath: outputURL.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            return WritingStoryboardExportResult(
                primaryURL: outputURL,
                outputURLs: [outputURL],
                pageCount: pageCount,
                frameCount: orderedFrames.count,
                byteSize: size,
                format: .pdf
            )

        case .png:
            let scale: CGFloat = 2.0
            let singleW = Int(pageWidth * scale)
            let singleH = Int(pageHeight * scale)

            if pageCount <= 4 {
                let totalH = singleH * pageCount
                guard let ctx = CGContext(
                    data: nil,
                    width: singleW,
                    height: totalH,
                    bitsPerComponent: 8,
                    bytesPerRow: singleW * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else {
                    throw WritingProcessExportError.storyboardFailed("Unable to allocate PNG canvas.")
                }

                for pageIndex in 0..<pageCount {
                    try Task.checkCancellation()
                    let start = pageIndex * perPage
                    let end = min(orderedFrames.count, start + perPage)
                    let slice = Array(orderedFrames[start..<end])

                    ctx.saveGState()
                    let yOffset = CGFloat(pageCount - 1 - pageIndex) * CGFloat(singleH)
                    ctx.translateBy(x: 0, y: yOffset)
                    ctx.scaleBy(x: scale, y: scale)
                    drawStoryboardPage(
                        in: ctx,
                        pageWidth: pageWidth,
                        pageHeight: pageHeight,
                        project: project,
                        allFrames: orderedFrames,
                        pageFrames: slice,
                        startNumber: start + 1,
                        pageIndex: pageIndex,
                        pageCount: pageCount,
                        layout: options.layout,
                        storage: storage,
                        dateFormatter: dateFormatter
                    )
                    ctx.restoreGState()
                    onProgress(Double(pageIndex + 1) / Double(pageCount))
                }

                guard let cgOut = ctx.makeImage(),
                      let dest = CGImageDestinationCreateWithURL(outputURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                    throw WritingProcessExportError.storyboardFailed("Unable to write PNG output.")
                }
                CGImageDestinationAddImage(dest, cgOut, nil)
                guard CGImageDestinationFinalize(dest) else {
                    throw WritingProcessExportError.storyboardFailed("PNG finalization failed.")
                }

                let attrs = try? FileManager.default.attributesOfItem(atPath: outputURL.path)
                let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                return WritingStoryboardExportResult(
                    primaryURL: outputURL,
                    outputURLs: [outputURL],
                    pageCount: pageCount,
                    frameCount: orderedFrames.count,
                    byteSize: size,
                    format: .png
                )
            } else {
                let baseURL = outputURL.deletingPathExtension()
                var urls: [URL] = []
                var totalSize: Int64 = 0
                for pageIndex in 0..<pageCount {
                    try Task.checkCancellation()
                    let targetURL = pageIndex == 0
                        ? outputURL
                        : URL(fileURLWithPath: "\(baseURL.path)-page\(pageIndex + 1).png")
                    guard let ctx = CGContext(
                        data: nil,
                        width: singleW,
                        height: singleH,
                        bitsPerComponent: 8,
                        bytesPerRow: singleW * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                    ) else {
                        throw WritingProcessExportError.storyboardFailed("Unable to allocate PNG page buffer.")
                    }

                    ctx.saveGState()
                    ctx.scaleBy(x: scale, y: scale)
                    let start = pageIndex * perPage
                    let end = min(orderedFrames.count, start + perPage)
                    let slice = Array(orderedFrames[start..<end])
                    drawStoryboardPage(
                        in: ctx,
                        pageWidth: pageWidth,
                        pageHeight: pageHeight,
                        project: project,
                        allFrames: orderedFrames,
                        pageFrames: slice,
                        startNumber: start + 1,
                        pageIndex: pageIndex,
                        pageCount: pageCount,
                        layout: options.layout,
                        storage: storage,
                        dateFormatter: dateFormatter
                    )
                    ctx.restoreGState()

                    guard let cgOut = ctx.makeImage(),
                          let dest = CGImageDestinationCreateWithURL(targetURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                        throw WritingProcessExportError.storyboardFailed("Unable to write PNG page.")
                    }
                    CGImageDestinationAddImage(dest, cgOut, nil)
                    guard CGImageDestinationFinalize(dest) else {
                        throw WritingProcessExportError.storyboardFailed("PNG finalization failed.")
                    }
                    urls.append(targetURL)
                    let attrs = try? FileManager.default.attributesOfItem(atPath: targetURL.path)
                    totalSize += (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                    onProgress(Double(pageIndex + 1) / Double(pageCount))
                }
                return WritingStoryboardExportResult(
                    primaryURL: urls[0],
                    outputURLs: urls,
                    pageCount: pageCount,
                    frameCount: orderedFrames.count,
                    byteSize: totalSize,
                    format: .png
                )
            }
        }
    }

    nonisolated private static func drawStoryboardPage(
        in ctx: CGContext,
        pageWidth: CGFloat,
        pageHeight: CGFloat,
        project: WritingProject,
        allFrames: [WritingFrame],
        pageFrames: [WritingFrame],
        startNumber: Int,
        pageIndex: Int,
        pageCount: Int,
        layout: WritingStoryboardLayout,
        storage: WritingProcessStorage,
        dateFormatter: DateFormatter
    ) {
        ctx.interpolationQuality = .high
        ctx.setFillColor(red: 248.0 / 255.0, green: 249.0 / 255.0, blue: 251.0 / 255.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight))

        let margin: CGFloat = 26
        let headerHeight: CGFloat = pageIndex == 0 ? 58 : 34
        let isChinese = PlanoraLocalization.preferredLocale.language.languageCode?.identifier == "zh"

        // Header block (top-left coordinates mapped into unflipped CGContext)
        let titleRect = cgRect(topLeftX: margin, topLeftY: 18, width: pageWidth - margin * 2 - 110, height: 26, pageHeight: pageHeight)
        let pageLabel = isChinese
            ? "第 \(pageIndex + 1) / \(pageCount) 页"
            : "Page \(pageIndex + 1) of \(pageCount)"
        let pageRect = cgRect(topLeftX: pageWidth - margin - 110, topLeftY: 20, width: 110, height: 18, pageHeight: pageHeight)

        drawText(
            project.title,
            in: ctx,
            rect: titleRect,
            font: .systemFont(ofSize: pageIndex == 0 ? 18 : 14, weight: .bold),
            color: NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.16, alpha: 1.0)
        )
        drawText(
            pageLabel,
            in: ctx,
            rect: pageRect,
            font: .monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold),
            color: NSColor(calibratedRed: 0.35, green: 0.39, blue: 0.47, alpha: 1.0),
            alignment: .right
        )

        if pageIndex == 0 {
            let firstDate = dateFormatter.string(from: allFrames.first?.capturedAt ?? project.createdAt)
            let lastDate = dateFormatter.string(from: allFrames.last?.capturedAt ?? project.updatedAt)
            let durationText = formatDuration(project.totalActiveSeconds, isChinese: isChinese)
            let intervalText = isChinese ? "每 \(project.intervalSeconds) 秒" : "Every \(project.intervalSeconds)s"
            var summaryParts: [String] = []
            if let taskTitle = project.linkedTaskTitle, !taskTitle.isEmpty {
                summaryParts.append(isChinese ? "关联任务：\(taskTitle)" : "Task: \(taskTitle)")
            }
            summaryParts.append("\(firstDate) → \(lastDate)")
            summaryParts.append(isChinese ? "有效写作：\(durationText)" : "Active: \(durationText)")
            summaryParts.append(intervalText)
            summaryParts.append(isChinese ? "已选 \(allFrames.count) / 共 \(project.frames.count) 张" : "\(allFrames.count) of \(project.frames.count) frames")

            let metaRect = cgRect(topLeftX: margin, topLeftY: 44, width: pageWidth - margin * 2, height: 18, pageHeight: pageHeight)
            drawText(
                summaryParts.joined(separator: "   ·   "),
                in: ctx,
                rect: metaRect,
                font: .systemFont(ofSize: 10.5, weight: .medium),
                color: NSColor(calibratedRed: 0.32, green: 0.36, blue: 0.44, alpha: 1.0)
            )
        }

        let dividerY = 18 + headerHeight - 8
        ctx.saveGState()
        ctx.setStrokeColor(red: 0.84, green: 0.86, blue: 0.90, alpha: 1.0)
        ctx.setLineWidth(1.0)
        let lineY = pageHeight - dividerY
        ctx.move(to: CGPoint(x: margin, y: lineY))
        ctx.addLine(to: CGPoint(x: pageWidth - margin, y: lineY))
        ctx.strokePath()
        ctx.restoreGState()

        let gridTop = dividerY + 12
        let bottomMargin: CGFloat = 20
        let colGap: CGFloat = 14
        let rowGap: CGFloat = 14
        let cols = layout.columns
        let rows = layout.rows
        let usableW = pageWidth - margin * 2 - colGap * CGFloat(cols - 1)
        let usableH = pageHeight - gridTop - bottomMargin - rowGap * CGFloat(rows - 1)
        let cellW = usableW / CGFloat(cols)
        let cellH = usableH / CGFloat(rows)

        for (offset, frame) in pageFrames.enumerated() {
            let col = offset % cols
            let row = offset / cols
            let cellTopX = margin + CGFloat(col) * (cellW + colGap)
            let cellTopY = gridTop + CGFloat(row) * (cellH + rowGap)
            let cardRect = cgRect(topLeftX: cellTopX, topLeftY: cellTopY, width: cellW, height: cellH, pageHeight: pageHeight)

            let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 8, cornerHeight: 8, transform: nil)
            ctx.saveGState()
            ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            ctx.addPath(cardPath)
            ctx.fillPath()
            ctx.setStrokeColor(red: 0.82, green: 0.85, blue: 0.89, alpha: 1.0)
            ctx.setLineWidth(0.8)
            ctx.addPath(cardPath)
            ctx.strokePath()
            ctx.restoreGState()

            let captionH: CGFloat = layout == .grid3x3 ? 28 : 34
            let imagePad: CGFloat = 6
            let imageContainer = cgRect(
                topLeftX: cellTopX + imagePad,
                topLeftY: cellTopY + imagePad,
                width: cellW - imagePad * 2,
                height: max(30, cellH - captionH - imagePad * 2),
                pageHeight: pageHeight
            )

            ctx.saveGState()
            ctx.setFillColor(red: 0.94, green: 0.95, blue: 0.97, alpha: 1.0)
            ctx.fill(imageContainer)
            if let image = loadCGImage(at: storage.frameURL(projectID: project.id, fileName: frame.fileName)) {
                let drawRect = aspectFitRect(
                    imageSize: CGSize(width: image.width, height: image.height),
                    bounds: imageContainer
                )
                ctx.draw(image, in: drawRect)
            }
            ctx.restoreGState()

            let indexLabel = String(format: "#%02d", startNumber + offset)
            let timeLabel = dateFormatter.string(from: frame.capturedAt)
            let noteText = frame.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let captionRect = cgRect(
                topLeftX: cellTopX + 8,
                topLeftY: cellTopY + cellH - captionH + 3,
                width: cellW - 16,
                height: captionH - 6,
                pageHeight: pageHeight
            )
            let captionFontSize: CGFloat = layout == .grid3x3 ? 8.5 : 9.5
            let captionLine = noteText.isEmpty ? "\(indexLabel)  ·  \(timeLabel)" : "\(indexLabel)  ·  \(timeLabel)\n\(noteText)"
            drawText(
                captionLine,
                in: ctx,
                rect: captionRect,
                font: .monospacedDigitSystemFont(ofSize: captionFontSize, weight: .medium),
                color: NSColor(calibratedRed: 0.18, green: 0.21, blue: 0.28, alpha: 1.0)
            )
        }
    }

    nonisolated private static func cgRect(
        topLeftX: CGFloat,
        topLeftY: CGFloat,
        width: CGFloat,
        height: CGFloat,
        pageHeight: CGFloat
    ) -> CGRect {
        CGRect(x: topLeftX, y: pageHeight - topLeftY - height, width: width, height: height)
    }

    nonisolated private static func drawText(
        _ string: String,
        in ctx: CGContext,
        rect: CGRect,
        font: NSFont,
        color: NSColor,
        alignment: NSTextAlignment = .left
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSAttributedString(string: string, attributes: attributes).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        )
        NSGraphicsContext.restoreGraphicsState()
    }

    nonisolated static func loadCGImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    nonisolated private static func aspectFitRect(imageSize: CGSize, bounds: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return bounds
        }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let drawnW = imageSize.width * scale
        let drawnH = imageSize.height * scale
        return CGRect(
            x: bounds.midX - drawnW / 2.0,
            y: bounds.midY - drawnH / 2.0,
            width: drawnW,
            height: drawnH
        )
    }

    nonisolated private static func formatDuration(_ seconds: Int, isChinese: Bool) -> String {
        let mins = seconds / 60
        let hrs = mins / 60
        let remMins = mins % 60
        if hrs > 0 {
            return isChinese ? "\(hrs) 小时 \(remMins) 分钟" : "\(hrs)h \(remMins)m"
        }
        if mins > 0 {
            return isChinese ? "\(mins) 分钟" : "\(mins)m"
        }
        return isChinese ? "\(seconds) 秒" : "\(seconds)s"
    }
}
#endif
