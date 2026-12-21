import AVFoundation

// One instance per decoded stream. Runs on the serial decoder queue, before playback scheduling.
@objc(LWSpeechRepair)
nonisolated public final class SpeechRepair: NSObject {
    private static let block = 960
    private static let group = 8 * block
    private static let history = 40 * block
    private var pending = [Float]()
    private var alignment: Int?
    private var misses = 0

    // While looking for the pattern, pending is history already played. Once aligned it
    // contains only unplayed frames, so switching off must drain precisely that suffix.
    @objc(process:enabled:)
    public func process(_ input: AVAudioPCMBuffer, enabled: Bool) -> AVAudioPCMBuffer? {
        let format = input.format
        guard format.sampleRate == 48000, (1...2).contains(format.channelCount),
              !format.isInterleaved, let channels = input.floatChannelData else { return input }
        let last = Int(format.channelCount) - 1
        var output = [Float]()
        if !enabled {
            if alignment != nil { output = pending }
            pending.removeAll(keepingCapacity: true)
            alignment = nil
            misses = 0
            guard !output.isEmpty else { return input }
        }
        var passthrough = enabled && alignment == nil
        for index in 0..<Int(input.frameLength) {
            let left = channels[0][index]
            let right = channels[last][index]
            if !enabled || alignment != 0 {
                output.append(left)
                output.append(right)
            }
            if enabled {
                consume(left, right, into: &output)
                if alignment != nil { passthrough = false }
            }
        }
        if passthrough {
            return input
        }
        return makeBuffer(output, format: format)
    }

    private func makeBuffer(_ output: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard !output.isEmpty else { return nil }
        let length = AVAudioFrameCount(output.count / 2)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length),
              let data = buffer.floatChannelData else { return nil }
        buffer.frameLength = length
        for channel in 0..<Int(format.channelCount) {
            for index in 0..<Int(length) { data[channel][index] = output[index * 2 + channel] }
        }
        return buffer
    }
}

// MARK: - Timing detection

nonisolated private extension SpeechRepair {
    func consume(_ left: Float, _ right: Float, into output: inout [Float]) {
        if let skip = alignment, skip > 0 {
            alignment = skip - 1
            return
        }
        pending.append(left)
        pending.append(right)
        if alignment != nil {
            if pending.count == 2 * Self.group {
                output += repairGroup()
                pending.removeAll(keepingCapacity: true)
            }
        } else if pending.count == 2 * Self.history {
            alignment = acquire()
            if alignment == nil {
                pending.removeFirst(2 * Self.group)
            } else {
                pending.removeAll(keepingCapacity: true)
            }
        }
    }

    func repairGroup() -> [Float] {
        let scores = (0..<8).map { similarity(at: 480 + $0 * Self.block) }
        if let best = scores.indices.max(by: { scores[$0] < scores[$1] }),
           scores[best] >= 0.32, let group = reconstruct(overlap: best) {
            misses = 0
            return group
        }
        // Never shift timing without a verified repeat. Tolerate short pauses.
        misses += 1
        if misses >= 3 {
            alignment = nil
            misses = 0
        }
        return repairIsolatedSteps()
    }

    func repairIsolatedSteps() -> [Float] {
        var result = pending
        for index in 0..<8 {
            let seam = 480 + index * Self.block
            var power: Float = 0
            var jump: Float = 0
            for frame in (seam - 149)..<(seam + 150) {
                for channel in 0..<2 {
                    let pos = 2 * frame + channel
                    let step = pending[pos] - pending[pos - 2]
                    power += step * step
                    if frame == seam { jump += step * step }
                }
            }
            guard jump > 16 * power / 598 else { continue }
            for channel in 0..<2 {
                guard let patch = SpeechPrediction.bridge(pending, at: seam, channel: channel, isolated: true)
                else { continue }
                for offset in patch.indices {
                    result[2 * (seam - 12 + offset) + channel] = Float(patch[offset])
                }
            }
        }
        return result
    }

    // Find the recurring jump and center the eight-block window on the jittering repeat.
    func acquire() -> Int? {
        var votes = [Double](repeating: 0, count: Self.block)
        var steps = votes
        for block in 0..<39 {
            var power = 1e-10
            for index in votes.indices {
                let pos = 2 * (block * Self.block + index + 1)
                let step = Double(pending[pos] + pending[pos+1] - pending[pos-2] - pending[pos-1])
                steps[index] = step * step
                power += steps[index]
            }
            for index in votes.indices { votes[index] += min(0.04, steps[index] / power) }
        }
        guard let peak = votes.indices.max(by: { votes[$0] < votes[$1] }) else { return nil }
        guard votes[peak] > 0.36 else { return nil }
        let first = (peak + 1 + 480) % Self.block
        var masses = [Double](repeating: 0, count: 8)
        for index in 0..<39 {
            let score = similarity(at: first + 480 + index * Self.block)
            masses[index % 8] += max(0, score - 0.4)
        }
        let costs = (0..<8).map { start in
            (0..<8).reduce(0.0) { sum, index in
                let distance = Double(index) - 3.5
                return sum + masses[(start + index) % 8] * distance * distance
            }
        }
        guard masses.reduce(0, +) > 0.54, let shift = costs.indices.min(by: { costs[$0] < costs[$1] })
        else { return nil }
        return first + shift * Self.block
    }

    func similarity(at seam: Int) -> Double {
        var left = [Double]()
        var right = [Double]()
        for index in -448..<0 {
            let pos = (seam + index) * 2
            left.append(Double(pending[pos] + pending[pos+1]))
            right.append(Double(pending[pos+896] + pending[pos+897]))
        }
        let slopeLeft = zip(left.dropFirst(), left).map(-)
        let slopeRight = zip(right.dropFirst(), right).map(-)
        return 0.25 * match(left, right) + 0.35 * match(slopeLeft, slopeRight)
            + 0.4 * match(highPass(left), highPass(right))
    }

    func match(_ left: [Double], _ right: [Double]) -> Double {
        var dot = 0.0
        var power = 1e-10
        for index in 24..<(left.count - 24) {
            dot += left[index] * right[index]
            power += left[index] * left[index] + right[index] * right[index]
        }
        return 2 * dot / power
    }

    // Zero-phase third-order Butterworth at 1.2 kHz for repeat detection only.
    func highPass(_ input: [Double]) -> [Double] {
        var values = input
        for _ in 0..<2 {
            var previous = values[0]
            var first = 0.0
            var stateA = 0.0
            var stateB = 0.0
            for index in values.indices {
                first = 0.85449723 * (values[index] - previous) + 0.85408069 * first
                previous = values[index]
                let sample = first + stateA
                stateA = stateB - 2 * first + 1.83207671 * sample
                stateB = first - 0.85491378 * sample
                values[index] = sample
            }
            values.reverse()
        }
        return values
    }

    func reconstruct(overlap: Int) -> [Float]? {
        var output = [Float]()
        output.reserveCapacity(2 * Self.group)
        var cursor = 0
        for index in 0..<8 {
            let seam = 480 + index * Self.block
            if index == overlap {
                output += pending[(cursor * 2)..<((seam - 448) * 2)]
                for frame in 0..<448 {
                    let mix = Float(frame) / 447
                    for channel in 0..<2 {
                        let pos = 2 * (seam + frame) + channel
                        output.append(pending[pos-896] * (1-mix) + pending[pos] * mix)
                    }
                }
                cursor = seam + 448
            } else {
                guard let left = SpeechPrediction.bridge(pending, at: seam, channel: 0),
                      let right = SpeechPrediction.bridge(pending, at: seam, channel: 1) else { return nil }
                output += pending[(cursor * 2)..<((seam - 3) * 2)]
                for frame in left.indices {
                    output.append(Float(left[frame]))
                    output.append(Float(right[frame]))
                }
                cursor = seam + 3
            }
        }
        output += pending[(cursor * 2)..<(2 * Self.group)]
        return output
    }
}
