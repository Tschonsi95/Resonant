import Foundation
import AVFoundation
import os

public struct CapturedPair: Sendable {
    public var measurement: [Float]
    public var reference: [Float]
    public var sampleRate: Double
    public var sequence: UInt64
    public var lastWrite: TimeInterval
}

/// Fixed-capacity buffer. The callback never waits for the analysis thread.
public final class InputCaptureBuffer: @unchecked Sendable {
    struct State {
        var memory: UnsafeMutablePointer<Float>
        var writeIndex = 0
        var validCount = 0
        var sequence: UInt64 = 0
        var lastWrite: TimeInterval = 0
        var expectedSampleTime: Int64?
    }
    let capacity = 32768
    let channels: Int
    let sampleRate: Double
    private let storage: UnsafeMutablePointer<Float>
    private let lock: OSAllocatedUnfairLock<State>
    public init(channels: Int, sampleRate: Double) {
        self.channels = channels; self.sampleRate = sampleRate
        storage = .allocate(capacity: channels * capacity)
        storage.initialize(repeating: 0, count: channels * capacity)
        lock = .init(uncheckedState: State(memory: storage))
    }
    deinit { storage.deinitialize(count: channels * capacity); storage.deallocate() }
    public func makeSink() -> AVAudioSinkNode {
        AVAudioSinkNode { @Sendable [self] timestamp, frames, data -> OSStatus in
            append(count: Int(frames), data: data, time: timestamp.pointee)
            return noErr
        }
    }
    public func append(count: Int, data: UnsafePointer<AudioBufferList>, time: AudioTimeStamp) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: data))
        guard buffers.count == channels, count > 0,
              buffers.allSatisfy({ $0.mNumberChannels == 1 && $0.mData != nil && Int($0.mDataByteSize) >= count * MemoryLayout<Float>.size }) else { return }
        _ = lock.withLockIfAvailableUnchecked { state in
            if time.mFlags.contains(.sampleTimeValid) {
                let sampleTime = Int64(time.mSampleTime)
                if let expected = state.expectedSampleTime, abs(sampleTime - expected) > 1 { state.validCount = 0 }
                state.expectedSampleTime = sampleTime + Int64(count)
            }
            for channel in 0..<channels {
                let source = buffers[channel].mData!.assumingMemoryBound(to: Float.self)
                // At most two contiguous copies; no modulo operation per sample.
                let retained = min(count, capacity)
                let skipped = count - retained
                let start = (state.writeIndex + skipped) % capacity
                let first = min(retained, capacity - start)
                let destination = state.memory.advanced(by: channel * capacity)
                destination.advanced(by: start).update(from: source.advanced(by: skipped), count: first)
                if first < retained {
                    destination.update(from: source.advanced(by: skipped + first), count: retained - first)
                }
            }
            state.writeIndex = (state.writeIndex + count) % capacity
            state.validCount = min(capacity, state.validCount + count)
            state.sequence &+= 1
            state.lastWrite = ProcessInfo.processInfo.systemUptime
        }
    }
    public var ready: Bool { lock.withLockUnchecked { $0.validCount >= 16384 } }
    public func pair(measurement: Int, reference: Int) -> CapturedPair? {
        guard (1...channels).contains(measurement), (1...channels).contains(reference) else { return nil }
        // Allocate before locking so the render callback is never competing with an allocator.
        let count = 16384
        var m = [Float](repeating: 0, count: count)
        var r = measurement == reference ? [] : [Float](repeating: 0, count: count)
        let metadata: (UInt64, TimeInterval)? = m.withUnsafeMutableBufferPointer { mp in
            r.withUnsafeMutableBufferPointer { rp in
                lock.withLockUnchecked { state in
                    guard state.validCount >= count else { return nil }
                    let start = (state.writeIndex - count + capacity) % capacity
                    let first = min(count, capacity - start)
                    func copy(_ channel: Int, to destination: UnsafeMutablePointer<Float>) {
                        let source = state.memory.advanced(by: (channel - 1) * capacity)
                        destination.update(from: source.advanced(by: start), count: first)
                        if first < count { destination.advanced(by: first).update(from: source, count: count - first) }
                    }
                    copy(measurement, to: mp.baseAddress!)
                    if measurement != reference { copy(reference, to: rp.baseAddress!) }
                    return (state.sequence, state.lastWrite)
                }
            }
        }
        guard let metadata else { return nil }
        return .init(measurement: m, reference: measurement == reference ? m : r,
                     sampleRate: sampleRate, sequence: metadata.0, lastWrite: metadata.1)
    }
}
