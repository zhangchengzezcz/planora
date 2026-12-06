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

            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                try await Task.sleep(for: .milliseconds(5))
            }

            let (pixelBuffer, tick) = try autoreleasepool { () -> (CVPixelBuffer, Int64) in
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

                let caption = "\(project.title) · \(dateFormatter.string(from: frame.capturedAt)) · #\(index + 1)/\(orderedFrames.count)"
                let buffer = try renderPixelBuffer(
                    pool: adaptor.pixelBufferPool,
                    width: width,
                    height: height,
                    image: image,
                    watermarkText: options.showTimestampWatermark ? caption : nil
                )
                return (buffer, Int64(index) * frameTicks)
            }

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
        // Portrait A4 (595 x 842 pt)
        let pageWidth: CGFloat = 595
        let pageHeight: CGFloat = 842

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
                autoreleasepool {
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
                        options: options,
                        storage: storage,
                        dateFormatter: dateFormatter
                    )
                    pdfContext.endPDFPage()
                }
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
                    autoreleasepool {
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
                            options: options,
                            storage: storage,
                            dateFormatter: dateFormatter
                        )
                        ctx.restoreGState()
                    }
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
                    var pageURL: URL?
                    var pageBytes: Int64 = 0
                    try autoreleasepool {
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
                            options: options,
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
                        pageURL = targetURL
                        let attrs = try? FileManager.default.attributesOfItem(atPath: targetURL.path)
                        pageBytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                    }
                    if let pageURL {
                        urls.append(pageURL)
                        totalSize += pageBytes
                    }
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
        options: WritingStoryboardExportOptions,
        storage: WritingProcessStorage,
        dateFormatter: DateFormatter
    ) {
        ctx.interpolationQuality = .high
        // Pure white page background, pure black typography, zero borders or divider lines.
        ctx.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight))

        let layout = options.layout
        let isChinese = options.language == .chinese
        let pureBlack = NSColor(calibratedRed: 0, green: 0, blue: 0, alpha: 1.0)
        let marginX: CGFloat = 24
        let usableHeaderW = pageWidth - marginX * 2
        let footerH: CGFloat = 24
        var gridTop: CGFloat = 20

        if pageIndex == 0 {
            var cursorY: CGFloat = 20
            let titleFont = NSFont.systemFont(ofSize: 16, weight: .bold)
            let titleH = ceil(measureTextHeight(project.title, width: usableHeaderW, font: titleFont))
            let titleRect = cgRect(topLeftX: marginX, topLeftY: cursorY, width: usableHeaderW, height: titleH + 2, pageHeight: pageHeight)
            drawText(
                project.title,
                in: ctx,
                rect: titleRect,
                pageHeight: pageHeight,
                font: titleFont,
                color: pureBlack,
                lineBreakMode: .byWordWrapping
            )
            cursorY += titleH + 4

            if let taskTitle = project.linkedTaskTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
               !taskTitle.isEmpty {
                let taskText = isChinese ? "关联任务：\(taskTitle)" : "Linked task: \(taskTitle)"
                let taskFont = NSFont.systemFont(ofSize: 10, weight: .regular)
                let taskH = ceil(measureTextHeight(taskText, width: usableHeaderW, font: taskFont))
                let taskRect = cgRect(topLeftX: marginX, topLeftY: cursorY, width: usableHeaderW, height: taskH + 4, pageHeight: pageHeight)
                drawText(
                    taskText,
                    in: ctx,
                    rect: taskRect,
                    pageHeight: pageHeight,
                    font: taskFont,
                    color: pureBlack,
                    lineBreakMode: .byWordWrapping
                )
                cursorY += taskH + 3
            }

            let rangeFormatter = DateFormatter()
            rangeFormatter.locale = Locale(identifier: "en_US_POSIX")
            rangeFormatter.dateFormat = "yyyy-MM-dd HH:mm"
            let dayOnlyFmt = DateFormatter()
            dayOnlyFmt.locale = Locale(identifier: "en_US_POSIX")
            dayOnlyFmt.dateFormat = "yyyy-MM-dd"
            let timeOnlyFmt = DateFormatter()
            timeOnlyFmt.locale = Locale(identifier: "en_US_POSIX")
            timeOnlyFmt.dateFormat = "HH:mm"

            let startDate = allFrames.first?.capturedAt ?? project.createdAt
            let endDate = allFrames.last?.capturedAt ?? project.updatedAt
            let rangeText = dayOnlyFmt.string(from: startDate) == dayOnlyFmt.string(from: endDate)
                ? "\(rangeFormatter.string(from: startDate)) – \(timeOnlyFmt.string(from: endDate))"
                : "\(rangeFormatter.string(from: startDate)) – \(rangeFormatter.string(from: endDate))"

            let durationText = formatDuration(project.totalActiveSeconds, isChinese: isChinese)
            let speedLabel: String
            if project.intervalSeconds < 60 {
                speedLabel = isChinese ? "每 \(project.intervalSeconds) 秒" : "Every \(project.intervalSeconds)s"
            } else {
                let mins = project.intervalSeconds / 60
                speedLabel = isChinese ? "每 \(mins) 分钟" : "Every \(mins) min"
            }

            let breaks = project.interruptionSummary
            var metaParts: [String] = [
                rangeText,
                isChinese ? "总时长：\(durationText)" : "Total time: \(durationText)",
                isChinese ? "采集频率：\(speedLabel)" : "Record speed: \(speedLabel)",
            ]
            if breaks.count > 0 {
                let breakDuration = formatDuration(breaks.totalBreakSeconds, isChinese: isChinese)
                metaParts.append(isChinese
                    ? "中途中断：\(breaks.count) 次（共 \(breakDuration)）"
                    : "Breaks: \(breaks.count) (\(breakDuration))")
            }

            let metaText = metaParts.joined(separator: "    ")
            let metaFont = NSFont.systemFont(ofSize: 9.5, weight: .regular)
            let metaH = ceil(measureTextHeight(metaText, width: usableHeaderW, font: metaFont))
            let metaRect = cgRect(topLeftX: marginX, topLeftY: cursorY, width: usableHeaderW, height: metaH + 4, pageHeight: pageHeight)
            drawText(
                metaText,
                in: ctx,
                rect: metaRect,
                pageHeight: pageHeight,
                font: metaFont,
                color: pureBlack,
                lineBreakMode: .byWordWrapping
            )
            cursorY += metaH + 6

            let appUsageSummary = project.formattedAppUsageSummary(isChinese: isChinese, includePrefix: true)
            if !appUsageSummary.isEmpty {
                let appFont = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
                let appH = ceil(measureTextHeight(appUsageSummary, width: usableHeaderW, font: appFont))
                let appRect = cgRect(topLeftX: marginX, topLeftY: cursorY, width: usableHeaderW, height: appH + 4, pageHeight: pageHeight)
                drawText(
                    appUsageSummary,
                    in: ctx,
                    rect: appRect,
                    pageHeight: pageHeight,
                    font: appFont,
                    color: pureBlack,
                    lineBreakMode: .byWordWrapping
                )
                cursorY += appH + 5
            }

            if project.hasInputStats {
                let statsText = project.formattedInputStats(isChinese: isChinese, includePrefix: true)
                let statsFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
                let statsH = ceil(measureTextHeight(statsText, width: usableHeaderW, font: statsFont))
                let statsRect = cgRect(topLeftX: marginX, topLeftY: cursorY, width: usableHeaderW, height: statsH + 4, pageHeight: pageHeight)
                drawText(
                    statsText,
                    in: ctx,
                    rect: statsRect,
                    pageHeight: pageHeight,
                    font: statsFont,
                    color: pureBlack,
                    lineBreakMode: .byWordWrapping
                )
                cursorY += statsH + 6
            }

            let excludedTimestamps = project.excludedTimestamps
            let deletedTimestamps = project.deletedTimestamps.sorted()
            let effectiveTotal = max(
                project.totalCapturedCount,
                allFrames.count + excludedTimestamps.count + deletedTimestamps.count
            )
            let hasOmissions = allFrames.count < effectiveTotal || !excludedTimestamps.isEmpty || !deletedTimestamps.isEmpty
            if hasOmissions {
                cursorY += 4
                var detailParts: [String] = []
                if !excludedTimestamps.isEmpty {
                    detailParts.append(isChinese ? "未选 \(excludedTimestamps.count) 张" : "\(excludedTimestamps.count) unselected")
                }
                if !deletedTimestamps.isEmpty {
                    detailParts.append(isChinese ? "已删除 \(deletedTimestamps.count) 张" : "\(deletedTimestamps.count) deleted")
                }
                let detailSuffix = detailParts.isEmpty
                    ? ""
                    : (isChinese ? "（\(detailParts.joined(separator: "，"))）" : " (\(detailParts.joined(separator: ", ")))")
                let auditSummaryText = isChinese
                    ? "完整性说明：已选 \(allFrames.count) / \(effectiveTotal) 张\(detailSuffix)"
                    : "Selection Audit: Selected \(allFrames.count) / \(effectiveTotal)\(detailSuffix)"
                let auditSummaryFont = NSFont.systemFont(ofSize: 10.5, weight: .bold)
                let auditSummaryH = ceil(measureTextHeight(auditSummaryText, width: usableHeaderW, font: auditSummaryFont))
                let auditSummaryRect = cgRect(topLeftX: marginX, topLeftY: cursorY, width: usableHeaderW, height: auditSummaryH + 4, pageHeight: pageHeight)
                drawText(
                    auditSummaryText,
                    in: ctx,
                    rect: auditSummaryRect,
                    pageHeight: pageHeight,
                    font: auditSummaryFont,
                    color: pureBlack,
                    lineBreakMode: .byWordWrapping
                )
                cursorY += auditSummaryH + 3

                let anchorDay = dayOnlyFmt.string(from: startDate)
                let exactFmt = DateFormatter()
                exactFmt.locale = Locale(identifier: "en_US_POSIX")
                exactFmt.dateFormat = "HH:mm:ss"
                let crossDayFmt = DateFormatter()
                crossDayFmt.locale = Locale(identifier: "en_US_POSIX")
                crossDayFmt.dateFormat = "MM-dd HH:mm"

                func formatTimestampList(_ dates: [Date]) -> String {
                    let separator = isChinese ? "、" : ", "
                    let formatted = dates.prefix(24).map { dt in
                        dayOnlyFmt.string(from: dt) == anchorDay
                            ? exactFmt.string(from: dt)
                            : crossDayFmt.string(from: dt)
                    }.joined(separator: separator)
                    if dates.count > 24 {
                        let extra = dates.count - 24
                        return formatted + (isChinese ? " 等共 \(dates.count) 处" : " (+\(extra) more)")
                    }
                    return formatted
                }

                let stampFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)
                if !excludedTimestamps.isEmpty {
                    let line = (isChinese ? "未选时间点：" : "Unselected times: ") + formatTimestampList(excludedTimestamps)
                    let h = ceil(measureTextHeight(line, width: usableHeaderW, font: stampFont))
                    let rect = cgRect(topLeftX: marginX, topLeftY: cursorY, width: usableHeaderW, height: h + 4, pageHeight: pageHeight)
                    drawText(line, in: ctx, rect: rect, pageHeight: pageHeight, font: stampFont, color: pureBlack, lineBreakMode: .byWordWrapping)
                    cursorY += h + 2
                }
                if !deletedTimestamps.isEmpty {
                    let line = (isChinese ? "已删除时间点：" : "Deleted times: ") + formatTimestampList(deletedTimestamps)
                    let h = ceil(measureTextHeight(line, width: usableHeaderW, font: stampFont))
                    let rect = cgRect(topLeftX: marginX, topLeftY: cursorY, width: usableHeaderW, height: h + 4, pageHeight: pageHeight)
                    drawText(line, in: ctx, rect: rect, pageHeight: pageHeight, font: stampFont, color: pureBlack, lineBreakMode: .byWordWrapping)
                    cursorY += h + 2
                }
                cursorY += 8
            }
            gridTop = cursorY + 6
        }

        let colGap: CGFloat = 12
        let rowGap: CGFloat = 12
        let cols = layout.columns
        let rows = layout.rows
        let usableW = pageWidth - marginX * 2 - colGap * CGFloat(cols - 1)
        let usableH = pageHeight - gridTop - footerH - rowGap * CGFloat(rows - 1)
        let cellW = usableW / CGFloat(cols)
        let cellH = usableH / CGFloat(rows)

        for (offset, frame) in pageFrames.enumerated() {
            let col = offset % cols
            let row = offset / cols
            let cellTopX = marginX + CGFloat(col) * (cellW + colGap)
            let cellTopY = gridTop + CGFloat(row) * (cellH + rowGap)

            let noteText = frame.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let captionH: CGFloat = noteText.isEmpty ? 16 : 30
            let maxImageH = max(30, cellH - captionH - 4)

            var drawX = cellTopX
            var drawnW = cellW
            var drawnH = maxImageH
            if let image = loadStoryboardCGImage(at: storage.frameURL(projectID: project.id, fileName: frame.fileName)) {
                let scale = min(cellW / CGFloat(image.width), maxImageH / CGFloat(image.height))
                drawnW = CGFloat(image.width) * scale
                drawnH = CGFloat(image.height) * scale
                drawX = cellTopX + (cellW - drawnW) / 2.0
                let imageRect = cgRect(
                    topLeftX: drawX,
                    topLeftY: cellTopY,
                    width: drawnW,
                    height: drawnH,
                    pageHeight: pageHeight
                )
                ctx.draw(image, in: imageRect)
            }

            let indexLabel = "#\(startNumber + offset)"
            let timeLabel = dateFormatter.string(from: frame.capturedAt)
            let captionRect = cgRect(
                topLeftX: drawX,
                topLeftY: cellTopY + drawnH + 3,
                width: drawnW,
                height: captionH,
                pageHeight: pageHeight
            )
            let captionFontSize: CGFloat = layout == .grid3x3 ? 8.0 : 9.0
            let captionLine = noteText.isEmpty ? "\(indexLabel) · \(timeLabel)" : "\(indexLabel) · \(timeLabel)\n\(noteText)"
            drawText(
                captionLine,
                in: ctx,
                rect: captionRect,
                pageHeight: pageHeight,
                font: .systemFont(ofSize: captionFontSize, weight: .regular),
                color: pureBlack
            )
        }

        // Centered pure black page number at bottom center.
        let pageLabel = pageCount > 1 ? "\(pageIndex + 1) / \(pageCount)" : "1"
        let footerRect = cgRect(
            topLeftX: marginX,
            topLeftY: pageHeight - 20,
            width: pageWidth - marginX * 2,
            height: 14,
            pageHeight: pageHeight
        )
        drawText(
            pageLabel,
            in: ctx,
            rect: footerRect,
            pageHeight: pageHeight,
            font: .systemFont(ofSize: 9.5, weight: .regular),
            color: pureBlack,
            alignment: .center
        )
    }

    nonisolated private static func measureTextHeight(
        _ string: String,
        width: CGFloat,
        font: NSFont
    ) -> CGFloat {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .paragraphStyle: paragraph
        ]
        let rect = NSAttributedString(string: string, attributes: attributes).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        return max(font.pointSize + 2, ceil(rect.height))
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
        pageHeight: CGFloat,
        font: NSFont,
        color: NSColor,
        alignment: NSTextAlignment = .left,
        lineBreakMode: NSLineBreakMode = .byTruncatingTail
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = lineBreakMode
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
        // Flip text drawing space so wrapped multi-line blocks lay out top-to-bottom cleanly matching boundingRect.
        ctx.saveGState()
        ctx.translateBy(x: 0, y: pageHeight)
        ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let flippedRect = CGRect(
            x: rect.minX,
            y: pageHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
        let options: NSString.DrawingOptions = lineBreakMode == .byWordWrapping
            ? [.usesLineFragmentOrigin, .usesFontLeading]
            : [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        NSAttributedString(string: string, attributes: attributes).draw(
            with: flippedRect,
            options: options
        )
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    nonisolated static func loadCGImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    nonisolated static func loadStoryboardCGImage(at url: URL, maxPixelSize: Int = 1600) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: false
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil)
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
