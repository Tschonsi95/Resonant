import SwiftUI
import ResonantCore

enum TraceStyle {
    static func color(_ index: Int) -> Color {
        switch index % 3 {
        case 0: ResonantPalette.orange
        case 1: ResonantPalette.white
        default: ResonantPalette.blue.opacity(0.65)
        }
    }
    static func dash(_ index: Int) -> [CGFloat] { index < 3 ? [6, 3] : [2, 3] }
}

struct SavedCurvesView: View {
    @Bindable var model: AppModel
    @Bindable var library: TraceStore
    @State private var pending: SavedTrace?
    @State private var renaming: SavedTrace?
    private var matching: [SavedTrace] { library.matching(model) }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack { title; Spacer(); saveButton }
                VStack(alignment: .leading, spacing: 12) { title; saveButton }
            }
            Text("Bis zu sechs Kurven einblenden. Demo und Live werden getrennt verglichen. Gespeicherte Daten bleiben nach einem Neustart erhalten.")
                .font(.caption).foregroundStyle(ResonantPalette.secondary)
            if matching.isEmpty {
                Text("Noch keine \(model.isLive ? "Live-" : "Demo-")Kurven in diesem Arbeitsbereich.")
                    .font(.callout).foregroundStyle(ResonantPalette.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(matching.reversed()) { trace in
                            let index = matching.firstIndex(where: { $0.id == trace.id }) ?? 0
                            HStack(alignment: .top, spacing: 10) {
                                Button { library.toggle(trace.id) } label: {
                                    Image(systemName: library.visibleIDs.contains(trace.id) ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(TraceStyle.color(index)).font(.title3)
                                }.buttonStyle(.plain).help("Kurve ein- oder ausblenden")
                                    .accessibilityLabel(trace.name).accessibilityValue(library.visibleIDs.contains(trace.id) ? "Eingeblendet" : "Ausgeblendet")
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(trace.name).font(.callout.weight(.medium)).foregroundStyle(TraceStyle.color(index))
                                    Text("\(trace.workspaceName) · \(trace.mode == "live" ? "LIVE" : "DEMO") · \(trace.transfer == nil ? "Spektrum" : "Spektrum + Transferfunktion")")
                                    Text("\(trace.deviceName) · M\(trace.measurementChannel)/R\(trace.referenceChannel) · \(trace.sampleRate / 1000, specifier: "%.1f") kHz")
                                    if let transfer = trace.transfer {
                                        Text("Referenzdelay \(transfer.compensationMS, specifier: "%.2f") ms")
                                    }
                                    if !trace.position.isEmpty || !trace.output.isEmpty {
                                        Text([trace.output, trace.position].filter { !$0.isEmpty }.joined(separator: " · "))
                                    }
                                    Text(trace.date, format: .dateTime.day().month().hour().minute())
                                }.font(.caption).foregroundStyle(ResonantPalette.secondary)
                                Spacer(minLength: 0)
                                Button { renaming = trace } label: { Image(systemName: "pencil") }.help("Kurve umbenennen")
                            }
                        }
                    }.padding(.trailing, 4)
                }.frame(maxHeight: 230)
            }
        }.brandCard()
        .sheet(item: $pending) { trace in
            NameEditor(title: "Messkurve speichern", initialName: trace.name) { name in
                var saved = trace; saved.name = name; library.add(saved)
            }
        }
        .sheet(item: $renaming) { trace in
            NameEditor(title: "Messkurve umbenennen", initialName: trace.name) { library.rename(id: trace.id, name: $0) }
        }
        .alert("Messkurven", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
            Button("OK") { library.error = nil }
        } message: { Text(library.error ?? "") }
    }
    private var title: some View { Text("Vergleichskurven").font(.headline) }
    private var saveButton: some View {
        Button {
            pending = model.captureTrace(name: String(model.workspace.name.prefix(65)) + " · \(matching.count + 1)")
        } label: { Label("Kurve speichern", systemImage: "camera") }
            .buttonStyle(BrandPrimaryButtonStyle()).disabled(!model.canSaveTrace)
    }
}

struct TransferFunctionView: View {
    @Bindable var model: AppModel
    let library: TraceStore
    private var saved: [(SavedTrace, Int)] {
        library.matching(model).enumerated().compactMap { index, trace in
            library.visibleIDs.contains(trace.id) && trace.transfer != nil ? (trace, index) : nil
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Transferfunktion").font(.headline)
            Text(model.isLive ? "Messeingang relativ zur elektrischen Referenz" : "DEMO · synthetischer Filter mit 7,5 ms Laufzeit · kein Audiosignal")
                .font(.caption).foregroundStyle(model.isLive ? ResonantPalette.secondary : ResonantPalette.orange)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { delayInput; useDelayButton }
                VStack(alignment: .leading, spacing: 12) { delayInput; useDelayButton }
            }
            Text("Referenzdelay kompensiert nur die Messanalyse. Es verändert keinen Audioausgang und kein Gerät.")
                .font(.caption).foregroundStyle(ResonantPalette.secondary)
            if model.transferFrame == nil && saved.isEmpty {
                Text(model.isLive ? "Für die Transferfunktion zwei verschiedene Eingänge desselben Geräts wählen und ein gemeinsames breitbandiges Signal messen. Referenz muss ausreichend laut und beide Signale müssen unverzerrt sein." : "Keine gültigen Demo-Daten für dieses Referenzdelay.")
                    .font(.callout).foregroundStyle(ResonantPalette.secondary)
            } else {
                ForEach(TransferMetric.allCases, id: \.self) { metric in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(metric.title).font(.caption.weight(.medium))
                        TransferPlot(current: model.transferFrame, saved: saved, metric: metric)
                            .frame(height: metric == .magnitude ? 170 : 125)
                    }
                }
                if let frame = model.transferFrame {
                    Text("\(model.running ? "Aktuell" : "Momentaufnahme") · \(frame.sampleRate / 1000, specifier: "%.1f") kHz · \(frame.fftSize) FFT · \(frame.averages) Welch-Abschnitte · Referenzdelay \(frame.compensationMS, specifier: "%.2f") ms")
                        .font(.caption.monospacedDigit()).foregroundStyle(ResonantPalette.secondary)
                }
                Text("Blau: aktuelle Kurve · Gespeicherte Kurven gestrichelt. Frequenzgang und Phase werden unter 60 % Kohärenz ausgeblendet. Lücken bedeuten fehlende Referenzenergie, unzureichende Qualität oder Werte außerhalb des Anzeigebereichs; sie sind keine Nullwerte.")
                    .font(.caption).foregroundStyle(ResonantPalette.secondary)
            }
        }.brandCard()
    }
    private var delayInput: some View {
        HStack {
            Text("Referenzdelay").fixedSize()
            TextField("ms", value: Binding(get: { model.referenceDelayMS }, set: { model.setReferenceDelay($0) }),
                      format: .number.precision(.fractionLength(2)))
                .textFieldStyle(.roundedBorder).frame(width: 90)
            Text("ms")
        }.fixedSize(horizontal: true, vertical: false)
    }
    private var useDelayButton: some View {
        Button(model.isLive ? "Gemessene Laufzeit übernehmen" : "Demo-Laufzeit übernehmen") {
            model.setReferenceDelay(model.isLive ? (model.measuredDelay?.milliseconds ?? 0) : 7.5)
        }.disabled(model.isLive && (!model.running || model.measuredDelay == nil))
    }
}

private enum TransferMetric: CaseIterable {
    case magnitude, phase, coherence
    var title: String {
        switch self { case .magnitude: "Frequenzgang · dB relativ"; case .phase: "Phase · Grad"; case .coherence: "Kohärenz · % (Magnitude²)" }
    }
    var range: ClosedRange<Double> {
        switch self { case .magnitude: -36...24; case .phase: -180...180; case .coherence: 0...100 }
    }
    var ticks: [Double] {
        switch self { case .magnitude: [-36,-24,-12,0,12,24]; case .phase: [-180,-90,0,90,180]; case .coherence: [0,60,100] }
    }
    func value(_ bin: TransferBin) -> Double {
        switch self { case .magnitude: bin.magnitudeDB; case .phase: bin.phaseDegrees; case .coherence: bin.coherence * 100 }
    }
}

private struct TransferPlot: View {
    let current: TransferFrame?
    let saved: [(SavedTrace, Int)]
    let metric: TransferMetric
    var body: some View {
        Canvas { context, size in
            let left: CGFloat = 32, top: CGFloat = 6, bottom: CGFloat = 20
            let width = max(1, size.width - left - 8), height = max(1, size.height - top - bottom)
            func x(_ frequency: Double) -> CGFloat { left + CGFloat(log10(frequency / 20) / 3) * width }
            func y(_ value: Double) -> CGFloat {
                top + CGFloat((metric.range.upperBound - value) / (metric.range.upperBound - metric.range.lowerBound)) * height
            }
            for tick in metric.ticks {
                var line = Path(); line.move(to: .init(x: left, y: y(tick))); line.addLine(to: .init(x: left + width, y: y(tick)))
                context.stroke(line, with: .color(ResonantPalette.border), lineWidth: 0.7)
                context.draw(Text(String(Int(tick))).font(.system(size: 8, design: .monospaced)).foregroundColor(ResonantPalette.secondary), at: .init(x: left - 5, y: y(tick)), anchor: .trailing)
            }
            for frequency in [20.0,100,1000,10000,20000] {
                var line = Path(); line.move(to: .init(x: x(frequency), y: top)); line.addLine(to: .init(x: x(frequency), y: top + height))
                context.stroke(line, with: .color(frequency == 1000 ? .red.opacity(0.7) : ResonantPalette.border), lineWidth: 0.7)
                context.draw(Text(GraphicEQ31.label(frequency)).font(.system(size: 8)).foregroundColor(ResonantPalette.secondary),
                    at: .init(x: x(frequency), y: size.height - 5), anchor: frequency == 20000 ? .trailing : .center)
            }
            func draw(_ frame: TransferFrame, color: Color, dash: [CGFloat]) {
                var curve = Path(), previous: TransferBin?
                for bin in frame.bins {
                    let value = metric.value(bin)
                    guard metric == .coherence || bin.coherence >= 0.6,
                          metric.range.contains(value) else { previous = nil; continue }
                    let point = CGPoint(x: x(bin.frequency), y: y(value))
                    let gap = previous.map { bin.frequency - $0.frequency > frame.sampleRate / Double(frame.fftSize) * 1.5 } ?? true
                    let wrap = metric == .phase && previous.map { abs(bin.phaseDegrees - $0.phaseDegrees) > 180 } == true
                    if gap || wrap { curve.move(to: point) } else { curve.addLine(to: point) }
                    previous = bin
                }
                context.stroke(curve, with: .color(color), style: StrokeStyle(lineWidth: 1.4, dash: dash))
            }
            for (trace, index) in saved {
                if let frame = trace.transfer { draw(frame, color: TraceStyle.color(index), dash: TraceStyle.dash(index)) }
            }
            if let current { draw(current, color: ResonantPalette.blue, dash: []) }
        }.accessibilityLabel(metric.title + ". Aktuelle und gespeicherte Messkurven.")
    }
}
