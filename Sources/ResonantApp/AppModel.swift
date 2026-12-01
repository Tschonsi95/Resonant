import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ResonantCore

@MainActor @Observable
final class AppModel {
    var workspace: MeasurementWorkspace
    let kind: WorkspaceKind
    let audio: AudioHub
    private(set) var transferFrame: TransferFrame?
    var referenceDelayMS: Double {
        guard let value = workspace.referenceDelayMS, value.isFinite, (-100...100).contains(value) else { return 0 }
        return value
    }
    @ObservationIgnored private var transferRevision = UUID()
    @ObservationIgnored private var demoSystemFrame: SpectrumFrame?
    private(set) var measuredDelay: DelayEstimate?
    private(set) var signalLevel = -120.0
    private(set) var clipping = false
    private(set) var liveSampleRate = 0.0
    private(set) var receivedLiveData = false
    private(set) var inputGap = false
    private(set) var hasSilentInput = false
    @ObservationIgnored private var gapSince: TimeInterval?
    @ObservationIgnored private var silenceSince: TimeInterval?
    @ObservationIgnored private var lastSmoothTimestamp: TimeInterval?
    static let spectrumRates = [10, 20, 30]
    static let historyDepths = [5, 10, 20, 30]
    var spectrumRate: Int {
        get { workspace.spectrumUpdatesPerSecond.flatMap { Self.spectrumRates.contains($0) ? $0 : nil } ?? 20 }
        set { workspace.spectrumUpdatesPerSecond = newValue }
    }
    var historyDepth: Int {
        get { workspace.spectrogramDepthSeconds.flatMap { Self.historyDepths.contains($0) ? $0 : nil } ?? 10 }
        set { workspace.spectrogramDepthSeconds = newValue }
    }
    @ObservationIgnored private var capturingUID: String?
    @ObservationIgnored private var analysisGeneration = UUID()
    @ObservationIgnored private var processing = false
    @ObservationIgnored private var lastSequence: UInt64 = 0
    var isLive: Bool { !(workspace.audioDeviceUID ?? "").isEmpty }
    var inputDevice: MacAudioDevice? { audio.device(workspace.audioDeviceUID) }
    var measurementChannel: Int { workspace.measurementChannel ?? 1 }
    var referenceChannel: Int { workspace.referenceChannel ?? 2 }
    var inputReady: Bool {
        guard isLive else { return true }
        return inputDevice.map { (1...max(1, $0.inputChannels)).contains(measurementChannel) && $0.inputChannels > 0 } ?? false
    }
    var selectedRouteID: String { workspace.id.uuidString }
    private(set) var running = false
    private(set) var excitation = false
    private(set) var busy = false
    private(set) var frames: [SpectrumFrame] = []
    private(set) var currentFrame = SpectrumFrame(timestamp: 0, bins: [])
    private(set) var displayFrame = SpectrumFrame(timestamp: 0, bins: [])
    private(set) var filters: [EQFilter] = []
    private(set) var proposal: FilterProposal?
    private(set) var history: [ChangeRecord] = []
    @ObservationIgnored private var elapsed: TimeInterval = 0
    @ObservationIgnored private var lastTick: TimeInterval = 0
    var errorMessage: String?
    var notice = "Bereit. Starte die Demo-Messung."
    @ObservationIgnored private let device: any ConsoleDevice
    @ObservationIgnored private let source: any SpectrumSource
    @ObservationIgnored private var analyzer = PersistentPeakAnalyzer()
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var dismissedFrequency: Double?

    init(workspace: MeasurementWorkspace, kind: WorkspaceKind, audio: AudioHub, source: any SpectrumSource = DemoSpectrumSource()) {
        self.workspace = workspace; self.kind = kind; self.audio = audio
        self.device = SimulatedConsole(routes: [workspace.route]); self.source = source
        frames = [source.frame(at: 0, routeID: workspace.id.uuidString, filters: [], excitation: false)]
        if kind == .system {
            demoSystemFrame = AudioAnalysis.spectrum(samples: TransferAnalysis.demoSignals().measurement, sampleRate: 48000, timestamp: 0)
            if !isLive {
                transferFrame = TransferAnalysis.demo(compensationMS: referenceDelayMS)
                if let demoSystemFrame { frames = [demoSystemFrame] }
            }
        }
        if isLive { frames = [] }
        currentFrame = frames.last ?? currentFrame
        displayFrame = currentFrame
    }
    var route: SignalRoute { workspace.route }
    var deviceName: String { device.name }
    var filterLimit: Int { device.capabilities.maximumFilters }
    var routeHistory: [ChangeRecord] { history.filter { $0.routeID == selectedRouteID }.reversed() }
    var canUndo: Bool { history.contains { $0.routeID == selectedRouteID && !$0.undone } }

    func pause() { stop() }
    func audioConfigurationChanged() {
        stop(); audio.timings.removeValue(forKey: workspace.id)
        frames = !isLive && kind == .system ? [demoSystemFrame ?? .init(timestamp: 0, bins: [])] : [.init(timestamp: 0, bins: [])]
        currentFrame = frames.last ?? .init(timestamp: 0, bins: [])
        displayFrame = currentFrame; elapsed = 0
        inputGap = false; hasSilentInput = false
        measuredDelay = nil; receivedLiveData = false; signalLevel = -120; clipping = false
        workspace.referenceDelayMS = 0; transferRevision = UUID()
        transferFrame = kind == .system && !isLive ? TransferAnalysis.demo() : nil
        notice = isLive ? "Audioquelle gewählt. Über Start wird der Audioeingang geöffnet." : "Demo-Modus gewählt."
    }
    func toggleRunning() async {
        if running { stop(); notice = "Messung pausiert."; return }
        guard !busy, inputReady else { errorMessage = "Bitte ein verfügbares Eingangsgerät und einen gültigen Kanal wählen."; return }
        busy = true; defer { busy = false }
        let token = UUID(); analysisGeneration = token
        if isLive, let uid = workspace.audioDeviceUID {
            do { try await audio.acquire(uid: uid, user: workspace.id) }
            catch {
                errorMessage = error.localizedDescription
                notice = "Audioeingang konnte nicht starten: " + error.localizedDescription
                return
            }
            guard analysisGeneration == token else { audio.release(uid: uid, user: workspace.id); return }
            capturingUID = uid
        }
        running = true; analyzer.reset()
        inputGap = false; hasSilentInput = false; gapSince = nil; silenceSince = nil; lastSmoothTimestamp = nil
        lastTick = ProcessInfo.processInfo.systemUptime
        if isLive { transferFrame = nil; receivedLiveData = false; measuredDelay = nil }
        notice = isLive ? "Audioeingang aktiv. Es wird kein Eingangssignal an Ausgänge weitergeleitet."
            : (kind == .system ? "Demo läuft. Synthetische Systemmessung ohne Audioausgabe." : "Demo läuft. Testpeak kann eingeschaltet werden.")
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let interval = self?.updateInterval else { break }
                do { try await Task.sleep(for: interval) } catch { break }
                guard !Task.isCancelled else { break }
                self?.tick()
            }
        }
    }
    private var updateInterval: Duration { isLive ? .seconds(1.0 / Double(spectrumRate)) : .milliseconds(200) }
    private func stop() {
        running = false; timerTask?.cancel(); timerTask = nil; analyzer.reset()
        analysisGeneration = UUID(); processing = false; lastSequence = 0; proposal = nil
        audio.release(uid: capturingUID, user: workspace.id); capturingUID = nil
    }
    func rememberTiming() {
        guard running, isLive, !inputGap, let measuredDelay, let uid = workspace.audioDeviceUID else { return }
        audio.timings[workspace.id] = .init(id: workspace.id, name: workspace.name, deviceUID: uid,
            referenceChannel: referenceChannel, sampleRate: liveSampleRate,
            milliseconds: measuredDelay.milliseconds, correlation: measuredDelay.correlation)
        notice = "Laufzeit als Vergleichspunkt für dieses Fenster gemerkt."
    }
    var comparableTimings: [SourceTiming] {
        audio.timings.values.filter { $0.id != workspace.id && $0.deviceUID == workspace.audioDeviceUID
            && $0.referenceChannel == referenceChannel && $0.sampleRate == liveSampleRate }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func additionalDelay(to id: UUID?) -> Double? {
        guard let id, let current = measuredDelay, let target = comparableTimings.first(where: { $0.id == id }) else { return nil }
        return DelayAlignment.additionalDelay(earlier: current.milliseconds, target: target.milliseconds)
    }
    private func analyzeLive() {
        guard let uid = capturingUID, audio.isCapturing(uid) else {
            let reason = capturingUID.flatMap { audio.interruptions[$0] }
            stop(); measuredDelay = nil; receivedLiveData = false; transferFrame = nil
            notice = reason ?? "Audioaufnahme wurde vom System beendet. Bitte die Messung erneut starten."; return
        }
        guard !processing else { return }
        let calculateDelay = kind == .system && measurementChannel != referenceChannel
            && referenceChannel <= (inputDevice?.inputChannels ?? 0)
        guard let pair = audio.samples(uid: uid, measurement: measurementChannel,
            reference: calculateDelay ? referenceChannel : measurementChannel),
            ProcessInfo.processInfo.systemUptime - pair.lastWrite < 0.25 else {
            silenceSince = nil
            registerInputGap(at: elapsed)
            return
        }
        guard pair.sequence != lastSequence else { return }
        lastSequence = pair.sequence; processing = true
        let token = analysisGeneration, time = elapsed
        let compensation = referenceDelayMS, revision = transferRevision
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                guard !pair.measurement.suffix(4096).allSatisfy({ $0 == 0 }) else {
                    return (nil as SpectrumFrame?, nil as DelayEstimate?, -120.0, false, nil as TransferFrame?, true)
                }
                let frame = AudioAnalysis.spectrum(samples: pair.measurement, sampleRate: pair.sampleRate, timestamp: time)
                let clipped = pair.measurement.contains { abs($0) >= 0.999 } || (calculateDelay && pair.reference.contains { abs($0) >= 0.999 })
                let delay = calculateDelay && !clipped ? AudioAnalysis.delay(reference: pair.reference, measurement: pair.measurement, sampleRate: pair.sampleRate) : nil
                let transfer = calculateDelay && !clipped ? TransferAnalysis.measure(reference: pair.reference,
                    measurement: pair.measurement, sampleRate: pair.sampleRate, compensationMS: compensation) : nil
                return (frame, delay, AudioAnalysis.rmsDBFS(pair.measurement), clipped, transfer,
                        false)
            }.value
            guard let self, self.running, self.analysisGeneration == token else { return }
            self.processing = false
            if result.5 {
                let since = self.silenceSince ?? time
                self.silenceSince = since
                if time - since >= 3 { self.hasSilentInput = true }
                self.registerInputGap(at: time)
                return
            }
            self.silenceSince = nil
            guard let frame = result.0 else { self.registerInputGap(at: time); return }
            self.gapSince = nil
            if self.inputGap { self.inputGap = false }
            if self.hasSilentInput { self.hasSilentInput = false }
            let dt = self.lastSmoothTimestamp.map { min(0.1, max(0, time - $0)) } ?? 1
            let alpha = 1 - exp(-dt / 0.085)
            self.signalLevel += (result.2 - self.signalLevel) * alpha
            self.publish(frame, smoothing: alpha)
            self.lastSmoothTimestamp = time
            if !self.receivedLiveData { self.receivedLiveData = true }
            self.measuredDelay = result.1
            self.clipping = result.3
            self.liveSampleRate = pair.sampleRate
            if revision == self.transferRevision { self.transferFrame = result.4 }
        }
    }
    func setReferenceDelay(_ value: Double) {
        guard value.isFinite, (-100...100).contains(value) else { return }
        workspace.referenceDelayMS = value; transferRevision = UUID(); transferFrame = nil
        if !isLive && kind == .system { transferFrame = TransferAnalysis.demo(compensationMS: value) }
        // Re-analyze the current pair after a compensation change, even if no new callback arrived.
        lastSequence = 0
    }
    var canSaveTrace: Bool { !currentFrame.bins.isEmpty && (!isLive || (receivedLiveData && !inputGap && !clipping)) }
    func captureTrace(name: String) -> SavedTrace? {
        guard canSaveTrace else { errorMessage = "Zuerst eine gültige, nicht übersteuerte Messung aufnehmen."; return nil }
        do {
            return try SavedTrace(name: name, workspace: workspace, purpose: kind,
                mode: isLive ? "live" : "simulation", deviceName: inputDevice?.name ?? "Synthetische Demo",
                sampleRate: isLive ? liveSampleRate : 48000, spectrum: currentFrame,
                transfer: transferFrame)
        } catch { errorMessage = error.localizedDescription; return nil }
    }
    func setExcitation(_ value: Bool) {
        guard !isLive, kind == .feedback, running, !busy else { return }
        excitation = value; proposal = nil; dismissedFrequency = nil; analyzer.reset()
        notice = value ? "Testpeak aktiv. Die Demo prüft seine Beständigkeit." : "Testpeak ausgeschaltet."
    }
    private func registerInputGap(at time: TimeInterval) {
        let since = gapSince ?? time
        gapSince = since
        appendHistory(.init(timestamp: time, bins: []))
        guard time - since >= 0.25, !inputGap else { return }
        inputGap = true
        measuredDelay = nil
        transferFrame = nil
    }
    private func publish(_ frame: SpectrumFrame, smoothing: Double = 1) {
        currentFrame = frame
        if smoothing < 0.999, displayFrame.bins.count == frame.bins.count {
            let bins = zip(displayFrame.bins, frame.bins).map { old, new in
                SpectrumBin(frequency: new.frequency, level: old.level + (new.level - old.level) * smoothing)
            }
            displayFrame = .init(timestamp: frame.timestamp, bins: bins)
        } else {
            displayFrame = frame
        }
        appendHistory(frame)
    }
    private func appendHistory(_ frame: SpectrumFrame) {
        // Keep one row per 200 ms. The plot uses the timestamps to show real gaps.
        guard frames.last.map({ Int(frame.timestamp * 5) > Int($0.timestamp * 5) }) ?? true else { return }
        frames.append(frame)
        if frames.count > 150 { frames.removeFirst(frames.count - 150) }
    }
    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        elapsed += now - lastTick; lastTick = now
        if isLive { analyzeLive(); return }
        var frame = kind == .system ? (demoSystemFrame ?? source.frame(at: elapsed, routeID: selectedRouteID, filters: filters, excitation: excitation))
            : source.frame(at: elapsed, routeID: selectedRouteID, filters: filters, excitation: excitation)
        frame.timestamp = elapsed
        publish(frame)
        guard kind == .feedback, !busy else { return }
        let candidate = analyzer.analyze(frame, routeID: selectedRouteID, existing: filters)
        if let candidate, filters.count < filterLimit {
            if let dismissedFrequency, abs(log2(candidate.filter.frequency / dismissedFrequency)) < 0.15 { return }
            proposal = candidate
        } else { proposal = nil }
    }
    func dismissProposal() {
        dismissedFrequency = proposal?.filter.frequency; proposal = nil
        notice = "Vorschlag verworfen. Testpeak aus- und einschalten, um erneut zu prüfen."
    }
    func applyProposal() async {
        guard !isLive, kind == .feedback, !busy, let proposal, proposal.routeID == selectedRouteID else { return }
        busy = true; defer { busy = false }
        do {
            filters = try await device.apply(proposal.filter, to: proposal.routeID, expected: filters)
            history.append(.init(routeID: proposal.routeID, filter: proposal.filter))
            self.proposal = nil; analyzer.reset()
            notice = "Filter im simulierten Pult übernommen. Keine echte Hardware verändert."
        } catch { errorMessage = error.localizedDescription }
    }
    func undo() async {
        guard !busy, let index = history.lastIndex(where: { $0.routeID == selectedRouteID && !$0.undone }) else { return }
        busy = true; defer { busy = false }
        do {
            filters = try await device.remove(history[index].filter, from: selectedRouteID)
            history[index].undone = true; analyzer.reset(); proposal = nil; dismissedFrequency = nil
            notice = "Letzten Filter auf diesem Signalweg zurückgenommen."
        } catch { errorMessage = error.localizedDescription }
    }
    func exportMeasurement() {
        guard !isLive || (receivedLiveData && !inputGap) else {
            errorMessage = "Es liegen gerade keine gültigen Live-Daten vor."; return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Resonant-\(selectedRouteID).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let document = MeasurementExport(route: route, frame: currentFrame, filters: filters,
                history: history.filter { $0.routeID == selectedRouteID }, purpose: kind.rawValue,
                mode: isLive ? "live" : "simulation", audioDeviceUID: workspace.audioDeviceUID,
                measurementChannel: measurementChannel, referenceChannel: referenceChannel,
                measuredDelay: measuredDelay, plannedDelayMS: workspace.plannedDelayMS, transfer: transferFrame)
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(document).write(to: url, options: .atomic)
            notice = "Messung als JSON exportiert."
        } catch { errorMessage = error.localizedDescription }
    }
}
