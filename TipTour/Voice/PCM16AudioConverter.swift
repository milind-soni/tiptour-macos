//
//  PCM16AudioConverter.swift
//  TipTour
//
//  Converts AVAudioPCMBuffers (whatever the mic produces) into PCM16 mono
//  Data at a target sample rate. Used by LiveVoiceSession to feed the
//  voice provider at 16 or 24 kHz.
//

import AVFoundation
import Foundation

nonisolated final class BuddyPCM16AudioConverter {
    private let targetAudioFormat: AVAudioFormat
    private var monoFloatInputFormat: AVAudioFormat?
    private var audioConverter: AVAudioConverter?
    private var currentMonoInputSampleRate: Double?
    private var conversionFailureCount = 0

    init(targetSampleRate: Double) {
        self.targetAudioFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: targetSampleRate,
            channels: 1,
            interleaved: true
        )!
    }

    func convertToPCM16Data(from audioBuffer: AVAudioPCMBuffer) -> Data? {
        guard let monoFloatBuffer = makeMonoFloatBuffer(from: audioBuffer) else {
            logConversionFailure("could not downmix \(audioBuffer.format)")
            return nil
        }

        let inputSampleRate = monoFloatBuffer.format.sampleRate
        if currentMonoInputSampleRate != inputSampleRate {
            audioConverter = AVAudioConverter(from: monoFloatBuffer.format, to: targetAudioFormat)
            currentMonoInputSampleRate = inputSampleRate
        }

        guard let audioConverter else {
            logConversionFailure("could not create converter from \(monoFloatBuffer.format) to \(targetAudioFormat)")
            return nil
        }

        let sampleRateRatio = targetAudioFormat.sampleRate / monoFloatBuffer.format.sampleRate
        let outputFrameCapacity = AVAudioFrameCount(
            (Double(monoFloatBuffer.frameLength) * sampleRateRatio).rounded(.up) + 32
        )

        guard let outputBuffer = AVAudioPCMBuffer(
            pcmFormat: targetAudioFormat,
            frameCapacity: outputFrameCapacity
        ) else {
            logConversionFailure("could not allocate output buffer")
            return nil
        }

        // Core Audio may ask for less than an entire tap buffer. Keep the remainder
        // for the next pull or the end of every large microphone buffer is lost.
        var nextFrame: AVAudioFrameCount = 0
        var conversionError: NSError?
        let conversionStatus = audioConverter.convert(to: outputBuffer, error: &conversionError) { requestedFrames, outStatus in
            let remainingFrames = monoFloatBuffer.frameLength - nextFrame
            guard remainingFrames > 0, requestedFrames > 0 else {
                outStatus.pointee = .noDataNow
                return nil
            }
            let frameCount = min(remainingFrames, requestedFrames)
            defer { nextFrame += frameCount }
            outStatus.pointee = .haveData
            if frameCount == monoFloatBuffer.frameLength { return monoFloatBuffer }
            guard let portion = AVAudioPCMBuffer(pcmFormat: monoFloatBuffer.format, frameCapacity: frameCount),
                  let destination = portion.floatChannelData?[0], let source = monoFloatBuffer.floatChannelData?[0] else {
                outStatus.pointee = .noDataNow
                return nil
            }
            portion.frameLength = frameCount
            destination.update(from: source.advanced(by: Int(nextFrame)), count: Int(frameCount))
            return portion
        }

        guard conversionStatus != .error else {
            logConversionFailure(conversionError?.localizedDescription ?? "converter returned error")
            return nil
        }
        guard let pcmDataPointer = outputBuffer.audioBufferList.pointee.mBuffers.mData else {
            logConversionFailure("missing output data")
            return nil
        }

        let bytesPerFrame = Int(targetAudioFormat.streamDescription.pointee.mBytesPerFrame)
        let byteCount = Int(outputBuffer.frameLength) * bytesPerFrame
        guard byteCount > 0 else {
            logConversionFailure("empty output buffer")
            return nil
        }

        return Data(bytes: pcmDataPointer, count: byteCount)
    }

    private func makeMonoFloatBuffer(from audioBuffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard audioBuffer.frameLength > 0 else { return nil }

        let inputSampleRate = audioBuffer.format.sampleRate
        guard inputSampleRate > 0 else { return nil }

        if monoFloatInputFormat?.sampleRate != inputSampleRate {
            monoFloatInputFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: inputSampleRate,
                channels: 1,
                interleaved: false
            )
        }
        guard let monoFloatInputFormat,
              let monoBuffer = AVAudioPCMBuffer(
                pcmFormat: monoFloatInputFormat,
                frameCapacity: audioBuffer.frameLength
              ),
              let monoChannel = monoBuffer.floatChannelData?[0] else {
            return nil
        }

        monoBuffer.frameLength = audioBuffer.frameLength
        let frameCount = Int(audioBuffer.frameLength)
        let channelCount = Int(audioBuffer.format.channelCount)
        guard channelCount > 0 else { return nil }

        if let floatChannels = audioBuffer.floatChannelData {
            for frameIndex in 0..<frameCount {
                var sum: Float = 0
                for channelIndex in 0..<channelCount {
                    sum += floatChannels[channelIndex][frameIndex]
                }
                monoChannel[frameIndex] = sum / Float(channelCount)
            }
            return monoBuffer
        }

        if let int16Channels = audioBuffer.int16ChannelData {
            for frameIndex in 0..<frameCount {
                var sum: Float = 0
                for channelIndex in 0..<channelCount {
                    sum += Float(int16Channels[channelIndex][frameIndex]) / Float(Int16.max)
                }
                monoChannel[frameIndex] = sum / Float(channelCount)
            }
            return monoBuffer
        }

        return nil
    }

    private func logConversionFailure(_ reason: String) {
        conversionFailureCount += 1
        if conversionFailureCount <= 3 || conversionFailureCount % 100 == 0 {
            print("[GeminiLiveAudio] mic PCM conversion failed #\(conversionFailureCount): \(reason)")
        }
    }
}
