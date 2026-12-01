import AVFoundation
import Foundation
import ResonantAudio

/// Exercises actual native input-buffer copying without opening a microphone.
func checkInputCaptureBuffer() {
    let ring = InputCaptureBuffer(channels: 2, sampleRate: 48000)
    let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 40000)!
    var position = 0
    func write(_ count: Int) {
        buffer.frameLength = AVAudioFrameCount(count)
        for i in 0..<count {
            buffer.floatChannelData![0][i] = Float(position + i)
            buffer.floatChannelData![1][i] = -Float(position + i)
        }
        var time = AudioTimeStamp()
        time.mSampleTime = Double(position); time.mFlags = .sampleTimeValid
        ring.append(count: count, data: buffer.audioBufferList, time: time)
        position += count
    }
    precondition(ring.pair(measurement: 1, reference: 2) == nil)
    // Non-power-of-two callback sizes, wrap on both copies, and oversized callbacks.
    for count in [4096, 8192, 6000, 1024, 17000, 40000, 512] {
        write(count)
        if position < 16384 { continue }
        let pair = ring.pair(measurement: 1, reference: 2)!
        precondition(pair.measurement.count == 16384 && pair.sampleRate == 48000)
        for i in 0..<16384 {
            precondition(pair.measurement[i] == Float(position - 16384 + i))
            precondition(pair.reference[i] == -pair.measurement[i])
        }
        let mono = ring.pair(measurement: 2, reference: 2)!
        precondition(mono.measurement == pair.reference && mono.reference == mono.measurement)
    }
    precondition(ring.pair(measurement: 0, reference: 1) == nil)
    precondition(ring.pair(measurement: 1, reference: 3) == nil)
    // A dropped/discontinuous callback must not produce a stitched measurement.
    position += 1024
    write(512)
    precondition(!ring.ready && ring.pair(measurement: 1, reference: 2) == nil)
    write(16384)
    precondition(ring.ready)
    let started = ProcessInfo.processInfo.systemUptime
    for _ in 0..<2000 { precondition(ring.pair(measurement: 1, reference: 2) != nil) }
    let microseconds = (ProcessInfo.processInfo.systemUptime - started) * 1_000_000 / 2000
    print(String(format: "Eingangspuffer geprüft: Ringüberlauf, Kanalzuordnung, Mono, Unterbrechung; Snapshot Ø %.1f µs.", microseconds))
}
