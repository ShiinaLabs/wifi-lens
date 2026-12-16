import Foundation
import Testing

@testable import WiFiLensCore

@Suite @MainActor struct SpectrumHeatmapRenderCoordinatorTests {
    @Test func newerRequestReplacesOldResultWithoutPublishingLateWork() async throws {
        let backend = DelayedHeatmapBackend(delayNanoseconds: 20_000_000)
        let worker = SpectrumHeatmapRenderWorker(
            factory: SpectrumHeatmapComputeBackendFactory { backend }
        )
        let coordinator = SpectrumHeatmapRenderCoordinator(worker: worker)
        let first = makeKey(marker: 1)
        let second = makeKey(marker: 2)

        coordinator.request(first)
        try await waitUntil { coordinator.result?.key == first }
        coordinator.request(second)

        #expect(coordinator.isRendering)
        #expect(coordinator.result?.key == first)

        try await waitUntil { coordinator.result?.key == second }
        #expect(coordinator.result?.raster.values.first == 2)
    }

    @Test func returningToTheDisplayedScanCancelsAnInterveningRequest() async throws {
        let backend = DelayedHeatmapBackend(delayNanoseconds: 20_000_000)
        let worker = SpectrumHeatmapRenderWorker(
            factory: SpectrumHeatmapComputeBackendFactory { backend }
        )
        let coordinator = SpectrumHeatmapRenderCoordinator(worker: worker)
        let first = makeKey(marker: 1)
        let second = makeKey(marker: 2)
        coordinator.request(first)
        try await waitUntil { coordinator.result?.key == first }

        coordinator.request(second)
        coordinator.request(first)
        #expect(!coordinator.isRendering)

        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(coordinator.result?.key == first)
    }

    @Test func oldImageIsOnlyUsableWithCompatibleAxes() {
        let first = makeKey(marker: 1)
        let nextScan = makeKey(marker: 2)
        let newScale = SpectrumHeatmapRenderKey(
            model: first.model, domain: first.domain, rssiRange: -100...(-20), resolution: first.resolution
        )
        #expect(first.canDisplayWhileRendering(nextScan))
        #expect(!first.canDisplayWhileRendering(newScale))
    }

    @Test func newFocusAndClearNeverDisplayAStaleSelection() async throws {
        let backend = DelayedHeatmapBackend(delayNanoseconds: 20_000_000)
        let worker = SpectrumHeatmapRenderWorker(factory: SpectrumHeatmapComputeBackendFactory { backend })
        let coordinator = SpectrumHeatmapRenderCoordinator(worker: worker)
        let all = makeKey(marker: 1)
        let first = makeKey(marker: 1, selectedID: "same-channel-ap-a")
        let otherAP = makeKey(marker: 1, selectedID: "same-channel-ap-b")
        let differentSpan = makeKey(marker: 2, selectedID: "same-channel-ap-b")

        coordinator.request(all)
        try await waitUntil { coordinator.result?.key == all }
        #expect(!all.canDisplayWhileRendering(first))
        #expect(!first.canDisplayWhileRendering(otherAP))
        #expect(!otherAP.canDisplayWhileRendering(all))
        #expect(!otherAP.canDisplayWhileRendering(differentSpan))

        coordinator.request(first)
        coordinator.request(otherAP)
        try await waitUntil { coordinator.result?.key == otherAP }
        coordinator.request(first)
        coordinator.request(all)
        try await waitUntil { coordinator.result?.key == all }
        try await Task.sleep(nanoseconds: 40_000_000)
        #expect(coordinator.result?.key == all)
        #expect(!coordinator.isRendering)
    }

    private func makeKey(marker: Int, selectedID: String? = nil) -> SpectrumHeatmapRenderKey {
        let envelope = SpectrumHeatmapEnvelope(
            leftX: Double(marker), rightX: Double(marker + 1), peakRSSI: -50, baselineRSSI: -100)
        let focus = selectedID.map { SpectrumHeatmapModel.Focus(networkID: $0, envelopes: [envelope]) }
        return SpectrumHeatmapRenderKey(
            model: SpectrumHeatmapModel(
                band: .band24GHz, channels: [marker], envelopes: focus == nil ? [envelope] : [], focus: focus),
            domain: SpectrumHeatmapChannelDomain(minChannelCoordinate: 1, maxChannelCoordinate: 16),
            rssiRange: -100...(-30),
            resolution: SpectrumHeatmapResolution(width: 4, height: 4)
        )
    }

    private func waitUntil(
        _ condition: @escaping @MainActor () -> Bool
    ) async throws {
        for _ in 0..<100 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        Issue.record("Timed out waiting for heatmap render")
    }
}

private struct DelayedHeatmapBackend: SpectrumHeatmapComputeBackend, Sendable {
    let kind: SpectrumHeatmapBackendKind = .cpu
    let delayNanoseconds: UInt64

    func compute(_ input: SpectrumHeatmapComputeInput) async throws -> SpectrumHeatmapRaster {
        // Deliberately ignore cancellation so the coordinator must reject the
        // late first result by key rather than relying only on task timing.
        try? await Task.sleep(nanoseconds: delayNanoseconds)
        let marker = Float(input.modelMarker)
        return SpectrumHeatmapRaster(
            width: input.resolution.width,
            height: input.resolution.height,
            values: Array(repeating: marker, count: input.resolution.storageCount)
        )
    }
}

extension SpectrumHeatmapComputeInput {
    fileprivate var modelMarker: Int {
        Int(envelopes.first?.leftX ?? 0)
    }
}
