import AVFoundation
import AudioToolbox
import os
import ResonantCore

public final class GeneratorRenderer: @unchecked Sendable {
    var oscillator = SignalOscillator() // confined to the output render thread
    var envelope: Float = 0
    let gate = OSAllocatedUnfairLock(initialState: Float(1))
    var lastGate: Float = 1
    let waveform: GeneratorWaveform
    let frequency: Double
    let sampleRate: Double
    let amplitude: Float
    let channel: Int
    public init(waveform: GeneratorWaveform, frequency: Double, sampleRate: Double, level: Double, channel: Int) {
        self.waveform = waveform; self.frequency = frequency; self.sampleRate = sampleRate
        self.amplitude = Float(pow(10, level / 20)); self.channel = channel
    }
    /// Created outside UI actor isolation: Core Audio calls this on its own render thread.
    public func makeSource(format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { @Sendable [self] _, _, frames, data -> OSStatus in
            render(count: Int(frames), data: data)
            return noErr
        }
    }
    public func fadeOut() { gate.withLock { $0 = 0 } }
    private func render(count: Int, data: UnsafeMutablePointer<AudioBufferList>) {
        if let value = gate.withLockIfAvailable({ $0 }) { lastGate = value }
        let buffers = UnsafeMutableAudioBufferListPointer(data)
        let step = Float(1 / (sampleRate * 0.02))
        for frame in 0..<count {
            if envelope < lastGate { envelope = min(lastGate, envelope + step) }
            else { envelope = max(lastGate, envelope - step) }
            let sample = oscillator.next(waveform: waveform, frequency: frequency, sampleRate: sampleRate) * amplitude * envelope
            var offset = 0
            for buffer in buffers {
                let channels = Int(buffer.mNumberChannels)
                if let output = buffer.mData?.assumingMemoryBound(to: Float.self) {
                    for local in 0..<channels { output[frame * channels + local] = offset + local == channel - 1 ? sample : 0 }
                }
                offset += channels
            }
        }
    }
}
