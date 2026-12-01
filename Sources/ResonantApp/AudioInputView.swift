import SwiftUI
import ResonantCore

struct AudioInputView: View {
    @Bindable var model: AppModel
    private var inputStatus: String {
        guard model.running else { return "" }
        if model.hasSilentInput {
            return model.workspace.audioDeviceUID == "BuiltInMicrophoneDevice"
                ? "Digitale Stille · MacBook-Deckel und Mikrofon prüfen."
                : "Digitale Stille · Eingangskanal und Routing prüfen."
        }
        return model.inputGap ? "Eingang unterbrochen · letzte Messkurve bleibt sichtbar." : ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Audioquelle").font(.headline)
                Spacer()
                Button { model.audio.refresh() } label: { Image(systemName: "arrow.clockwise") }.help("Geräte aktualisieren")
            }
            Picker("Eingangsgerät", selection: Binding(get: { model.workspace.audioDeviceUID ?? "" }, set: { uid in
                model.workspace.audioDeviceUID = uid.isEmpty ? nil : uid
                model.workspace.measurementChannel = 1
                model.workspace.referenceChannel = 2
            })) {
                Text("Demo · synthetisches Signal").tag("")
                ForEach(model.audio.devices.filter { $0.inputChannels > 0 }) { device in
                    Text("\(device.name) · \(device.inputChannels) \(device.inputChannels == 1 ? "Eingang" : "Eingänge")").tag(device.id)
                }
                if model.isLive, model.inputDevice == nil {
                    Text("Gewähltes Gerät nicht verfügbar").tag(model.workspace.audioDeviceUID ?? "")
                }
            }.disabled(model.busy)
            if model.isLive {
                let channels = model.inputDevice?.inputChannels ?? 0
                Picker(model.kind == .feedback ? "Mikrofoneingang" : "Messeingang", selection: Binding(get: { model.measurementChannel }, set: { model.workspace.measurementChannel = $0 })) {
                    ForEach(1...max(1, channels), id: \.self) { Text("Eingang \($0)").tag($0) }
                    if model.measurementChannel > max(1, channels) { Text("Eingang nicht verfügbar").tag(model.measurementChannel) }
                }.disabled(model.busy)
                if model.kind == .system {
                    Picker("Referenzeingang", selection: Binding(get: { model.referenceChannel }, set: { model.workspace.referenceChannel = $0 })) {
                        ForEach(1...max(1, channels), id: \.self) { Text("Eingang \($0)").tag($0) }
                        if model.referenceChannel > max(1, channels) { Text("Referenz nicht verfügbar").tag(model.referenceChannel) }
                    }.disabled(model.busy)
                    Text(channels < 2
                         ? "Dieses Gerät hat nur einen Eingang. Das Spektrum ist verfügbar; Laufzeit und Transferfunktion benötigen zwei verschiedene, synchrone Eingänge."
                         : "Messmikrofon und elektrisches Referenzsignal müssen auf verschiedenen Eingängen desselben Geräts anliegen.")
                        .font(.caption).foregroundStyle(ResonantPalette.secondary)
                }
                HStack {
                    Text(model.receivedLiveData ? "\(model.signalLevel, specifier: "%.1f") dBFS RMS" : "Noch keine Audiodaten")
                    Spacer()
                    if model.running && model.inputGap {
                        Text("Pegel gehalten").foregroundStyle(ResonantPalette.orange)
                    } else if model.clipping { Text("ÜBERSTEUERUNG").foregroundStyle(.red) }
                }.font(.caption.monospacedDigit())
                ProgressView(value: model.receivedLiveData ? max(0, min(1, (model.signalLevel + 90) / 90)) : 0)
                    .tint(model.clipping ? Color.red : ResonantPalette.blue)
                Text(inputStatus.isEmpty ? " " : inputStatus)
                    .font(.caption).foregroundStyle(ResonantPalette.orange)
                    .lineLimit(1).truncationMode(.tail)
                    .help(inputStatus)
                    .opacity(inputStatus.isEmpty ? 0 : 1)
                    .accessibilityHidden(inputStatus.isEmpty)

            }
            Text("Die Liste folgt den von macOS erkannten Geräten. Dante erscheint über einen installierten Core-Audio-Treiber, etwa Dante Virtual Soundcard. Netzwerk-Routing erfolgt weiterhin in Dante Controller.")
                .font(.caption).foregroundStyle(ResonantPalette.secondary).fixedSize(horizontal: false, vertical: true)
        }.brandCard()
    }
}

struct TimingView: View {
    @Bindable var model: AppModel
    @State private var targetID: UUID?
    private var delayBinding: Binding<Double> {
        Binding(get: { model.workspace.plannedDelayMS ?? 0 }, set: {
            if $0.isFinite { model.workspace.plannedDelayMS = max(0, min(1000, $0)) }
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Laufzeiten & Quellenvergleich").font(.headline)
            if let estimate = model.measuredDelay, model.isLive, model.running {
                Text("\(estimate.milliseconds, specifier: "%+.2f") ms").font(.system(size: 30, weight: .light, design: .rounded))
                Text("Ankunft am Messeingang gegenüber der Referenz · Korrelation \(estimate.correlation * 100, specifier: "%.0f") %\(estimate.inverted ? " · Polarität invertiert" : "")")
                    .font(.caption).foregroundStyle(ResonantPalette.secondary)
                Button("Messung als Vergleichspunkt merken") { model.rememberTiming() }
                Picker("Vergleichsquelle", selection: $targetID) {
                    Text("Quelle wählen").tag(UUID?.none)
                    ForEach(model.comparableTimings) { value in
                        Text("\(value.name) · \(value.milliseconds, specifier: "%.2f") ms").tag(Optional(value.id))
                    }
                }
                if let targetID, let target = model.comparableTimings.first(where: { $0.id == targetID }) {
                    Text("Zeitdelta zur gemerkten Quelle: \(target.milliseconds - estimate.milliseconds, specifier: "%+.2f") ms")
                        .font(.callout.monospacedDigit())
                    if let delay = model.additionalDelay(to: targetID) {
                        Button("\(delay, specifier: "%.2f") ms als Zusatzdelay vormerken") { delayBinding.wrappedValue = delay }
                    } else {
                        Text("Diese Quelle kommt später an. Für zeitliche Angleichung müsste die frühere Quelle verzögert werden.")
                            .font(.caption).foregroundStyle(ResonantPalette.secondary)
                    }
                }
            } else {
                Text(model.isLive ? "Noch keine eindeutige Laufzeitmessung. Zwei verschiedene Kanäle wählen, Messung starten und ein gemeinsames breitbandiges Signal zuführen." : "Laufzeitwerte werden erst aus zwei echten Audiosignalen berechnet.")
                    .font(.callout).foregroundStyle(ResonantPalette.secondary)
            }
            Divider()
            HStack {
                Text("Zusatzdelay")
                TextField("ms", value: delayBinding, format: .number.precision(.fractionLength(2)))
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 140)
                Text("ms")
            }
            Text("Nur Planung · Noch keine Übertragung an Pult oder Controller und keine Verzögerung des Audiosignals in der App.")
                .font(.caption).foregroundStyle(ResonantPalette.orange)
            Text("Vergleiche gelten für dasselbe Gerät, denselben Referenzkanal und dieselbe Abtastrate. Jeweils nur den zu messenden Lautsprecherweg aktivieren. Die Messung enthält auch elektronische Latenz. Ein Sinuston ist für eine eindeutige Laufzeitbestimmung ungeeignet.")
                .font(.caption).foregroundStyle(ResonantPalette.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: model.comparableTimings.map(\.id)) { _, ids in
            if let targetID, !ids.contains(targetID) { self.targetID = nil }
        }
        .brandCard()
    }
}
