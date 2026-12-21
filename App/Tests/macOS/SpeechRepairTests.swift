import AVFoundation
import XCTest
@testable import Podlive

final class SpeechRepairTests: XCTestCase {
    func testCleanAndUnsupportedAudioPassThrough() throws {
        for rate in [44100.0, 48000.0] {
            let repair = SpeechRepair()
            let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
            let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1152))
            input.frameLength = 1152
            for index in 0..<1152 {
                input.floatChannelData![0][index] = Float(sin(Double(index) * 0.04))
                input.floatChannelData![1][index] = 0
            }
            for _ in 0..<90 {
                let output = try XCTUnwrap(repair.process(input, enabled: true))
                XCTAssertTrue(output === input)
            }
        }
    }

    func testRestoresDuplicatedSpeechWithoutDriftAcrossPacketBoundaries() throws {
        let repair = SpeechRepair()
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
        var signal = [Float]()
        var phase = 0
        for block in 0..<200 {
            for index in phase..<(phase + 960) {
                let fundamental = sin(Double(index) * 0.0237)
                let harmonic = 0.15 * sin(Double(index) * 0.31)
                signal.append(Float(fundamental * 0.4 + harmonic))
            }
            phase += block % 8 == 3 ? 512 : 1024
        }
        var result = [Float]()
        for offset in stride(from: 0, to: signal.count, by: 1152) {
            let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1152))
            let size = min(1152, signal.count - offset)
            input.frameLength = AVAudioFrameCount(size)
            for index in 0..<size {
                input.floatChannelData![0][index] = signal[offset + index]
                input.floatChannelData![1][index] = -0.5 * signal[offset + index]
            }
            if let output = repair.process(input, enabled: offset + size < signal.count) {
                for index in 0..<Int(output.frameLength) {
                    result.append(output.floatChannelData![0][index])
                    XCTAssertEqual(output.floatChannelData![1][index], -0.5 * result.last!, accuracy: 0.0001)
                }
            }
        }
        XCTAssertEqual(result.count, signal.count)
        XCTAssertLessThan(largestJump(result), largestJump(signal) * 0.5)
    }

    private func largestJump(_ values: [Float]) -> Float {
        let body = values[48000..<180000]
        return zip(body, body.dropFirst()).map { abs($1 - $0) }.max()!
    }
}
