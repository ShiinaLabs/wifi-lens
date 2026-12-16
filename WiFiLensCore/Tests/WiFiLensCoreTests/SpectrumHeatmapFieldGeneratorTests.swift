import CoreGraphics
import Foundation
import Testing

@testable import WiFiLensCore

@Suite struct SpectrumHeatmapFieldGeneratorTests {
    private let generator = CPUHeatmapFieldGenerator()
    private let resolution = SpectrumHeatmapResolution(width: 640, height: 256)
    private let rssiRange = (-100.0)...(-30.0)

    private var singleRegionDomain: SpectrumHeatmapChannelDomain {
        SpectrumHeatmapChannelDomain(minChannelCoordinate: 1, maxChannelCoordinate: 9)
    }

    private func envelope(
        lower: Double = 3,
        upper: Double = 7,
        peakRSSI: Double = -50,
        baselineRSSI: Double = -100, controlX: Double? = nil
    ) -> SpectrumHeatmapEnvelope {
        SpectrumHeatmapEnvelope(
            leftX: lower,
            rightX: upper,
            peakRSSI: peakRSSI,
            baselineRSSI: baselineRSSI, controlX: controlX
        )
    }

    private func pixel(
        forChannel channel: Double,
        rssi: Double,
        domain: SpectrumHeatmapChannelDomain = SpectrumHeatmapChannelDomain(
            minChannelCoordinate: 1,
            maxChannelCoordinate: 9
        )
    ) -> (x: Int, y: Int) {
        let rect = CGRect(x: 0, y: 0, width: resolution.width, height: resolution.height)
        let x = Int(
            (SpectrumHeatmapLayout.xPosition(forChannelCoordinate: channel, domain: domain, in: rect)! - 0.5).rounded())
        let y = Int((SpectrumHeatmapLayout.yPosition(forRSSI: rssi, in: rect, rssiRange: rssiRange)! - 0.5).rounded())
        return (
            min(max(0, x), resolution.width - 1),
            min(max(0, y), resolution.height - 1)
        )
    }

    @Test func producesExactFloat32StorageAndBoundsSafeReads() {
        let raster = generator.generate(
            envelopes: [],
            domain: singleRegionDomain,
            rssiRange: rssiRange,
            resolution: resolution
        )

        #expect(raster.width == 640)
        #expect(raster.height == 256)
        #expect(raster.values.count == 640 * 256)
        #expect(raster.value(x: -1, y: 0) == 0)
        #expect(raster.value(x: 640, y: 0) == 0)
        #expect(raster.value(x: 0, y: -1) == 0)
        #expect(raster.value(x: 0, y: 256) == 0)
    }

    @Test func rasterConvertsToOneRGBAImageAtItsNativeResolution() {
        let raster = SpectrumHeatmapRaster(width: 2, height: 3, values: [0, 0.25, 0.5, 0.75, 1, 0])
        let image = SpectrumHeatmapRasterizer.cgImage(for: raster) { intensity in
            SpectrumHeatmapRGB(red: Double(intensity), green: 0, blue: 0)
        }

        #expect(image?.width == 2)
        #expect(image?.height == 3)
    }

    @Test func overflowedDimensionsAreSanitizedBeforeBoundsChecks() {
        let raster = SpectrumHeatmapRaster(width: Int.max, height: 2, values: [])

        #expect(raster.width == 0)
        #expect(raster.height == 0)
        #expect(raster.values.isEmpty)
        #expect(raster.value(x: 0, y: 0) == 0)
    }

    @Test func repeatedGenerationIsDeterministic() {
        let envelopes = [envelope(), envelope(lower: 2418, upper: 2442, peakRSSI: -65)]

        let first = generator.generate(
            envelopes: envelopes,
            domain: singleRegionDomain,
            rssiRange: rssiRange,
            resolution: resolution
        )
        let second = generator.generate(
            envelopes: envelopes,
            domain: singleRegionDomain,
            rssiRange: rssiRange,
            resolution: resolution
        )

        #expect(first == second)
    }

    @Test func emptyEnvelopeListProducesOnlyZeroValues() {
        let raster = generator.generate(
            envelopes: [],
            domain: singleRegionDomain,
            rssiRange: rssiRange,
            resolution: resolution
        )

        #expect(raster.values.allSatisfy { $0 == 0 })
    }

    @Test func singleGaussianContributionFillsContinuouslyBelowItsCurve() {
        let raster = generator.generate(
            envelopes: [envelope()],
            domain: singleRegionDomain,
            rssiRange: rssiRange,
            resolution: resolution
        )
        let center = pixel(forChannel: 5, rssi: -50)
        let aboveCurve = pixel(forChannel: 5, rssi: -45)
        let nearCurve = pixel(forChannel: 5, rssi: -55)
        let deepBelowCurve = pixel(forChannel: 5, rssi: -95)

        #expect(raster.value(x: center.x, y: aboveCurve.y) == 0)
        #expect(raster.value(x: center.x, y: center.y) > 0.1)
        #expect(raster.value(x: center.x, y: deepBelowCurve.y) > 0.30)
        #expect(raster.value(x: center.x, y: deepBelowCurve.y) > raster.value(x: center.x, y: nearCurve.y))
    }

    @Test func filledEnvelopeRetainsVisibleBodyWellBelowItsCurve() {
        let raster = generator.generate(
            envelopes: [envelope()],
            domain: singleRegionDomain,
            rssiRange: rssiRange,
            resolution: resolution
        )
        let nearCurve = pixel(forChannel: 5, rssi: -55)
        let body = pixel(forChannel: 5, rssi: -75)

        #expect(raster.value(x: body.x, y: body.y) > 0.30)
        #expect(raster.value(x: body.x, y: body.y) > raster.value(x: nearCurve.x, y: nearCurve.y))
    }

    @Test func sampledPixelsFarAboveTheGaussianCurveRemainZero() {
        let testEnvelope = envelope()
        let raster = generator.generate(
            envelopes: [testEnvelope],
            domain: singleRegionDomain,
            rssiRange: rssiRange,
            resolution: resolution
        )
        let rect = CGRect(x: 0, y: 0, width: resolution.width, height: resolution.height)
        let gaussian = SpectrumHeatmapActivity.gaussianEnvelope(for: testEnvelope)

        for x in stride(from: 0, to: resolution.width, by: 37) {
            guard
                let channel = SpectrumHeatmapLayout.channelCoordinate(
                    forX: CGFloat(x) + 0.5,
                    domain: singleRegionDomain,
                    in: rect
                )
            else { continue }
            let curve = gaussian.value(atX: channel)
            for y in stride(from: 0, to: resolution.height, by: 11) {
                guard
                    let rssi = SpectrumHeatmapLayout.rssi(
                        forY: CGFloat(y) + 0.5,
                        in: rect,
                        rssiRange: rssiRange
                    )
                else { continue }
                if rssi > curve + 3 {
                    #expect(raster.value(x: x, y: y) == 0)
                }
            }
        }
    }

    @Test func strengthAndModeledPositionDriveColorInsteadOfOverlapCount() {
        func field(_ envelopes: [SpectrumHeatmapEnvelope]) -> SpectrumHeatmapRaster {
            generator.generate(
                envelopes: envelopes, domain: singleRegionDomain, rssiRange: rssiRange, resolution: resolution)
        }

        let strong = envelope(peakRSSI: -45)
        let weak = envelope(peakRSSI: -75)
        let single = field([strong])
        #expect(field([strong, strong, strong]).values == single.values)
        let weakField = field([weak])
        let strongestAtEachPoint = zip(single.values, weakField.values).map { max($0, $1) }
        #expect(field([weak, strong]).values == strongestAtEachPoint)
        let center = pixel(forChannel: 5, rssi: -95)
        #expect(single.value(x: center.x, y: center.y) > weakField.value(x: center.x, y: center.y))
        let aboveWeak = pixel(forChannel: 5, rssi: -65)
        #expect(weakField.value(x: aboveWeak.x, y: aboveWeak.y) == 0)
    }

    @Test func focusDoesNotPromoteOrLeakOtherNetworks() {
        let focus = envelope(peakRSSI: -55)
        let strongerOnSameChannel = envelope(peakRSSI: -35)
        let neighboring = envelope(lower: 5, upper: 9, peakRSSI: -40)
        let onlyFocus = generator.generate(
            envelopes: [focus], domain: singleRegionDomain, rssiRange: rssiRange,
            resolution: resolution, focusedCount: 1
        )
        let unfiltered = generator.generate(
            envelopes: [focus, strongerOnSameChannel, neighboring],
            domain: singleRegionDomain, rssiRange: rssiRange, resolution: resolution
        )
        let focused = generator.generate(
            envelopes: [focus, strongerOnSameChannel, neighboring],
            domain: singleRegionDomain, rssiRange: rssiRange, resolution: resolution, focusedCount: 1
        )
        let smoothed = SpectrumHeatmapRasterizer.smooth(focused)
        let alone = SpectrumHeatmapRasterizer.smooth(onlyFocus)
        let background = pixel(forChannel: 5, rssi: -45)
        let warmCore = pixel(forChannel: 5, rssi: -92)
        let outside = pixel(forChannel: 7.2, rssi: -70)
        #expect(smoothed.value(x: background.x, y: background.y) < 0)
        #expect(smoothed.value(x: warmCore.x, y: warmCore.y) > 0.8)
        #expect(unfiltered.value(x: outside.x, y: outside.y) > 0)
        #expect(smoothed.value(x: outside.x, y: outside.y) < 0)
        // The blue layer can show through a cool edge, but it cannot increase
        // any warm pixel, even after antialiasing.
        #expect(zip(focused.values, onlyFocus.values).allSatisfy { $0.1 <= 0.10 || $0.0 == $0.1 })
        #expect(zip(smoothed.values, alone.values).allSatisfy { $0.0 <= 0.10 || $0.0 <= $0.1 })
        #expect(smoothed.value(x: warmCore.x, y: warmCore.y) == alone.value(x: warmCore.x, y: warmCore.y))
        #expect(unfiltered.values.allSatisfy { $0 >= 0 })
    }

    @Test func backgroundExtendsAcrossTheBandButForegroundCellsFitItsOwnChannel() {
        let primary = envelope(lower: 3.01, upper: 6.97, peakRSSI: -45)
        let other = envelope(lower: 6, upper: 8, peakRSSI: -30)
        let raster = SpectrumHeatmapRasterizer.smooth(
            generator.generate(
                envelopes: [primary, other], domain: singleRegionDomain, rssiRange: rssiRange,
                resolution: resolution, focusedCount: 1))
        let backgroundCenter = pixel(forChannel: 7, rssi: -70)
        #expect(raster.value(x: backgroundCenter.x, y: backgroundCenter.y) < -0.25)

        let halfStep = singleRegionDomain.span / (2 * Double(resolution.width))
        for x in 0..<resolution.width {
            let center = singleRegionDomain.minChannelCoordinate + (Double(x) + 0.5) * 2 * halfStep
            guard center - halfStep < primary.leftX || center + halfStep > primary.rightX else { continue }
            #expect((0..<resolution.height).allSatisfy { raster.value(x: x, y: $0) <= 0 })
        }
    }

    @Test func aKnownControlChannelCanBiasButNotMoveTheRSSIPeak() {
        func model(with control: Double) -> SpectrumHeatmapRaster {
            generator.generate(
                envelopes: [envelope(lower: 2, upper: 8, peakRSSI: -45, controlX: control)],
                domain: singleRegionDomain, rssiRange: rssiRange, resolution: resolution)
        }
        let leftControl = model(with: 3)
        let rightControl = model(with: 7)
        let leftShoulder = pixel(forChannel: 4.6, rssi: -75)
        let rightShoulder = pixel(forChannel: 5.4, rssi: -75)
        let above = pixel(forChannel: 5, rssi: -40)
        #expect(
            leftControl.value(x: leftShoulder.x, y: leftShoulder.y)
                > rightControl.value(x: leftShoulder.x, y: leftShoulder.y))
        #expect(
            rightControl.value(x: rightShoulder.x, y: rightShoulder.y)
                > leftControl.value(x: rightShoulder.x, y: rightShoulder.y))
        #expect(leftControl.value(x: above.x, y: above.y) == 0)
        #expect(rightControl.value(x: above.x, y: above.y) == 0)
    }

    @Test func theCoolEdgeAndBlueLayerMeetWithoutAnEmptyFringe() {
        let source = SpectrumHeatmapRaster(width: 3, height: 1, values: [-0.9, 0.08, 0.20])
        let output = SpectrumHeatmapRasterizer.smooth(source)
        #expect(output.value(x: 0, y: 0) < -0.8)
        #expect(output.value(x: 1, y: 0) > 0.08)
        let background = SpectrumHeatmapColor.components(forSample: -0.8, focused: true)
        #expect(
            background
                == SpectrumHeatmapColor.components(forSample: 0.8 * SpectrumHeatmapRaster.blueCeiling, focused: true))
    }

    @Test func foregroundShouldersDoNotFadeTowardTheBottom() {
        let raster = generator.generate(
            envelopes: [envelope(peakRSSI: -45)], domain: singleRegionDomain,
            rssiRange: rssiRange, resolution: resolution, focusedCount: 1)
        for channel in [4.6, 5.0, 5.4] {
            let values = [-65.0, -75.0, -85.0, -95.0, -99.0].map { rssi in
                let point = pixel(forChannel: channel, rssi: rssi)
                return raster.value(x: point.x, y: point.y)
            }
            #expect(values.allSatisfy { $0 > 0 })
            #expect(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 })
        }
    }

    @Test func warmCoreFillsTheLowerShouldersWithoutMovingTheCrest() {
        let raster = generator.generate(
            envelopes: [envelope(peakRSSI: -52)], domain: singleRegionDomain,
            rssiRange: rssiRange, resolution: resolution, focusedCount: 1)
        func value(x: Double, rssi: Double) -> Float {
            let sample = pixel(forChannel: x, rssi: rssi)
            return raster.value(x: sample.x, y: sample.y)
        }
        // The same shoulders that do not reach the crest should become red
        // low inside the existing contour, not merely near the center.
        for channel in [4.33, 5.67] {
            #expect(value(x: channel, rssi: -63) == 0)
            #expect(value(x: channel, rssi: -98) > 0.69)
        }
        #expect(value(x: 5, rssi: -48) == 0)
        #expect(value(x: 5, rssi: -64) > 0.68)
        #expect(value(x: 7.01, rssi: -99) == 0)
    }

    @Test func theDisplayFloorDoesNotMoveTheColorFieldAtFixedDBPerPixel() {
        let envelopes = [envelope(peakRSSI: -55), envelope(lower: 4, upper: 8, peakRSSI: -45)]
        func field(lower: Double, rows: Int) -> SpectrumHeatmapRaster {
            generator.generate(
                envelopes: envelopes, domain: singleRegionDomain, rssiRange: lower...(-30),
                resolution: .init(width: 160, height: rows), focusedCount: 1)
        }
        let original = field(lower: -100, rows: 140)
        let extended = field(lower: -110, rows: 160)
        #expect(zip(original.values, extended.values).allSatisfy { abs($0 - $1) < 0.000001 })
        #expect(extended.values.dropFirst(original.values.count).allSatisfy { $0 == 0 })
    }

    @Test func colorsHaveSeparateSemanticsAndVaryWithinTheRedCore() {
        let absent = SpectrumHeatmapColor.components(forSample: 0, focused: true)
        #expect(absent == SpectrumHeatmapRGB(red: 0, green: 0, blue: 0))
        for amount in [0.1, 0.5, 1.0] {
            let blue = SpectrumHeatmapColor.components(forSample: -amount, focused: true)
            #expect(blue.blue > blue.green && blue.green > blue.red)
            #expect(blue.blue < 0.5)
        }
        let low = SpectrumHeatmapColor.components(forIntensity: 0.12)
        #expect(abs(low.green - low.blue) < 0.03 && low.green > low.red)
        let blueEdge = SpectrumHeatmapColor.components(forIntensity: 0.12, focused: true)
        #expect(blueEdge.blue > 2 * blueEdge.green && blueEdge.blue > blueEdge.red)
        for focused in [false, true] {
            let green = SpectrumHeatmapColor.components(forIntensity: 0.56, focused: focused)
            let yellow = SpectrumHeatmapColor.components(forIntensity: 0.605, focused: focused)
            let red = SpectrumHeatmapColor.components(forIntensity: 0.91, focused: focused)
            let deepRed = SpectrumHeatmapColor.components(forIntensity: 1.0, focused: focused)
            #expect(green.green > max(green.red, green.blue))
            #expect(yellow.red > 0.85 && yellow.green > 0.8 && yellow.blue < 0.5)
            #expect(red.red > 0.53 && red.green < 0.1 && red.blue < 0.1)
            #expect(deepRed.red < red.red && deepRed.blue < 0.1)
        }
    }

    @Test func disconnectedSelectedSegmentsPaintOnlyBlueWhereAnotherNetworkFillsTheGap() {
        let domain = SpectrumHeatmapChannelDomain(minChannelCoordinate: 1, maxChannelCoordinate: 170)
        let raster = generator.generate(
            envelopes: [
                envelope(lower: 34, upper: 50), envelope(lower: 147, upper: 163),
                envelope(lower: 94, upper: 98, peakRSSI: -35),
            ],
            domain: domain, rssiRange: rssiRange, resolution: resolution, focusedCount: 2
        )
        let gap = pixel(forChannel: 96, rssi: -90, domain: domain)
        let onSegment = pixel(forChannel: 42, rssi: -90, domain: domain)
        let smoothed = SpectrumHeatmapRasterizer.smooth(raster)
        let otherSegment = pixel(forChannel: 155, rssi: -90, domain: domain)
        let emptyGap = pixel(forChannel: 100, rssi: -90, domain: domain)
        #expect(smoothed.value(x: gap.x, y: gap.y) < 0)
        #expect(smoothed.value(x: emptyGap.x, y: emptyGap.y) == 0)
        #expect(smoothed.value(x: onSegment.x, y: onSegment.y) > 0.30)
        #expect(smoothed.value(x: otherSegment.x, y: otherSegment.y) > 0.30)
    }

    @Test func disjointEnvelopesProduceUnionCoverage() {
        let domain = SpectrumHeatmapChannelDomain(minChannelCoordinate: 1, maxChannelCoordinate: 9)
        let raster = generator.generate(
            envelopes: [
                envelope(lower: 2, upper: 3),
                envelope(lower: 7, upper: 8),
            ],
            domain: domain,
            rssiRange: rssiRange,
            resolution: resolution
        )
        let left = pixel(forChannel: 2.5, rssi: -95, domain: domain)
        let right = pixel(forChannel: 7.5, rssi: -95, domain: domain)
        let middle = pixel(forChannel: 5, rssi: -95, domain: domain)

        #expect(raster.value(x: left.x, y: left.y) > 0)
        #expect(raster.value(x: right.x, y: right.y) > 0)
        #expect(raster.value(x: middle.x, y: middle.y) == 0)
    }

    @Test func contributionTransitionsFromBackgroundThroughTheShoulder() {
        let domain = singleRegionDomain
        let rect = CGRect(x: 0, y: 0, width: resolution.width, height: resolution.height)
        let curveRSSI = SpectrumHeatmapLayout.rssi(
            forY: 100.5,
            in: rect,
            rssiRange: rssiRange
        )!
        let raster = generator.generate(
            envelopes: [envelope(peakRSSI: curveRSSI)],
            domain: domain,
            rssiRange: rssiRange,
            resolution: resolution
        )
        let x = pixel(forChannel: 5, rssi: curveRSSI, domain: domain).x

        #expect(raster.value(x: x, y: 101) > 0)
        #expect(raster.value(x: x, y: 130) > 0)
        for y in 95..<130 {
            #expect(raster.value(x: x, y: y) <= raster.value(x: x, y: y + 1) + 0.0001)
        }
    }

    @Test func sparseChannelGapPixelsRemainDark() {
        let domain = SpectrumHeatmapChannelDomain(minChannelCoordinate: 1, maxChannelCoordinate: 170)
        let raster = generator.generate(
            envelopes: [envelope(lower: 34, upper: 50, peakRSSI: -45)],
            domain: domain,
            rssiRange: rssiRange,
            resolution: resolution
        )
        let rect = CGRect(x: 0, y: 0, width: resolution.width, height: resolution.height)
        let gapColumns = (0..<resolution.width).filter { x in
            guard
                let channel = SpectrumHeatmapLayout.channelCoordinate(
                    forX: CGFloat(x) + 0.5,
                    domain: domain,
                    in: rect
                )
            else { return false }
            return channel > 50 && channel < 149
        }

        #expect(!gapColumns.isEmpty)
        #expect(
            gapColumns.allSatisfy { x in
                (0..<resolution.height).allSatisfy { y in raster.value(x: x, y: y) == 0 }
            })
    }

    @Test func weakNarrowSixGHzNetworkKeepsVisiblePeakAndBodyAfterSmoothing() {
        let domain = SpectrumHeatmapChannelDomain(minChannelCoordinate: 1, maxChannelCoordinate: 233)
        let resolution = SpectrumHeatmapResolution.wideBand
        let range = -100.0...(-80.0)
        let raw = generator.generate(
            envelopes: [envelope(lower: 35, upper: 39, peakRSSI: -93)],
            domain: domain, rssiRange: range, resolution: resolution
        )
        let raster = SpectrumHeatmapRasterizer.smooth(raw)
        let rect = CGRect(x: 0, y: 0, width: resolution.width, height: resolution.height)
        let x = Int(SpectrumHeatmapLayout.xPosition(forChannelCoordinate: 37, domain: domain, in: rect)!)
        let crest = Int(SpectrumHeatmapLayout.yPosition(forRSSI: -93.5, in: rect, rssiRange: range)!)
        let above = Int(SpectrumHeatmapLayout.yPosition(forRSSI: -90, in: rect, rssiRange: range)!)

        #expect(raster.value(x: x, y: crest) > 0.050)
        #expect(raster.value(x: x, y: resolution.height - 1) > 0.17)
        #expect(raster.value(x: x, y: above) == 0)
    }

    @Test func theRedInteriorStepsDownWithoutChangingTheRedEntrance() {
        for focused in [false, true] {
            let start = SpectrumHeatmapColor.components(forIntensity: 0.69, focused: focused)
            #expect(abs(start.red - 0.96) < 0.000001)
            #expect(abs(start.green - 0.16) < 0.000001)
            #expect(abs(start.blue - 0.075) < 0.000001)
            let interior = [0.755, 0.825, 0.91, 1.0].map {
                SpectrumHeatmapColor.components(forIntensity: $0, focused: focused)
            }
            #expect(zip(interior, interior.dropFirst()).allSatisfy { $0.red > $1.red })
            #expect(interior.allSatisfy { $0.red > 3 * max($0.green, $0.blue) })
            #expect(interior[0].red - interior[3].red > 0.45)
        }
    }

    @Test func grainChangesOnlyRedAndBlueShadingAndIsStableForOnePhase() throws {
        let raster = SpectrumHeatmapRaster(
            width: 80, height: 4, values: (0..<64).flatMap { _ in [0, -0.9, 0.56, 0.69, 0.91] })
        func bitmap(_ phase: UInt64?) throws -> Data {
            let image = try #require(
                SpectrumHeatmapRasterizer.cgImage(for: raster, grainPhase: phase) {
                    SpectrumHeatmapColor.components(forSample: Double($0), focused: true)
                })
            return try #require(image.dataProvider?.data) as Data
        }
        let plain = try bitmap(nil)
        let first = try bitmap(100)
        let same = try bitmap(100)
        let next = try bitmap(200)
        #expect(first == same)
        #expect(first != next)

        var changedRed = 0
        var changedBlue = 0
        for (index, value) in raster.values.enumerated() {
            let pixel = index * 4..<(index * 4 + 4)
            let bytes = Array(first[pixel])
            let original = Array(plain[pixel])
            #expect(bytes[3] == 255)
            if value == 0 || value == 0.56 || value == 0.69 {
                #expect(bytes == original)
                #expect(Array(next[pixel]) == original)
            } else {
                let biggestChannelDelta = zip(bytes, original).map { abs(Int($0) - Int($1)) }.max() ?? 0
                #expect(biggestChannelDelta <= 25)
                #expect(value < 0 ? bytes[2] > bytes[0] : bytes[0] > bytes[2])
                if biggestChannelDelta >= 12 {
                    if value < 0 { changedBlue += 1 } else { changedRed += 1 }
                }
            }
        }
        #expect(changedBlue > 0)
        #expect(changedRed > 0)
    }

    @Test func smoothingRemainsLocalAndClampsOutput() {
        let raw = SpectrumHeatmapRaster(
            width: 100,
            height: 5,
            values: {
                var values = Array(repeating: Float(0), count: 500)
                values[2 * 100 + 50] = 1
                return values
            }()
        )

        let smoothed = SpectrumHeatmapRasterizer.smooth(raw)

        #expect(smoothed.value(x: 49, y: 2) == 0)
        #expect(smoothed.value(x: 51, y: 2) == 0)
        #expect(smoothed.value(x: 50, y: 2) > 0)
        #expect(smoothed.values.allSatisfy { (0...1).contains($0) })
    }
}
