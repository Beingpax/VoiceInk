import Foundation
import Testing
@testable import VoiceInk

struct CohereEngineTests {
    @Test func unsupportedMacsAlwaysUseTheStandardEngine() {
        #expect(CohereMetalSupport.resolveEngine(
            stored: .gpu, gpuSupported: false, gpuInstalled: true, standardInstalled: false
        ) == .standard)
    }

    @Test func installedStandardModelsKeepTheirEngineUntilUpgraded() {
        #expect(CohereMetalSupport.resolveEngine(
            stored: nil, gpuSupported: true, gpuInstalled: false, standardInstalled: true
        ) == .standard)
        #expect(CohereMetalSupport.resolveEngine(
            stored: nil, gpuSupported: true, gpuInstalled: true, standardInstalled: true
        ) == .gpu)
        #expect(CohereMetalSupport.resolveEngine(
            stored: nil, gpuSupported: true, gpuInstalled: false, standardInstalled: false
        ) == .gpu)
    }

    @Test func aStoredChoiceWinsOverInstalledFiles() {
        #expect(CohereMetalSupport.resolveEngine(
            stored: .standard, gpuSupported: true, gpuInstalled: true, standardInstalled: true
        ) == .standard)
    }
}
