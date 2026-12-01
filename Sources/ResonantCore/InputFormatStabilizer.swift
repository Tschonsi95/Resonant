import Foundation

/// A device switch may complete before AVAudioEngine refreshes its cached client format.
/// Require three consecutive stable observations before accepting an input format.
/// The native format is selected first; the graph is then connected explicitly in that format.
public struct InputFormatStabilizer: Sendable {
    private var matches = 0
    private var previousRate = 0.0
    private var previousChannels = 0
    public init() {}
    public mutating func observe(nominalRate: Double, hardwareRate: Double, clientRate: Double,
                                 hardwareChannels: Int, clientChannels: Int, floatNonInterleaved: Bool) -> Bool {
        guard nominalRate.isFinite, hardwareRate.isFinite, clientRate.isFinite,
              nominalRate > 0, hardwareRate > 0, clientRate > 0,
              abs(hardwareRate - nominalRate) < 1, abs(clientRate - hardwareRate) < 1,
              hardwareChannels > 0, clientChannels == hardwareChannels, floatNonInterleaved else {
            matches = 0; return false
        }
        if abs(clientRate - previousRate) >= 1 || clientChannels != previousChannels { matches = 0 }
        previousRate = clientRate; previousChannels = clientChannels
        matches += 1
        return matches >= 3
    }
}
