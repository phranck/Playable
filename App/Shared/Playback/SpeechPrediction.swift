import Accelerate
import Foundation

// MARK: - Bidirectional least-squares interpolation

nonisolated enum SpeechPrediction {
    static func bridge(_ samples: [Float], at seam: Int, channel: Int, isolated: Bool = false) -> [Double]? {
        let trim = isolated ? 12 : 3
        let count = isolated ? 24 : 70
        let order = isolated ? 64 : 96
        let start = seam - trim
        let end = seam + trim
        let left = (0..<445).map { Double(samples[2 * (start - 445 + $0) + channel]) }
        let right = (0..<445).map { Double(samples[2 * (end + $0) + channel]) }
        let matrix = covariance(left, right.reversed(), order: order)
        guard matrix[0] > 1e-16 else { return Array(repeating: 0, count: count) }
        guard let coefficients = fit(matrix, order: order, regularization: isolated ? 0.001 : 0.0001) else {
            return nil
        }
        let kernel = correlation([1] + coefficients)
        var rhs = [Double](repeating: 0, count: count)
        for index in 0..<order {
            for offset in 0..<min(count, order - index) {
                let weight = kernel[index + offset + 1]
                rhs[offset] -= weight * left[left.count - 1 - index]
                rhs[count - 1 - offset] -= weight * right[index]
            }
        }
        guard var result = solve(kernel, rhs) else { return nil }
        if !isolated {
            restoreSibilance(&result, samples: samples, seam: seam, channel: channel)
        }
        return result.allSatisfy { $0.isFinite && abs($0) <= 1 } ? result : nil
    }
}

// MARK: - Prediction model

nonisolated private extension SpeechPrediction {
    // Each diagonal is a sliding dot product. Include both time directions in the fit.
    static func covariance(_ left: [Double], _ right: [Double], order: Int) -> [Double] {
        let width = order + 1
        var matrix = [Double](repeating: 0, count: width * width)
        for values in [left, right] {
            let length = values.count - order
            values.withUnsafeBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                for lag in 0...order {
                    var dot = 0.0
                    vDSP_dotprD(base, 1, base + lag, 1, &dot, vDSP_Length(length))
                    for row in 0...(order - lag) {
                        let index = row * width + row + lag
                        matrix[index] += dot
                        matrix[matrix.count - 1 - index] += dot
                        if row + lag < order {
                            dot += values[row + length] * values[row + length + lag] - values[row] * values[row + lag]
                        }
                    }
                }
            }
        }
        // Off-diagonal entries each contain one direction of the fit.
        for row in 0..<width {
            for col in 0..<row {
                matrix[row * width + col] += matrix[col * width + row]
            }
        }
        return matrix
    }

    // Cholesky factorization of the regularized lower triangle, excluding the target column.
    static func fit(_ matrix: [Double], order: Int, regularization: Double) -> [Double]? {
        let width = order + 1
        var factor = matrix
        var result = [Double](repeating: 0, count: order)
        for row in 1...order {
            let base = row * width
            var rhs = -matrix[base]
            for col in 1...row {
                var value = matrix[base + col]
                for index in 1..<col { value -= factor[base + index] * factor[col * width + index] }
                if row == col {
                    value += matrix[0] * regularization
                    guard value > 0 else { return nil }
                    factor[base + col] = sqrt(value)
                } else {
                    factor[base + col] = value / factor[col * width + col]
                    rhs -= factor[base + col] * result[col - 1]
                }
            }
            result[row - 1] = rhs / factor[base + row]
        }
        for row in (1...order).reversed() {
            for col in (row + 1)..<width {
                result[row - 1] -= factor[col * width + row] * result[col - 1]
            }
            result[row - 1] /= factor[row * width + row]
        }
        return result
    }
    static func correlation(_ values: [Double]) -> [Double] {
        values.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return [] }
            return values.indices.map { lag in
                var dot = 0.0
                vDSP_dotprD(base, 1, base + lag, 1, &dot, vDSP_Length(buffer.count - lag))
                return dot
            }
        }
    }

    // Levinson recursion for a symmetric positive definite Toeplitz system.
    static func solve(_ row: [Double], _ rhs: [Double]) -> [Double]? {
        var energy = row[0]
        var result = [rhs[0] / energy]
        var predictor = [Double]()
        for depth in 1..<rhs.count {
            var reflection = row[depth]
            for index in predictor.indices { reflection -= predictor[index] * row[depth - index - 1] }
            reflection /= energy
            energy *= 1 - reflection * reflection
            guard energy > 0 else { return nil }
            let previous = predictor
            for index in previous.indices {
                predictor[index] -= reflection * previous[depth - 2 - index]
            }
            predictor.append(reflection)
            var residual = rhs[depth]
            for index in result.indices { residual -= row[depth - index] * result[index] }
            let value = residual / energy
            for index in result.indices { result[index] -= value * predictor[depth - index - 1] }
            result.append(value)
        }
        return result
    }
}

// MARK: - Unvoiced speech

nonisolated private extension SpeechPrediction {
    static func deviation(_ samples: ArraySlice<Double>) -> Double {
        var mean = 0.0
        var deviation = 0.0
        vDSP_normalizeD(Array(samples), 1, nil, 1, &mean, &deviation, vDSP_Length(samples.count))
        return deviation
    }

    // Only borrow high frequencies where a sustained consonant spans the gap.
    static func restoreSibilance(_ result: inout [Double], samples: [Float], seam: Int, channel: Int) {
        let input = (-448..<448).map { Double(samples[2 * (seam + $0) + channel]) }
        var high = input
        // Zero-phase fourth-order Butterworth high-pass at 3 kHz, 48 kHz input.
        for _ in 0..<2 {
            for (gain, first, second) in [(0.59630237, 1.36511724, 0.47759225), (1.0, 1.6117271, 0.74452084)] {
                var stateA = 0.0
                var stateB = 0.0
                for index in high.indices {
                    let sample = high[index] * gain
                    let value = sample + stateA
                    stateA = stateB - 2 * sample + first * value
                    stateB = sample - second * value
                    high[index] = value
                }
            }
            high.reverse()
        }
        let level = min(deviation(high[238..<428]), deviation(high[468..<658]))
        let ratio = level / (deviation(input[245..<445] + input[451..<651]) + 1e-6)
        guard ratio > 0.08 else { return }
        let noise = zip(high[303..<373], high[523..<593]).map(+)
        let gain = min(1, (ratio - 0.08) / 0.4) * min(1, level / (deviation(noise[...]) + 1e-7))
        for index in result.indices {
            let edge = Double(min(index, result.count - 1 - index))
            let window = 0.5 - 0.5 * cos(.pi * min(1, edge / 15.525))
            result[index] += gain * noise[index] * window
        }
    }
}
