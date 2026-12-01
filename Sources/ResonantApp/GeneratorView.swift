import SwiftUI
import AVFoundation
import CoreAudio
import AudioToolbox
import ResonantAudio
import ResonantCore

@MainActor @Observable
final class SignalGenerator {
    var deviceUID = ""
    var channel = 1
    var waveform = GeneratorWaveform.sine
    var frequency = 1000.0
    var level = -40.0
    private(set) var running = false
    private(set) var stopping = false
    var error: String?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var render: GeneratorRenderer?
    @ObservationIgnored private var stopTask: Task<Void, Never>?
    @ObservationIgnored private var startedDevice: MacAudioDevice?
    func start(device: MacAudioDevice?) {
        guard !running, !stopping else { return }
        guard let device, device.outputChannels >= channel, channel > 0,
              (-60 ... -6).contains(level), (20...20000).contains(frequency) else {
            error = "Bitte einen gültigen Ausgangskanal, 20 bis 20.000 Hz und −60 bis −6 dBFS wählen."; return
        }
        error = nil
        do {
            let engine = AVAudioEngine()
            guard let unit = engine.outputNode.audioUnit else { throw AudioInputError.format }
            var id = device.objectID
            let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
            guard status == noErr else { throw AudioInputError.failed(status) }
            let format = engine.outputNode.inputFormat(forBus: 0)
            guard format.commonFormat == .pcmFormatFloat32, format.sampleRate > 0, (waveform != .sine || format.sampleRate > frequency * 2),
                  format.channelCount >= channel else { throw AudioInputError.format }
            let render = GeneratorRenderer(waveform: waveform, frequency: frequency, sampleRate: format.sampleRate, level: level, channel: channel)
            let source = render.makeSource(format: format)
            engine.attach(source); engine.connect(source, to: engine.outputNode, format: format)
            try engine.start()
            self.engine = engine; self.render = render; self.startedDevice = device; running = true
        } catch { self.error = error.localizedDescription }
    }
    func stop() {
        guard !stopping, running else { return }
        running = false; stopping = true
        render?.fadeOut()
        stopTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(50))
            guard let self else { return }
            self.engine?.stop(); self.engine = nil; self.render = nil; self.startedDevice = nil
            self.stopping = false
        }
    }
    func devicesChanged(_ devices: [MacAudioDevice]) {
        if let startedDevice, !devices.contains(startedDevice) { stop() }
    }
}

struct GeneratorView: View {
    @Bindable var hub: AudioHub
    @Bindable var generator: SignalGenerator
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    BrandLogo(size: 76)
                    Text("Signalgenerator").font(.title2.bold())
                }
                Text("Ausgang und Kanal bewusst auswählen. Das Signal startet nur über die Starttaste und läuft beim Seitenwechsel weiter. Über „Generator stoppen“ beenden.")
                    .font(.callout).foregroundStyle(ResonantPalette.secondary)
                Group {
                    Picker("Ausgang", selection: $generator.deviceUID) {
                        Text("Bitte auswählen").tag("")
                        ForEach(hub.devices.filter { $0.outputChannels > 0 }) { Text($0.name).tag($0.id) }
                        if !generator.deviceUID.isEmpty, hub.device(generator.deviceUID) == nil {
                            Text("Gerät nicht verfügbar").tag(generator.deviceUID)
                        }
                    }
                    let channels = hub.device(generator.deviceUID)?.outputChannels ?? 0
                    Picker("Ausgangskanal", selection: $generator.channel) {
                        ForEach(1...max(1, channels), id: \.self) { Text("Kanal \($0)").tag($0) }
                    }
                    Picker("Signal", selection: $generator.waveform) {
                        ForEach(GeneratorWaveform.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if generator.waveform == .sine {
                        HStack {
                            Text("Frequenz")
                            TextField("Hz", value: $generator.frequency, format: .number).frame(maxWidth: 140)
                            Text("Hz")
                        }
                    }
                    Text("Pegelgrenze: \(generator.level, specifier: "%.0f") dBFS")
                    Slider(value: $generator.level, in: -60 ... -6, step: 1)
                    Text("Bei Rauschen liegt der mittlere Pegel unter dieser Spitzenpegelgrenze.")
                        .font(.caption).foregroundStyle(ResonantPalette.secondary)
                }.disabled(generator.running || generator.stopping)
                Button {
                    if generator.running { generator.stop() } else { generator.start(device: hub.device(generator.deviceUID)) }
                } label: {
                    Label(generator.running ? "Generator stoppen" : "Generator starten", systemImage: generator.running ? "stop.fill" : "play.fill")
                        .frame(maxWidth: .infinity).padding(10)
                }.buttonStyle(BrandPrimaryButtonStyle(fill: generator.running ? .red : ResonantPalette.blue))
                    .disabled(generator.stopping || (!generator.running && hub.device(generator.deviceUID) == nil))
                Text(generator.running ? "SIGNAL AKTIV · \(hub.device(generator.deviceUID)?.name ?? "") · Kanal \(generator.channel)" : "Kein Signal wird ausgegeben.")
                    .font(.caption).foregroundStyle(generator.running ? Color.red : ResonantPalette.secondary)
            }.padding(24)
        }
        .onChange(of: generator.deviceUID) { _, _ in generator.channel = 1 }
        .alert("Generator konnte nicht starten", isPresented: Binding(get: { generator.error != nil }, set: { if !$0 { generator.error = nil } })) {
            Button("OK") { generator.error = nil }
        } message: { Text(generator.error ?? "") }
    }
}
