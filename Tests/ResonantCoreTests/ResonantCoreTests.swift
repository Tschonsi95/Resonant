import Foundation
import ResonantCore

@MainActor
final class ResonantCoreTests {
    func testQuietSpectrumDoesNotProduceProposal() {
        var analyzer = PersistentPeakAnalyzer()
        let source = DemoSpectrumSource()
        for i in 0..<40 {
            XCTAssertNil(analyzer.analyze(source.frame(at: Double(i) / 10, routeID: "speech", filters: [], excitation: false), routeID: "speech", existing: []))
        }
    }
    func testPersistentPeakIsRequiredAndExistingBandIsNotDuplicated() {
        var analyzer = PersistentPeakAnalyzer()
        let source = DemoSpectrumSource()
        var proposal: FilterProposal?
        for i in 0..<20 {
            let result = analyzer.analyze(source.frame(at: Double(i) / 10, routeID: "speech", filters: [], excitation: true), routeID: "speech", existing: [])
            if i < 11 { XCTAssertNil(result) }
            proposal = result
        }
        XCTAssertNotNil(proposal)
        guard let proposal else { return }
        XCTAssertEqual(proposal.filter.frequency, 2500)
        XCTAssertEqual(proposal.routeID, "speech")
        XCTAssertNil(analyzer.analyze(source.frame(at: 3, routeID: "speech", filters: [proposal.filter], excitation: true), routeID: "speech", existing: [proposal.filter]))
        analyzer.reset()
        XCTAssertNil(analyzer.analyze(source.frame(at: 4, routeID: "speech", filters: [], excitation: true), routeID: "speech", existing: []))
    }
    func testInvalidSpectrumResetsAnalysis() {
        var analyzer = PersistentPeakAnalyzer()
        XCTAssertNil(analyzer.analyze(.init(timestamp: 0, bins: [.init(frequency: .nan, level: 0)]), routeID: "speech", existing: []))
    }
    func testCapabilitiesRejectUnsafeAndNonfiniteValues() {
        let capabilities = DeviceCapabilities.demo
        XCTAssertFalse(capabilities.accepts(.init(frequency: 2500, gain: 3, q: GraphicEQ31.q)))
        XCTAssertFalse(capabilities.accepts(.init(frequency: .nan, gain: -3, q: GraphicEQ31.q)))
        XCTAssertFalse(capabilities.accepts(.init(frequency: 2500, gain: -12, q: GraphicEQ31.q)))
        XCTAssertFalse(capabilities.accepts(.init(frequency: 2500, gain: -3, q: 50)))
    }
    @MainActor func testApplyUndoPreservesOtherFiltersAndRoutes() async throws {
        let device = SimulatedConsole()
        let first = EQFilter(frequency: 2500, gain: -3, q: GraphicEQ31.q)
        let second = EQFilter(frequency: 1250, gain: -2, q: GraphicEQ31.q)
        let afterFirst = try await device.apply(first, to: "speech", expected: [])
        _ = try await device.apply(second, to: "speech", expected: afterFirst)
        let afterUndo = try await device.remove(first, from: "speech")
        XCTAssertEqual(afterUndo, [second])
        XCTAssertEqual(try device.filters(on: "monitor"), [])
    }
    @MainActor func testStaleStateAndModifiedFilterCannotBeOverwritten() async throws {
        let device = SimulatedConsole()
        let first = EQFilter(frequency: 2500, gain: -3, q: GraphicEQ31.q)
        _ = try await device.apply(first, to: "speech", expected: [])
        do {
            _ = try await device.apply(.init(frequency: 1000, gain: -2, q: GraphicEQ31.q), to: "speech", expected: [])
            XCTFail("A stale state must be rejected")
        } catch DeviceError.stateChanged {}
        var modified = first; modified.gain = -4
        do {
            _ = try await device.remove(modified, from: "speech")
            XCTFail("A modified filter must be preserved")
        } catch DeviceError.stateChanged {}
        XCTAssertEqual(try device.filters(on: "speech"), [first])
    }
    @MainActor func testAll31BandsAndDuplicateProtection() async throws {
        let device = SimulatedConsole()
        XCTAssertEqual(GraphicEQ31.frequencies.count, 31)
        XCTAssertEqual(device.capabilities.maximumFilters, 31)
        for frequency in GraphicEQ31.frequencies {
            let current = try device.filters(on: "speech")
            _ = try await device.apply(.init(frequency: frequency, gain: -3, q: GraphicEQ31.q), to: "speech", expected: current)
        }
        XCTAssertEqual(try device.filters(on: "speech").count, 31)
        do {
            _ = try await device.apply(.init(frequency: 2500, gain: -3, q: GraphicEQ31.q), to: "speech", expected: try device.filters(on: "speech"))
            XCTFail("A fixed band cannot be allocated twice")
        } catch DeviceError.unsupportedFilter {}
    }
    func testFixedBandMappingAndRejection() {
        XCTAssertEqual(GraphicEQ31.nearest(to: 2496), 2500)
        XCTAssertEqual(GraphicEQ31.nearest(to: 1300), 1250)
        XCTAssertNil(GraphicEQ31.nearest(to: .nan))
        XCTAssertFalse(DeviceCapabilities.demo.accepts(.init(frequency: 2496, gain: -3, q: GraphicEQ31.q)))
        XCTAssertFalse(DeviceCapabilities.demo.accepts(.init(frequency: 2500, gain: -3, q: 10)))
    }
    func testMicrophoneTypesAndSystemCategoriesAreSeparate() throws {
        let catalog = WorkspaceCatalog()
        XCTAssertEqual(catalog.categories.filter { $0.kind == .feedback }.map(\.name), ["Headsets", "Handmikrofone", "Lavalier"])
        XCTAssertEqual(catalog.categories.filter { $0.kind == .system }.count, 4)
        XCTAssertEqual(catalog.workspaces.count, 0)
    }
    func testCreateRenameAndPersistWorkspaces() throws {
        var catalog = WorkspaceCatalog()
        let category = try catalog.addCategory(kind: .feedback, name: "  Grenzfläche  ")
        let first = try catalog.addWorkspace(categoryID: category.id, name: "  Sprecher 1  ")
        let second = try catalog.addWorkspace(categoryID: category.id, name: "Sprecher 2")
        XCTAssertFalse(first.id == second.id)
        XCTAssertEqual(first.name, "Sprecher 1")
        var renamed = first; renamed.name = "Vortrag"; renamed.output = "Bus 2"
        try catalog.update(renamed)
        try catalog.renameCategory(id: category.id, name: "Pultmikrofone")
        let restored = try JSONDecoder().decode(WorkspaceCatalog.self, from: JSONEncoder().encode(catalog))
        XCTAssertEqual(restored.workspaces.first?.name, "Vortrag")
        XCTAssertEqual(restored.workspaces.first?.output, "Bus 2")
        XCTAssertEqual(restored.workspaces.last?.id, second.id)
        XCTAssertEqual(restored.categories.last?.name, "Pultmikrofone")
    }
    func testInvalidWorkspaceNamesAndCategoriesAreRejected() throws {
        var catalog = WorkspaceCatalog()
        do {
            _ = try catalog.addCategory(kind: .feedback, name: "  ")
            XCTFail("Empty names must be rejected")
        } catch CatalogError.invalidName {}
        do {
            _ = try catalog.addWorkspace(categoryID: UUID(), name: "Sprecher")
            XCTFail("Missing categories must be rejected")
        } catch CatalogError.unknownCategory {}
    }
    func testLiveFFTAndLevel() {
        let sampleRate = 48000.0
        let signal = (0..<16384).map { Float(0.5 * sin(2 * .pi * 1000 * Double($0) / sampleRate)) }
        let frame = AudioAnalysis.spectrum(samples: signal, sampleRate: sampleRate, timestamp: 1)
        XCTAssertNotNil(frame)
        let peak = frame!.bins.max { $0.level < $1.level }!
        XCTAssertEqual(peak.frequency, 1000, accuracy: 50)
        XCTAssertEqual(peak.level, -6.02, accuracy: 3)
        XCTAssertEqual(AudioAnalysis.rmsDBFS(signal), -9.03, accuracy: 0.1)
        XCTAssertNil(AudioAnalysis.spectrum(samples: [], sampleRate: sampleRate, timestamp: 0))
    }
    func testDelaySignAndPolarity() {
        var oscillator = SignalOscillator()
        let reference = (0..<16384).map { _ in oscillator.next(waveform: .whiteNoise, frequency: 1000, sampleRate: 48000) * 0.2 }
        let delayed = Array(repeating: Float(0), count: 480) + Array(reference.dropLast(480))
        let positive = AudioAnalysis.delay(reference: reference, measurement: delayed, sampleRate: 48000)
        XCTAssertNotNil(positive)
        XCTAssertEqual(positive!.milliseconds, 10, accuracy: 0.03)
        let negative = AudioAnalysis.delay(reference: delayed, measurement: reference, sampleRate: 48000)
        XCTAssertNotNil(negative)
        XCTAssertEqual(negative!.milliseconds, -10, accuracy: 0.03)
        let inverted = AudioAnalysis.delay(reference: reference, measurement: delayed.map { -$0 }, sampleRate: 48000)
        XCTAssertEqual(inverted?.inverted, true)
        var pink = SignalOscillator()
        let pinkReference = (0..<16384).map { _ in pink.next(waveform: .pinkNoise, frequency: 1000, sampleRate: 48000) * 0.2 }
        let pinkDelayed = Array(repeating: Float(0), count: 480) + Array(pinkReference.dropLast(480))
        let pinkEstimate = AudioAnalysis.delay(reference: pinkReference, measurement: pinkDelayed, sampleRate: 48000)
        XCTAssertNotNil(pinkEstimate)
        XCTAssertEqual(pinkEstimate!.milliseconds, 10, accuracy: 0.03)
    }
    func testAmbiguousAndMissingSignalsDoNotReportDelay() {
        let silence = Array(repeating: Float(0), count: 16384)
        XCTAssertNil(AudioAnalysis.delay(reference: silence, measurement: silence, sampleRate: 48000))
        let tone = (0..<16384).map { Float(0.2 * sin(2 * .pi * 1000 * Double($0) / 48000)) }
        XCTAssertNil(AudioAnalysis.delay(reference: tone, measurement: tone, sampleRate: 48000))
        var oscillator = SignalOscillator()
        let first = (0..<16384).map { _ in oscillator.next(waveform: .whiteNoise, frequency: 1000, sampleRate: 48000) * 0.2 }
        let second = (0..<16384).map { _ in oscillator.next(waveform: .whiteNoise, frequency: 1000, sampleRate: 48000) * 0.2 }
        XCTAssertNil(AudioAnalysis.delay(reference: first, measurement: second, sampleRate: 48000))
    }
    func testDelayPlanningNeverUsesNegativeValues() {
        XCTAssertEqual(DelayAlignment.additionalDelay(earlier: 5, target: 12), 7)
        XCTAssertNil(DelayAlignment.additionalDelay(earlier: 12, target: 5))
        XCTAssertNil(DelayAlignment.additionalDelay(earlier: .nan, target: 5))
    }
    func testGeneratorIsFiniteAndBounded() {
        for waveform in GeneratorWaveform.allCases {
            var oscillator = SignalOscillator()
            let samples = (0..<48000).map { _ in oscillator.next(waveform: waveform, frequency: 1000, sampleRate: 48000) }
            XCTAssertFalse(samples.contains { !$0.isFinite || abs($0) > 1 })
            XCTAssertFalse(samples.allSatisfy { $0 == 0 })
        }
    }
    func testAudioAssignmentsSurviveSerialization() throws {
        var catalog = WorkspaceCatalog()
        var item = try catalog.addWorkspace(categoryID: catalog.categories[0].id, name: "Test")
        item.audioDeviceUID = "device-test"; item.measurementChannel = 3; item.referenceChannel = 1; item.plannedDelayMS = 12.5; item.referenceDelayMS = 7.5
        try catalog.update(item)
        let restored = try JSONDecoder().decode(WorkspaceCatalog.self, from: JSONEncoder().encode(catalog))
        XCTAssertEqual(restored.workspaces.first?.audioDeviceUID, "device-test")
        XCTAssertEqual(restored.workspaces.first?.measurementChannel, 3)
        XCTAssertEqual(restored.workspaces.first?.plannedDelayMS, 12.5)
        XCTAssertEqual(restored.workspaces.first?.referenceDelayMS, 7.5)
    }
    func testExportRetainsSimulationFlagAndRoute() throws {
        let export = MeasurementExport(route: SignalRoute.demo[0], frame: .init(timestamp: 1, bins: []), filters: [], history: [])
        let decoded = try JSONDecoder().decode(MeasurementExport.self, from: JSONEncoder().encode(export))
        XCTAssertEqual(decoded.mode, "simulation")
        XCTAssertEqual(decoded.route.id, "speech")
        XCTAssertEqual(decoded.schemaVersion, 5)
        XCTAssertEqual(decoded.bandFrequencies.count, 31)
        XCTAssertEqual(decoded.bandGains, Array(repeating: 0.0, count: 31))
    }
}

// Runs with the Command Line Tools, without XCTest or a full Xcode installation.
private func XCTAssertNil<T>(_ value: T?, file: StaticString = #file, line: UInt = #line) {
    precondition(value == nil, "Expected nil", file: file, line: line)
}
private func XCTAssertNotNil<T>(_ value: T?, file: StaticString = #file, line: UInt = #line) {
    precondition(value != nil, "Expected a value", file: file, line: line)
}
private func XCTAssertFalse(_ value: Bool, file: StaticString = #file, line: UInt = #line) {
    precondition(!value, "Expected false", file: file, line: line)
}
private func XCTAssertEqual<T: Equatable>(_ lhs: T, _ rhs: T, file: StaticString = #file, line: UInt = #line) {
    precondition(lhs == rhs, "Values differ", file: file, line: line)
}
private func XCTAssertEqual(_ lhs: Double, _ rhs: Double, accuracy: Double, file: StaticString = #file, line: UInt = #line) {
    precondition(abs(lhs - rhs) <= accuracy, "Outside tolerance", file: file, line: line)
}
private func XCTFail(_ message: String, file: StaticString = #file, line: UInt = #line) {
    preconditionFailure(message, file: file, line: line)
}

@main struct CoreChecks {
    @MainActor static func main() async throws {
        let suite = ResonantCoreTests()
        suite.testQuietSpectrumDoesNotProduceProposal()
        suite.testPersistentPeakIsRequiredAndExistingBandIsNotDuplicated()
        suite.testInvalidSpectrumResetsAnalysis()
        suite.testCapabilitiesRejectUnsafeAndNonfiniteValues()
        try await suite.testApplyUndoPreservesOtherFiltersAndRoutes()
        try await suite.testStaleStateAndModifiedFilterCannotBeOverwritten()
        try await suite.testAll31BandsAndDuplicateProtection()
        suite.testFixedBandMappingAndRejection()
        try suite.testExportRetainsSimulationFlagAndRoute()
        try suite.testMicrophoneTypesAndSystemCategoriesAreSeparate()
        try suite.testCreateRenameAndPersistWorkspaces()
        try suite.testInvalidWorkspaceNamesAndCategoriesAreRejected()
        suite.testLiveFFTAndLevel()
        suite.testDelaySignAndPolarity()
        suite.testAmbiguousAndMissingSignalsDoNotReportDelay()
        suite.testDelayPlanningNeverUsesNegativeValues()
        suite.testGeneratorIsFiniteAndBounded()
        try suite.testAudioAssignmentsSurviveSerialization()
        try checkTransfersAndTraces()
        checkInputCaptureBuffer()
        try await checkGeneratorRenderThread()
        print("18/18 Kernprüfungen erfolgreich: Analyse, Grenzen, Zustand, Rücknahme, Export.")
    }
}
