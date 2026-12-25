import Foundation
import UIKit
import Vision
import XiaoXiangTingCore

// MARK: - On-Device Apple Vision OCR Adapter for iHour Statistics Screenshots

public enum IHourVisionRecognizer {

    /// Recognizes one or more iHour statistics screenshots completely offline on a background thread,
    /// automatically tiling tall stitched screenshots and feeding normalized blocks into `IHourOCRParser`.
    public static func recognize(
        imageDataList: [Data],
        roadmap: RoadmapSeed,
        defaultStageId: String,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async -> IHourParseResult {
        let customWords = IHourOCRParser.customVisionWords(for: roadmap)
        let total = imageDataList.count
        guard total > 0 else {
            return IHourParseResult(warnings: ["未选择截图"])
        }

        return await Task.detached(priority: .userInitiated) {
            var perImageResults: [IHourParseResult] = []
            for (index, data) in imageDataList.enumerated() {
                onProgress?(index + 1, total)
                let result: IHourParseResult = autoreleasepool {
                    guard let uiImage = UIImage(data: data),
                          let upright = normalizeOrientation(uiImage) else {
                        return IHourParseResult(warnings: ["第 \(index + 1) 张图片无法读取"])
                    }
                    let blocks = extractBlocks(from: upright, customWords: customWords)
                    return IHourOCRParser.parse(
                        blocks: blocks,
                        roadmap: roadmap,
                        defaultStageId: defaultStageId
                    )
                }
                perImageResults.append(result)
            }
            return IHourOCRParser.mergeResults(perImageResults)
        }.value
    }

    // MARK: - Core Vision Execution with Automatic Long-Image Tiling

    private static func extractBlocks(from cgImage: CGImage, customWords: [String]) -> [OCRTextBlock] {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return [] }

        let aspectRatio = Double(height) / Double(width)
        if aspectRatio <= 2.5 {
            return runVision(on: cgImage, tileTopPixel: 0, tileHeight: height, fullHeight: height, customWords: customWords)
        }

        // Tall stitched screenshot: slice into overlapping vertical bands (~2000px each, 12% overlap)
        // so Apple Vision never downsamples text into illegibility.
        let tileHeight = min(height, max(1600, Int(Double(width) * 1.8)))
        let overlap = max(160, Int(Double(tileHeight) * 0.12))
        let step = max(400, tileHeight - overlap)

        var allBlocks: [OCRTextBlock] = []
        var y = 0
        while y < height {
            let currentH = min(tileHeight, height - y)
            autoreleasepool {
                let cropRect = CGRect(x: 0, y: y, width: width, height: currentH)
                if let cropped = cgImage.cropping(to: cropRect) {
                    let tileBlocks = runVision(
                        on: cropped,
                        tileTopPixel: y,
                        tileHeight: currentH,
                        fullHeight: height,
                        customWords: customWords
                    )
                    for block in tileBlocks {
                        if !isDuplicateOverlapBlock(block, in: allBlocks) {
                            allBlocks.append(block)
                        }
                    }
                }
            }
            if y + currentH >= height { break }
            y += step
        }
        return allBlocks
    }

    private static func runVision(
        on cgImage: CGImage,
        tileTopPixel: Int,
        tileHeight: Int,
        fullHeight: Int,
        customWords: [String]
    ) -> [OCRTextBlock] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = true
        request.customWords = customWords
        request.minimumTextHeight = 0.008

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }

        guard let observations = request.results else { return [] }
        let fullH = Double(fullHeight)
        let tileH = Double(tileHeight)
        let tileTop = Double(tileTopPixel)

        var blocks: [OCRTextBlock] = []
        blocks.reserveCapacity(observations.count)

        for obs in observations {
            guard let top = obs.topCandidates(1).first else { continue }
            let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            // Vision boundingBox uses bottom-left normalized coordinates in [0, 1].
            let box = obs.boundingBox
            let localTopY = 1.0 - Double(box.origin.y) - Double(box.height)
            let globalY = (tileTop + localTopY * tileH) / fullH
            let globalH = (Double(box.height) * tileH) / fullH

            blocks.append(
                OCRTextBlock(
                    text: trimmed,
                    x: Double(box.origin.x),
                    y: max(0.0, min(1.0, globalY)),
                    width: Double(box.width),
                    height: globalH,
                    confidence: Double(top.confidence)
                )
            )
        }
        return blocks
    }

    private static func isDuplicateOverlapBlock(_ candidate: OCRTextBlock, in existing: [OCRTextBlock]) -> Bool {
        for prev in existing {
            if prev.text == candidate.text &&
                abs(prev.x - candidate.x) < 0.025 &&
                abs(prev.y - candidate.y) < 0.015 {
                return true
            }
        }
        return false
    }

    /// Ensures the CGImage pixels match upright `.up` display orientation before cropping or Vision layout analysis.
    private static func normalizeOrientation(_ image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let cg = image.cgImage {
            return cg
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        return rendered.cgImage
    }
}
