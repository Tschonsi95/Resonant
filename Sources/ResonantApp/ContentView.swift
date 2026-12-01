import SwiftUI
import ResonantCore

private let accent = ResonantPalette.blue
private let muted = ResonantPalette.secondary

struct ContentView: View {
    @Bindable var model: AppModel
    let traces: TraceStore
    var body: some View {
        GeometryReader { geometry in
        let compact = geometry.size.width < 1000
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                    Text(model.isLive ? "Live-Eingang · EQs bleiben im simulierten Pult. Kein Audio wird an Ausgänge durchgeschleift." : "Demo-Modus · Synthetische Daten. Für echte Messungen ein Eingangsgerät wählen.")
                        .font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(muted)
                AudioInputView(model: model)
                if model.kind == .system {
                    controls
                    systemSetupCard
                    TimingView(model: model)
                    TransferFunctionView(model: model, library: traces)
                }
                if compact {
                    spectrumCard
                    SavedCurvesView(model: model, library: traces)
                    graphicEQCard
                    if model.kind == .feedback { controls }
                    spectrogramCard
                } else {
                    HStack(alignment: .top, spacing: 18) {
                        VStack(alignment: .leading, spacing: 16) {
                            spectrumCard
                            spectrogramCard
                        }.frame(maxWidth: .infinity)
                        if model.kind == .feedback { controls.frame(width: 252) }
                    }
                }
                if !compact {
                    SavedCurvesView(model: model, library: traces)
                    graphicEQCard
                }
                if model.kind == .feedback { historyCard }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Circle().fill(model.running ? ResonantPalette.orange : muted).frame(width: 6, height: 6)
                    Text(model.notice).font(.system(size: 11)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }.padding(compact ? 16 : 26).frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .background(ResonantPalette.background)
        .tint(accent)
        .alert("Aktion nicht möglich", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }
    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 7) {
                Text(model.kind.title.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(2).foregroundStyle(ResonantPalette.orange)
                Text(model.workspace.name).font(.system(size: 24, weight: .medium, design: .rounded)).fixedSize(horizontal: false, vertical: true)
                Text(model.route.detail).font(.system(size: 12)).foregroundStyle(muted)
            }
            Spacer()
            Button { model.exportMeasurement() } label: { Image(systemName: "square.and.arrow.up").font(.system(size: 15)).padding(7) }
                .buttonStyle(BrandSecondaryButtonStyle()).keyboardShortcut("s", modifiers: .command).help("Aktuelle Messung als JSON exportieren (⌘S)")
        }
    }
    private var spectrumCard: some View { SpectrumCard(model: model, traces: traces) }
    private var spectrogramCard: some View { SpectrogramCard(model: model) }
    private var controls: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Messung").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text(model.running ? "LÄUFT" : "PAUSE").font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(model.running ? ResonantPalette.orange : muted)
                }
                Button { Task { await model.toggleRunning() } } label: {
                    Label(model.busy && model.isLive && !model.running ? "Eingang wird vorbereitet…"
                          : (model.running ? "Messung pausieren" : (model.isLive ? "Eingang starten" : "Demo starten")), systemImage: model.running ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 7)
                }.buttonStyle(PrimaryButtonStyle())
                    .disabled(model.busy || (!model.running && !model.inputReady))
                if model.kind == .feedback && !model.isLive {
                Toggle("Testpeak einschalten", isOn: Binding(get: { model.excitation }, set: { model.setExcitation($0) }))
                    .font(.system(size: 11)).toggleStyle(.switch).controlSize(.mini).disabled(!model.running || model.busy)
                Text("Erzeugt einen künstlichen Peak für den vollständigen Demo-Ablauf. Es wird kein Ton ausgegeben.")
                    .font(.system(size: 10)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                }
            }.card()
            if model.kind == .feedback && !model.isLive {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Filtervorschlag").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Image(systemName: "slider.horizontal.3").foregroundStyle(accent)
                }
                if let proposal = model.proposal {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(proposal.filter.frequency, format: .number.precision(.fractionLength(0)))
                            .font(.system(size: 32, weight: .light, design: .rounded))
                        Text("Hz").font(.system(size: 12)).foregroundStyle(muted)
                    }
                    HStack {
                        Text("−3 dB")
                        Spacer()
                        Text("Terzband")
                    }.font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(accent)
                    Text(proposal.reason).font(.system(size: 11)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                    Button { Task { await model.applyProposal() } } label: {
                        Text("Im Demo-Pult übernehmen").font(.system(size: 11, weight: .medium)).frame(maxWidth: .infinity).padding(.vertical, 4)
                    }.buttonStyle(PrimaryButtonStyle()).disabled(model.busy)
                    Button("Verwerfen") { model.dismissProposal() }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(muted).disabled(model.busy)
                } else {
                    Image(systemName: model.filters.isEmpty ? "waveform.path" : "checkmark.circle")
                        .font(.system(size: 24, weight: .light)).foregroundStyle(accent.opacity(0.7)).padding(.top, 4)
                    Text(model.filters.isEmpty ? "Noch kein Vorschlag" : "Filter ist gesetzt")
                        .font(.system(size: 12, weight: .medium))
                    Text(model.filters.isEmpty ? "Starte die Demo und schalte den Testpeak ein. Nach etwa zwei Sekunden erscheint ein Vorschlag." : "Der Testpeak wird im Demo-Spektrum abgesenkt. Über Rücknahme lässt sich der Ablauf wiederholen.")
                        .font(.system(size: 11)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                }
            }.card()
            }
        }
    }
    private var systemSetupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Systemtuning · EQ & Laufzeiten").font(.headline)
            VStack(alignment: .leading, spacing: 6) {
                Text("Ausspielweg / Bus").font(.caption).foregroundStyle(muted)
                TextField("z. B. Matrix 3", text: $model.workspace.output)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Messposition").font(.caption).foregroundStyle(muted)
                TextField("z. B. Saal hinten", text: $model.workspace.position)
            }
            Text("Laufzeiten werden aus Mess- und Referenzeingang bestimmt. Automatische System-EQ-Korrektur und die Übertragung an Geräte sind noch nicht verfügbar.")
                .font(.system(size: 11)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        }.textFieldStyle(.roundedBorder).card()
    }
    private var graphicEQCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Grafischer EQ").font(.system(size: 14, weight: .semibold))
                Text("31 BÄNDER · ⅓ OKTAVE").font(.system(size: 9, design: .monospaced)).foregroundStyle(accent)
                Spacer()
                Text("0 bis −6 dB").font(.system(size: 10)).foregroundStyle(muted)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 24), spacing: 3)], spacing: 14) {
                    ForEach(GraphicEQ31.frequencies, id: \.self) { frequency in
                        let gain = model.filters.first { $0.frequency == frequency }?.gain ?? 0
                        let proposed = model.proposal?.filter.frequency == frequency
                        VStack(spacing: 5) {
                            Text(gain == 0 ? "0" : String(format: "%.0f", gain))
                                .font(.system(size: 8, design: .monospaced)).foregroundStyle(gain < 0 ? ResonantPalette.orange : muted)
                            ZStack(alignment: .top) {
                                Capsule().fill(ResonantPalette.filter.opacity(0.65)).frame(width: 3)
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(frequency == 1000 ? Color.red : (gain < 0 ? ResonantPalette.orange : (proposed ? ResonantPalette.blue : ResonantPalette.filter)))
                                    .frame(width: 15, height: 5)
                                    .offset(y: CGFloat(-gain / 6) * 44)
                            }.frame(height: 49)
                            Text(GraphicEQ31.label(frequency))
                                .font(.system(size: 8, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.7)
                                .foregroundStyle(frequency == 1000 ? Color.red : (proposed ? ResonantPalette.blue : muted))
                        }
                        .frame(width: 24)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Band \(GraphicEQ31.label(frequency)), \(Int(gain)) Dezibel" + (frequency == 1000 ? ", rote Frequenzreferenz" : ""))
                        .help("\(frequency.formatted()) Hz · \(Int(gain)) dB" + (proposed ? " · Vorschlag" : ""))
                    }
            }.padding(.vertical, 3)
            Text(model.kind == .feedback ? "Rot: 1 kHz · Blau: Vorschlag · Orange: Demo-Absenkung · übrige Bänder: 0 dB" : "31 feste Terzbänder · Rot: 1-kHz-Orientierung · EQ-Zustand im Demo-Pult")
                .font(.system(size: 10)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        }.card()
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Filter & Verlauf").font(.system(size: 13, weight: .semibold))
                Text("\(model.filters.count)/\(model.filterLimit) ABGESENKT").font(.system(size: 9, design: .monospaced)).foregroundStyle(muted)
                Spacer()
                Button { Task { await model.undo() } } label: { Label("Rücknahme", systemImage: "arrow.uturn.backward") }
                    .font(.system(size: 11)).buttonStyle(.borderless).disabled(!model.canUndo || model.busy)
            }
            if model.routeHistory.isEmpty {
                Text("Noch keine Änderungen auf diesem Signalweg.").font(.system(size: 11)).foregroundStyle(muted)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(model.routeHistory) { change in
                            HStack(spacing: 8) {
                                Image(systemName: change.undone ? "arrow.uturn.backward.circle" : "checkmark.circle.fill").foregroundStyle(change.undone ? muted : accent)
                                Text(change.filter.frequency, format: .number.precision(.fractionLength(0))) + Text(" Hz")
                                Text(change.filter.gain, format: .number.precision(.fractionLength(1))) + Text(" dB")
                                Text("GEQ")
                                Spacer()
                                Text(change.undone ? "Zurückgenommen" : "Im Demo-Pult bestätigt").foregroundStyle(muted)
                            }.font(.system(size: 11, design: .monospaced))
                        }
                    }.padding(.vertical, 4)
                }.frame(height: 48)
            }
        }.card()
    }
    private func sectionLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 9, weight: .medium)).tracking(1.5).foregroundStyle(muted)
    }
}

private extension View {
    func card() -> some View {
        self.brandCard()
    }
}

private struct SpectrumPlot: View {
    let frame: SpectrumFrame
    let filters: [EQFilter]
    let saved: [(SavedTrace, Int)]
    var body: some View {
        ZStack {
        SpectrumGrid()
        Canvas(rendersAsynchronously: true) { context, size in
            let left: CGFloat = 31, bottom: CGFloat = 22
            let width = size.width - left - 8, height = size.height - bottom - 5
            func x(_ frequency: Double) -> CGFloat { left + CGFloat(log10(frequency / 20) / 3) * width }
            func y(_ level: Double) -> CGFloat { 5 + CGFloat(max(0, min(1, -level / 90))) * height }
            for filter in filters {
                let px = x(filter.frequency)
                var marker = Path(); marker.move(to: .init(x: px, y: 5)); marker.addLine(to: .init(x: px, y: height + 5))
                context.stroke(marker, with: .color(ResonantPalette.orange.opacity(0.8)), style: .init(lineWidth: 1, dash: [3, 4]))
            }
            for (trace, index) in saved {
                var overlay = Path()
                for (i, bin) in trace.spectrum.bins.enumerated() {
                    let point = CGPoint(x: x(bin.frequency), y: y(bin.level))
                    if i == 0 { overlay.move(to: point) } else { overlay.addLine(to: point) }
                }
                context.stroke(overlay, with: .color(TraceStyle.color(index)),
                    style: StrokeStyle(lineWidth: 1.3, dash: TraceStyle.dash(index)))
            }
            guard !frame.bins.isEmpty else {
                context.draw(Text("Keine Messdaten").font(.caption).foregroundColor(muted), at: .init(x: size.width / 2, y: size.height / 2))
                return
            }
            var curve = Path()
            for (index, bin) in frame.bins.enumerated() {
                let point = CGPoint(x: x(bin.frequency), y: y(bin.level))
                if index == 0 { curve.move(to: point) } else { curve.addLine(to: point) }
            }
            var fill = curve
            fill.addLine(to: .init(x: x(20000), y: y(-90))); fill.addLine(to: .init(x: x(20), y: y(-90))); fill.closeSubpath()
            context.fill(fill, with: .linearGradient(.init(colors: [accent.opacity(0.23), accent.opacity(0.01)]), startPoint: .init(x: 0, y: 0), endPoint: .init(x: 0, y: height)))
            context.stroke(curve, with: .color(accent), lineWidth: 1.7)
        }
        }
        .accessibilityLabel("Frequenzspektrum von 20 Hertz bis 20 Kilohertz mit gespeicherten Vergleichskurven")
    }
}

private struct SpectrogramPlot: View {
    let frames: [SpectrumFrame]
    let depth: Int
    private struct RenderKey: Equatable {
        let timestamp: TimeInterval?
        let depth: Int
    }
    @State private var image: CGImage?
    var body: some View {
        GeometryReader { geometry in
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.none)
                    .frame(width: geometry.size.width, height: geometry.size.height)
            } else {
                ResonantPalette.background
            }
        }
        .task(id: RenderKey(timestamp: frames.last?.timestamp, depth: depth)) {
            let snapshot = frames
            let worker = Task.detached(priority: .utility) { SpectrogramRaster.image(frames: snapshot, depth: depth) }
            let next = await worker.value
            guard !Task.isCancelled else { return }
            image = next
        }
        .accessibilityLabel("Zeitverlauf. Neueste Daten oben, tiefe Frequenzen links, hohe Frequenzen rechts.")
    }
}

private struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(ResonantPalette.white)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(accent.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

private struct SpectrumCard: View {
    @Bindable var model: AppModel
    let traces: TraceStore
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Spektrum").font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(model.isLive ? "LIVE · dBFS" : "DEMO · dBFS").font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(muted)
            }
            if model.isLive {
                Picker("Geschwindigkeit", selection: $model.spectrumRate) {
                    ForEach(AppModel.spectrumRates, id: \.self) { rate in
                        Text("\(rate) Bilder/s").tag(rate)
                    }
                }
                .pickerStyle(.menu)
                .help("Wie oft die Live-Anzeige aktualisiert wird")
            }
            SpectrumPlot(frame: model.displayFrame, filters: model.filters, saved: traces.matching(model).enumerated().compactMap {
                traces.visibleIDs.contains($0.element.id) ? ($0.element, $0.offset) : nil
            }).frame(height: 220)
            HStack(spacing: 6) {
                Capsule().fill(accent).frame(width: 15, height: 2)
                Text(model.isLive ? "Messeingang · Vergleichskurven gestrichelt" : "Demo · Vergleichskurven gestrichelt").foregroundStyle(muted)
                Spacer()
                Text("20 Hz – 20 kHz").foregroundStyle(muted)
            }.font(.system(size: 10))
        }.card()
    }
}

private struct SpectrogramCard: View {
    @Bindable var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Zeitverlauf").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    depthPicker
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Zeitverlauf").font(.system(size: 13, weight: .semibold))
                    depthPicker
                }
            }
            HStack(spacing: 6) {
                VStack(alignment: .trailing) {
                    Text("Jetzt")
                    Spacer()
                    Text("−\(model.historyDepth) s")
                }
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(muted)
                .frame(width: 32, alignment: .trailing)
                SpectrogramPlot(frames: model.frames, depth: model.historyDepth)
                    .overlay {
                        GeometryReader { geometry in
                            Rectangle().fill(.red.opacity(0.7)).frame(width: 1)
                                .offset(x: geometry.size.width * log10(50) / 3)
                        }.allowsHitTesting(false).accessibilityHidden(true)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }.frame(height: 180)
            GeometryReader { geometry in
                let left: CGFloat = 38
                let width = max(0, geometry.size.width - left)
                Canvas { context, size in
                    for (frequency, label) in [(20.0, "20 Hz"), (100, "100"), (1000, "1 kHz"), (10000, "10k"), (20000, "20 kHz")] {
                        let x = left + width * log10(frequency / 20) / 3
                        context.draw(Text(label).font(.system(size: 9, design: .monospaced))
                            .foregroundColor(frequency == 1000 ? .red : muted), at: .init(x: x, y: 6),
                            anchor: frequency == 20 ? .leading : frequency == 20000 ? .trailing : .center)
                    }
                }
            }.frame(height: 12).accessibilityHidden(true)
            Text("Neue Messungen oben · dunkle Zeilen bei fehlenden Daten")
                .font(.system(size: 10)).foregroundStyle(muted)
        }.card()
    }
    private var depthPicker: some View {
        Picker("Verlaufstiefe", selection: $model.historyDepth) {
            ForEach(AppModel.historyDepths, id: \.self) { seconds in
                Text("\(seconds) Sekunden").tag(seconds)
            }
        }.pickerStyle(.menu).fixedSize()
    }

}

private struct SpectrumGrid: View {
    var body: some View {
        Canvas { context, size in
            let left: CGFloat = 31, bottom: CGFloat = 22
            let width = size.width - left - 8, height = size.height - bottom - 5
            func x(_ frequency: Double) -> CGFloat { left + CGFloat(log10(frequency / 20) / 3) * width }
            func y(_ level: Double) -> CGFloat { 5 + CGFloat(max(0, min(1, -level / 90))) * height }
            for level in stride(from: 0, through: -90, by: -15) {
                let py = y(Double(level))
                var path = Path(); path.move(to: .init(x: left, y: py)); path.addLine(to: .init(x: size.width - 8, y: py))
                context.stroke(path, with: .color(ResonantPalette.filter.opacity(0.65)), lineWidth: 1)
                context.draw(Text("\(level)").font(.system(size: 8, design: .monospaced)).foregroundColor(muted), at: .init(x: left - 7, y: py), anchor: .trailing)
            }
            for frequency in [20.0, 100, 1000, 10000, 20000] {
                let px = x(frequency)
                var path = Path(); path.move(to: .init(x: px, y: 5)); path.addLine(to: .init(x: px, y: height + 5))
                context.stroke(path, with: .color(frequency == 1000 ? .red.opacity(0.8) : ResonantPalette.filter.opacity(0.65)), lineWidth: frequency == 1000 ? 1.4 : 1)
                let label = frequency >= 1000 ? "\(Int(frequency / 1000))k" : "\(Int(frequency))"
                context.draw(Text(label).font(.system(size: 8, design: .monospaced)).foregroundColor(frequency == 1000 ? .red : muted), at: .init(x: px, y: size.height - 5), anchor: frequency == 20000 ? .trailing : .center)
            }
        }
    }
}
