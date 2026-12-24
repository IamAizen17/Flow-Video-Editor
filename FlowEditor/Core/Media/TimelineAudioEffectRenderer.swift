import AVFoundation
import Foundation

enum TimelineAudioEffectRenderError: LocalizedError {
    case cacheDirectoryUnavailable
    case sourceRangeUnavailable
    case engineStartFailed(String)
    case renderProducedNoAudio
    case renderTimedOut
    case renderFailed

    var errorDescription: String? {
        switch self {
        case .cacheDirectoryUnavailable:
            return "The audio effect cache directory is unavailable."
        case .sourceRangeUnavailable:
            return "The selected source audio range is unavailable."
        case .engineStartFailed(let message):
            return "The audio effect engine could not start: \(message)"
        case .renderProducedNoAudio:
            return "The audio effect renderer produced no audio frames."
        case .renderTimedOut:
            return "The audio effect renderer could not advance its offline audio graph."
        case .renderFailed:
            return "The audio effect renderer reported an Audio Unit processing error."
        }
    }
}

enum TimelineAudioEffectRenderer {
    private static let engineRenderLock = NSLock()
    static func renderSegment(
        sourceURL: URL,
        segment: TimelineAudioSegment,
        frameRate: Int
    ) async throws -> URL {
        let fileManager = FileManager.default
        guard let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            throw TimelineAudioEffectRenderError.cacheDirectoryUnavailable
        }
        let directory = caches.appendingPathComponent("FlowAudioEffects", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let attributes = try? fileManager.attributesOfItem(atPath: sourceURL.path)
        let sourceSize = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let modifiedAt = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let sourceIdentity = "\(sourceURL.path)|\(sourceSize)|\(modifiedAt)"
        let sourceHash = hash(sourceIdentity)
        let sourceExtension = sourceURL.pathExtension.lowercased()
        let preservesPCM = ["caf", "wav", "aif", "aiff"].contains(sourceExtension)
        let extractedExtension = preservesPCM ? sourceExtension : "m4a"
        let extractedURL = directory.appendingPathComponent("source-\(sourceHash).\(extractedExtension)")
        let extractedIsValid = fileManager.fileExists(atPath: extractedURL.path)
            && ((try? fileManager.attributesOfItem(atPath: extractedURL.path)[.size] as? NSNumber)?.intValue ?? 0) > 0
        if !extractedIsValid {
            try? fileManager.removeItem(at: extractedURL)
            do {
                if preservesPCM {
                    try fileManager.copyItem(at: sourceURL, to: extractedURL)
                } else {
                    try await AudioExtractionService().extractAudio(from: sourceURL, to: extractedURL)
                }
            } catch {
                try? fileManager.removeItem(at: extractedURL)
                throw error
            }
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let effectData = try encoder.encode(segment.effects)
        let keyframeData = try encoder.encode(segment.volumeKeyframes)
        let timeRemapData = try encoder.encode(segment.timeRemapKeyframes)

        var renderIdentityComponents: [String] = []
        renderIdentityComponents.reserveCapacity(20)
        renderIdentityComponents.append(sourceIdentity)
        renderIdentityComponents.append(segment.id.uuidString)
        renderIdentityComponents.append(String(segment.sourceStartFrame))
        renderIdentityComponents.append(String(segment.sourceStartPhase))
        renderIdentityComponents.append(String(segment.sourceDurationFrames))
        renderIdentityComponents.append(String(segment.sourceFrameRate))
        renderIdentityComponents.append(String(segment.isReversed))
        renderIdentityComponents.append(String(segment.sourceFrameUpperBound ?? -1))
        renderIdentityComponents.append(String(data: timeRemapData, encoding: .utf8) ?? "")
        renderIdentityComponents.append(String(segment.destinationStartFrame))
        renderIdentityComponents.append(String(segment.durationFrames))
        renderIdentityComponents.append(String(segment.playbackRate))
        renderIdentityComponents.append(String(segment.volume))
        renderIdentityComponents.append(String(segment.isMuted))
        renderIdentityComponents.append(String(segment.fadeInFrames))
        renderIdentityComponents.append(String(segment.fadeOutFrames))
        renderIdentityComponents.append(String(frameRate))
        renderIdentityComponents.append("audio-effect-renderer-v4")
        renderIdentityComponents.append(String(data: effectData, encoding: .utf8) ?? "")
        renderIdentityComponents.append(String(data: keyframeData, encoding: .utf8) ?? "")
        let renderIdentity = renderIdentityComponents.joined(separator: "|")

        let outputURL = directory.appendingPathComponent("processed-\(hash(renderIdentity)).caf")
        let normalizedFrameRate = TimelineTimebase.normalizedFrameRate(frameRate)
        let expectedOutputFrames: Int
        if segment.isReversed || !segment.timeRemapKeyframes.isEmpty {
            let frameCount = Double(max(segment.durationFrames, 1)) / Double(normalizedFrameRate) * 48_000
            guard frameCount.isFinite, frameCount >= 1, frameCount < Double(Int.max - 1) else {
                throw TimelineAudioEffectRenderError.sourceRangeUnavailable
            }
            expectedOutputFrames = Int(frameCount.rounded())
        } else {
            let extractedFile = try AVAudioFile(forReading: extractedURL)
            let sourceSampleRate = extractedFile.processingFormat.sampleRate
            let sourceDurationSeconds = Double(max(segment.sourceDurationFrames, 1))
                / Double(max(segment.sourceFrameRate, 1))
            let sourceFramesValue = ceil(sourceDurationSeconds * sourceSampleRate)
            guard sourceSampleRate.isFinite, sourceSampleRate > 0,
                  sourceFramesValue.isFinite, sourceFramesValue >= 1,
                  sourceFramesValue < Double(Int64.max) else {
                throw TimelineAudioEffectRenderError.sourceRangeUnavailable
            }
            expectedOutputFrames = try Self.outputFrameCount(
                sourceFrameCount: Int64(sourceFramesValue),
                sourceSampleRate: sourceSampleRate,
                outputSampleRate: 48_000,
                playbackRate: segment.playbackRate
            )
        }
        let cachedOutputFrames = (try? AVAudioFile(forReading: outputURL).length) ?? 0
        if cachedOutputFrames == Int64(expectedOutputFrames) {
            return outputURL
        }
        try? fileManager.removeItem(at: outputURL)

        do {
            let renderInputURL: URL
            let renderSegment: TimelineAudioSegment
            if segment.isReversed || !segment.timeRemapKeyframes.isEmpty {
                let mappedURL = directory.appendingPathComponent("mapped-\(hash(renderIdentity)).caf")
                let expectedMappedFrames = expectedOutputFrames
                let cachedMappedFrames = (try? AVAudioFile(forReading: mappedURL).length) ?? 0
                if cachedMappedFrames != Int64(expectedMappedFrames) {
                    try? fileManager.removeItem(at: mappedURL)
                    let mapTask = Task.detached(priority: .utility) {
                        try Self.renderMappedSource(
                            extractedURL: extractedURL,
                            outputURL: mappedURL,
                            segment: segment,
                            rootFrameRate: TimelineTimebase.normalizedFrameRate(frameRate)
                        )
                    }
                    do {
                        try await withTaskCancellationHandler {
                            try await mapTask.value
                        } onCancel: {
                            mapTask.cancel()
                        }
                    } catch {
                        try? fileManager.removeItem(at: mappedURL)
                        throw error
                    }
                }
                renderInputURL = mappedURL
                let outputFrames = expectedMappedFrames
                renderSegment = TimelineAudioSegment(
                    id: segment.id,
                    layerID: segment.layerID,
                    mediaID: segment.mediaID,
                    trackIndex: segment.trackIndex,
                    sourceStartFrame: 0,
                    sourceStartPhase: 0,
                    destinationStartFrame: segment.destinationStartFrame,
                    durationFrames: segment.durationFrames,
                    sourceDurationFrames: outputFrames,
                    sourceFrameRate: 48_000,
                    isReversed: false,
                    timeRemapKeyframes: [],
                    playbackRate: 1,
                    volume: segment.volume,
                    isMuted: segment.isMuted,
                    fadeInFrames: segment.fadeInFrames,
                    fadeOutFrames: segment.fadeOutFrames,
                    volumeKeyframes: segment.volumeKeyframes,
                    effects: segment.effects
                )
            } else {
                renderInputURL = extractedURL
                renderSegment = segment
            }
            let renderTask = Task.detached(priority: .utility) {
                try Self.render(
                    extractedURL: renderInputURL,
                    outputURL: outputURL,
                    segment: renderSegment,
                    frameRate: TimelineTimebase.normalizedFrameRate(frameRate)
                )
            }
            try await withTaskCancellationHandler {
                try await renderTask.value
            } onCancel: {
                renderTask.cancel()
            }
        } catch {
            try? fileManager.removeItem(at: outputURL)
            throw error
        }
        return outputURL
    }

    static func outputFrameCount(
        sourceFrameCount: Int64,
        sourceSampleRate: Double,
        outputSampleRate: Double,
        playbackRate: Double
    ) throws -> Int {
        guard sourceFrameCount > 0, sourceSampleRate.isFinite, sourceSampleRate > 0,
              outputSampleRate.isFinite, outputSampleRate > 0,
              playbackRate.isFinite, playbackRate > 0 else {
            throw TimelineAudioEffectRenderError.sourceRangeUnavailable
        }
        let outputCount = ceil(Double(sourceFrameCount) * outputSampleRate / sourceSampleRate / playbackRate)
        guard outputCount.isFinite, outputCount >= 1, outputCount < Double(Int.max) else {
            throw TimelineAudioEffectRenderError.sourceRangeUnavailable
        }
        return Int(outputCount)
    }

    static func renderMappedSource(
        extractedURL: URL,
        outputURL: URL,
        segment: TimelineAudioSegment,
        rootFrameRate: Int
    ) throws {
        let sourceFile = try AVAudioFile(
            forReading: extractedURL,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        let inputFormat = sourceFile.processingFormat
        guard sourceFile.length > 0,
              inputFormat.sampleRate.isFinite,
              inputFormat.sampleRate > 0 else {
            throw TimelineAudioEffectRenderError.sourceRangeUnavailable
        }
        let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            channels: 2,
            interleaved: false
        )!
        let fps = Double(TimelineTimebase.normalizedFrameRate(rootFrameRate))
        let sourceFPS = Double(TimelineTimebase.normalizedFrameRate(segment.sourceFrameRate))
        let outputCountValue = Double(max(segment.durationFrames, 1)) / fps * outputFormat.sampleRate
        guard outputCountValue.isFinite, outputCountValue >= 1,
              outputCountValue < Double(Int.max - 1) else {
            throw TimelineAudioEffectRenderError.sourceRangeUnavailable
        }
        let outputCount = Int(outputCountValue.rounded())
        let remapEvaluator = segment.timeRemapKeyframes.isEmpty ? nil : TimelineGraphEngine.makeEvaluator(
            keyframes: segment.timeRemapKeyframes,
            property: "timeRemap",
            fallback: [Double(segment.sourceStartFrame)]
        )
        let remapSubdivisionsPerFrame = 4
        let remappedSourceFrames: [Double]? = try {
            guard let remapEvaluator else { return nil }
            let (subdivisionCount, overflow) = max(segment.durationFrames, 1)
                .multipliedReportingOverflow(by: remapSubdivisionsPerFrame)
            guard !overflow, subdivisionCount <= 1_000_000 else {
                throw TimelineAudioEffectRenderError.sourceRangeUnavailable
            }
            return try (0...subdivisionCount).map { subdivision in
                if subdivision.isMultiple(of: 16_384) { try Task.checkCancellation() }
                let rootFrame = Double(segment.destinationStartFrame)
                    + Double(subdivision) / Double(remapSubdivisionsPerFrame)
                return remapEvaluator.value(at: rootFrame).first ?? .nan
            }
        }()

        func sourceSamplePosition(_ outputSample: Int) -> Double? {
            let sourceFrame: Double
            if let remappedSourceFrames {
                let frameOffset = Double(outputSample) * fps / outputFormat.sampleRate
                let subdivisionPosition = frameOffset * Double(remapSubdivisionsPerFrame)
                let lowerIndex = min(max(Int(floor(subdivisionPosition)), 0), remappedSourceFrames.count - 1)
                let upperIndex = min(lowerIndex + 1, remappedSourceFrames.count - 1)
                let lowerValue = remappedSourceFrames[lowerIndex]
                let upperValue = remappedSourceFrames[upperIndex]
                guard lowerValue.isFinite, upperValue.isFinite else { return nil }
                let fraction = subdivisionPosition - Double(lowerIndex)
                let remappedFrame = lowerValue + (upperValue - lowerValue) * fraction
                guard remappedFrame.isFinite, remappedFrame >= 0 else { return nil }
                if let sourceFrameUpperBound = segment.sourceFrameUpperBound {
                    guard sourceFrameUpperBound > 0,
                          remappedFrame < Double(sourceFrameUpperBound) else { return nil }
                }
                sourceFrame = remappedFrame
            } else {
                let elapsedSeconds = Double(outputSample) / outputFormat.sampleRate
                let direction = segment.isReversed ? -1.0 : 1.0
                sourceFrame = Double(segment.sourceStartFrame) + segment.sourceStartPhase
                    + direction * elapsedSeconds * segment.playbackRate * sourceFPS
            }
            let position = sourceFrame / sourceFPS * inputFormat.sampleRate
            guard position.isFinite, position >= 0, position < Double(sourceFile.length) else { return nil }
            return position
        }

        try? FileManager.default.removeItem(at: outputURL)
        let outputFile = try AVAudioFile(
            forWriting: outputURL,
            settings: outputFormat.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        let inputChannels = Int(inputFormat.channelCount)
        var written = 0
        while written < outputCount {
            try Task.checkCancellation()
            let count = min(2_048, outputCount - written)
            guard let buffer = AVAudioPCMBuffer(
                pcmFormat: outputFormat,
                frameCapacity: AVAudioFrameCount(count)
            ), let outputChannels = buffer.floatChannelData else {
                throw TimelineAudioEffectRenderError.renderProducedNoAudio
            }
            buffer.frameLength = AVAudioFrameCount(count)

            var positions = Array(repeating: Double.nan, count: count)
            var minimumSourceSample = Double.greatestFiniteMagnitude
            var maximumSourceSample = 0.0
            for frame in 0..<count {
                guard let position = sourceSamplePosition(written + frame) else { continue }
                positions[frame] = position
                minimumSourceSample = min(minimumSourceSample, position)
                maximumSourceSample = max(maximumSourceSample, position)
            }

            if !minimumSourceSample.isFinite {
                for frame in 0..<count {
                    outputChannels[0][frame] = 0
                    outputChannels[1][frame] = 0
                }
                try outputFile.write(from: buffer)
                written += count
                continue
            }

            let lowerFrame = max(Int64(floor(minimumSourceSample)), 0)
            let upperFrame = min(Int64(ceil(maximumSourceSample)) + 2, sourceFile.length)
            let sourceCount = upperFrame - lowerFrame
            guard sourceCount > 0, sourceCount <= 4_000_000,
                  let sourceBuffer = AVAudioPCMBuffer(
                    pcmFormat: inputFormat,
                    frameCapacity: AVAudioFrameCount(sourceCount)
                  ) else {
                throw TimelineAudioEffectRenderError.sourceRangeUnavailable
            }
            sourceFile.framePosition = AVAudioFramePosition(lowerFrame)
            try sourceFile.read(into: sourceBuffer, frameCount: AVAudioFrameCount(sourceCount))
            guard sourceBuffer.frameLength > 0,
                  let sourceChannels = sourceBuffer.floatChannelData else {
                throw TimelineAudioEffectRenderError.sourceRangeUnavailable
            }

            for frame in 0..<count {
                let position = positions[frame]
                guard position.isFinite else {
                    outputChannels[0][frame] = 0
                    outputChannels[1][frame] = 0
                    continue
                }
                if remappedSourceFrames != nil {
                    let sampleIndex = written + frame
                    let adjacentSampleIndex = sampleIndex + 1 < outputCount
                        ? sampleIndex + 1
                        : max(sampleIndex - 1, 0)
                    if let adjacentPosition = sourceSamplePosition(adjacentSampleIndex),
                       abs(adjacentPosition - position) < 1e-9 {
                        outputChannels[0][frame] = 0
                        outputChannels[1][frame] = 0
                        continue
                    }
                }
                let relative = position - Double(lowerFrame)
                let first = Int(floor(relative))
                let second = min(first + 1, Int(sourceBuffer.frameLength) - 1)
                guard first >= 0, first < Int(sourceBuffer.frameLength) else {
                    outputChannels[0][frame] = 0
                    outputChannels[1][frame] = 0
                    continue
                }
                let fraction = Float(relative - Double(first))
                let rightChannel = min(inputChannels - 1, 1)
                let leftFirst = sourceChannels[0][first]
                let leftSecond = sourceChannels[0][second]
                let rightFirst = sourceChannels[rightChannel][first]
                let rightSecond = sourceChannels[rightChannel][second]
                outputChannels[0][frame] = leftFirst + (leftSecond - leftFirst) * fraction
                outputChannels[1][frame] = rightFirst + (rightSecond - rightFirst) * fraction
            }
            try outputFile.write(from: buffer)
            written += count
        }
        guard outputFile.length == Int64(outputCount) else {
            try? FileManager.default.removeItem(at: outputURL)
            throw TimelineAudioEffectRenderError.renderFailed
        }
    }

    private static func render(
        extractedURL: URL,
        outputURL: URL,
        segment: TimelineAudioSegment,
        frameRate: Int
    ) throws {
        engineRenderLock.lock()
        defer { engineRenderLock.unlock() }

        let sourceFile = try AVAudioFile(forReading: extractedURL)
        let inputFormat = sourceFile.processingFormat
        let sampleRate = inputFormat.sampleRate
        guard sampleRate.isFinite, sampleRate > 0, sourceFile.length > 0 else {
            throw TimelineAudioEffectRenderError.sourceRangeUnavailable
        }

        let startSeconds = (
            Double(max(segment.sourceStartFrame, 0)) + segment.sourceStartPhase
        ) / Double(max(segment.sourceFrameRate, 1))
        let durationSeconds = Double(max(segment.sourceDurationFrames, 0)) / Double(max(segment.sourceFrameRate, 1))
        let startFrame = AVAudioFramePosition((startSeconds * sampleRate).rounded())
        let requestedFrames = AVAudioFrameCount(max(Int((durationSeconds * sampleRate).rounded()), 0))
        guard startFrame >= 0, startFrame < sourceFile.length, requestedFrames > 0 else {
            throw TimelineAudioEffectRenderError.sourceRangeUnavailable
        }

        let availableFrames = AVAudioFrameCount(min(Int64(requestedFrames), sourceFile.length - startFrame))
        guard availableFrames > 0 else {
            throw TimelineAudioEffectRenderError.sourceRangeUnavailable
        }
        sourceFile.framePosition = startFrame

        let inputBuffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: availableFrames)!
        try sourceFile.read(into: inputBuffer, frameCount: availableFrames)
        guard inputBuffer.frameLength > 0 else {
            throw TimelineAudioEffectRenderError.sourceRangeUnavailable
        }

        let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            channels: 2,
            interleaved: false
        )!
        let outputFrameCount = try Self.outputFrameCount(
            sourceFrameCount: Int64(inputBuffer.frameLength),
            sourceSampleRate: sampleRate,
            outputSampleRate: outputFormat.sampleRate,
            playbackRate: segment.playbackRate
        )
        let engineInputBuffer = try Self.makeEngineInputBuffer(
            inputBuffer,
            sourceSampleRate: sampleRate,
            outputFormat: outputFormat,
            outputFrameCount: outputFrameCount,
            playbackRate: segment.playbackRate
        )

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)

        let effects = segment.effects.filter(\.isEnabled)
        let attachedEffects = TimelineAudioEffectGraph.connectLayer(
            source: player,
            effects: effects,
            engine: engine,
            format: outputFormat
        )
        defer {
            player.stop()
            engine.stop()
            attachedEffects.forEach(engine.detach)
        }
        player.scheduleBuffer(engineInputBuffer, at: nil, options: [])

        let outputURL = outputURL
        try? FileManager.default.removeItem(at: outputURL)
        let outputFile = try AVAudioFile(
            forWriting: outputURL,
            settings: outputFormat.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )

        let maximumFramesPerBuffer = 4_096
        do {
            try engine.enableManualRenderingMode(
                .offline,
                format: outputFormat,
                maximumFrameCount: AVAudioFrameCount(maximumFramesPerBuffer)
            )
        } catch {
            throw TimelineAudioEffectRenderError.engineStartFailed(error.localizedDescription)
        }

        guard let converter = AVAudioConverter(from: engine.mainMixerNode.outputFormat(forBus: 0), to: outputFormat) else {
            throw TimelineAudioEffectRenderError.renderFailed
        }
        var renderedFrames = 0
        let expectedFrameCount = outputFrameCount
        engine.prepare()
        do {
            try engine.start()
        } catch {
            throw TimelineAudioEffectRenderError.engineStartFailed(error.localizedDescription)
        }
        player.play()

        let canRenderDirectly = converter.inputFormat.commonFormat == outputFormat.commonFormat
            && converter.inputFormat.channelCount == outputFormat.channelCount
            && abs(converter.inputFormat.sampleRate - outputFormat.sampleRate) < 0.5
            && converter.inputFormat.isInterleaved == outputFormat.isInterleaved
        var consecutiveUnavailableFrames = 0
        while renderedFrames < expectedFrameCount {
            try Task.checkCancellation()
            let remaining = expectedFrameCount - renderedFrames
            let requestedCount = min(maximumFramesPerBuffer, remaining)
            guard let outputBuffer = AVAudioPCMBuffer(
                pcmFormat: outputFormat,
                frameCapacity: AVAudioFrameCount(requestedCount)
            ) else {
                throw TimelineAudioEffectRenderError.renderProducedNoAudio
            }

            if canRenderDirectly {
                let renderStatus = try engine.renderOffline(
                    AVAudioFrameCount(requestedCount),
                    to: outputBuffer
                )
                if renderStatus == .cannotDoInCurrentContext {
                    consecutiveUnavailableFrames += 1
                    guard consecutiveUnavailableFrames <= 64 else {
                        throw TimelineAudioEffectRenderError.renderTimedOut
                    }
                    Thread.sleep(forTimeInterval: 0.001)
                    continue
                }
                consecutiveUnavailableFrames = 0
                if renderStatus == .insufficientDataFromInputNode && outputBuffer.frameLength == 0 {
                    break
                }
                if renderStatus == .error {
                    throw TimelineAudioEffectRenderError.renderFailed
                }
            } else {
                guard let sourceBuffer = AVAudioPCMBuffer(
                    pcmFormat: converter.inputFormat,
                    frameCapacity: AVAudioFrameCount(requestedCount)
                ) else {
                    throw TimelineAudioEffectRenderError.renderProducedNoAudio
                }
                var conversionError: NSError?
                var offlineRenderError: Error?
                let status = converter.convert(to: outputBuffer, error: &conversionError) { _, inputStatus in
                    do {
                        let renderStatus = try engine.renderOffline(
                            AVAudioFrameCount(requestedCount),
                            to: sourceBuffer
                        )
                        if renderStatus == .cannotDoInCurrentContext {
                            inputStatus.pointee = .noDataNow
                            return nil
                        }
                        if renderStatus == .error {
                            offlineRenderError = TimelineAudioEffectRenderError.renderFailed
                            inputStatus.pointee = .noDataNow
                            return nil
                        }
                        if renderStatus == .insufficientDataFromInputNode && sourceBuffer.frameLength == 0 {
                            inputStatus.pointee = .endOfStream
                            return nil
                        }
                        inputStatus.pointee = .haveData
                        return sourceBuffer
                    } catch {
                        offlineRenderError = error
                        inputStatus.pointee = .noDataNow
                        return nil
                    }
                }
                if let offlineRenderError { throw offlineRenderError }
                if let conversionError { throw conversionError }
                if status == .error { throw TimelineAudioEffectRenderError.renderFailed }
                if outputBuffer.frameLength == 0 {
                    if status == .endOfStream { break }
                    throw TimelineAudioEffectRenderError.renderTimedOut
                }
            }

            guard outputBuffer.frameLength > 0 else { break }
            Self.applyAutomation(
                to: outputBuffer,
                firstOutputSample: renderedFrames,
                segment: segment,
                frameRate: frameRate,
                sampleRate: outputFormat.sampleRate
            )
            try outputFile.write(from: outputBuffer)
            renderedFrames += Int(outputBuffer.frameLength)
        }
        guard outputFile.length > 0 else {
            throw TimelineAudioEffectRenderError.renderProducedNoAudio
        }
        var missingFrames = Int64(expectedFrameCount) - outputFile.length
        while missingFrames > 0 {
            let frameCount = Int(min(missingFrames, 2_048))
            guard let silenceBuffer = AVAudioPCMBuffer(
                pcmFormat: outputFormat,
                frameCapacity: AVAudioFrameCount(frameCount)
            ), let channels = silenceBuffer.floatChannelData else {
                try? FileManager.default.removeItem(at: outputURL)
                throw TimelineAudioEffectRenderError.renderProducedNoAudio
            }
            silenceBuffer.frameLength = AVAudioFrameCount(frameCount)
            for channel in 0..<Int(outputFormat.channelCount) {
                for frame in 0..<frameCount {
                    channels[channel][frame] = 0
                }
            }
            try outputFile.write(from: silenceBuffer)
            missingFrames -= Int64(frameCount)
        }
        guard outputFile.length == Int64(outputFrameCount) else {
            try? FileManager.default.removeItem(at: outputURL)
            throw TimelineAudioEffectRenderError.renderFailed
        }
    }

    private static func makeEngineInputBuffer(
        _ source: AVAudioPCMBuffer,
        sourceSampleRate: Double,
        outputFormat: AVAudioFormat,
        outputFrameCount: Int,
        playbackRate: Double
    ) throws -> AVAudioPCMBuffer {
        guard sourceSampleRate.isFinite, sourceSampleRate > 0,
              playbackRate.isFinite, playbackRate > 0,
              outputFrameCount > 0,
              source.frameLength > 0,
              source.format.channelCount > 0,
              let sourceChannels = source.floatChannelData else {
            throw TimelineAudioEffectRenderError.sourceRangeUnavailable
        }
        guard let output = AVAudioPCMBuffer(
            pcmFormat: outputFormat,
            frameCapacity: AVAudioFrameCount(outputFrameCount)
        ), let outputChannels = output.floatChannelData else {
            throw TimelineAudioEffectRenderError.renderProducedNoAudio
        }
        let sourceChannelCount = Int(source.format.channelCount)
        let sourceFrameCount = Int(source.frameLength)
        output.frameLength = AVAudioFrameCount(outputFrameCount)

        for frame in 0..<outputFrameCount {
            let position = min(
                max(Double(frame) * sourceSampleRate * playbackRate / outputFormat.sampleRate, 0),
                Double(sourceFrameCount - 1)
            )
            let first = Int(floor(position))
            let second = min(first + 1, sourceFrameCount - 1)
            let fraction = Float(position - Double(first))
            for channel in 0..<Int(outputFormat.channelCount) {
                let sourceChannel = min(channel, sourceChannelCount - 1)
                let firstSample = sourceChannels[sourceChannel][first]
                let secondSample = sourceChannels[sourceChannel][second]
                outputChannels[channel][frame] = firstSample + (secondSample - firstSample) * fraction
            }
        }
        return output
    }

    private static func applyAutomation(
        to buffer: AVAudioPCMBuffer,
        firstOutputSample: Int,
        segment: TimelineAudioSegment,
        frameRate: Int,
        sampleRate: Double
    ) {
        guard let channels = buffer.floatChannelData else { return }
        let channelCount = Int(buffer.format.channelCount)
        let frameCount = Int(buffer.frameLength)
        let startFrame = Double(segment.destinationStartFrame)
        let endFrame = startFrame + Double(max(segment.durationFrames, 1))
        let fadeInFrames = Double(max(segment.fadeInFrames, 0))
        let fadeOutFrames = Double(max(segment.fadeOutFrames, 0))
        let automation = TimelineGraphEngine.makeEvaluator(
            keyframes: segment.volumeKeyframes,
            property: "audioVolume",
            fallback: [segment.volume]
        )
        for sample in 0..<frameCount {
            let compositionFrame = startFrame + Double(firstOutputSample + sample) * Double(frameRate) / sampleRate
            let evaluated = automation.value(at: compositionFrame).first ?? segment.volume
            let animated = evaluated.isFinite ? evaluated : segment.volume
            let fadeIn = fadeInFrames > 0 ? min(max((compositionFrame - startFrame) / fadeInFrames, 0), 1) : 1
            let fadeOut = fadeOutFrames > 0 ? min(max((endFrame - compositionFrame) / fadeOutFrames, 0), 1) : 1
            let rawGain = segment.isMuted ? 0 : animated * fadeIn * fadeOut
            let gain = Float(rawGain.isFinite ? min(max(rawGain, 0), 4) : 0)
            for channel in 0..<channelCount { channels[channel][sample] *= gain }
        }
    }

    private static func hash(_ value: String) -> String {
        var result: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 {
            result ^= UInt64(byte)
            result = result &* 1_099_511_628_211
        }
        return String(result, radix: 16)
    }
}
