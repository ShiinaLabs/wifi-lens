import WiFiLensCoreRust

/// Swift-facing API for the portable Rust channel span calculation.
public enum ChannelSpanCalculator {

    /// Convert MHz width into a half-span measured in channel-number steps.
    public static func channelHalfSpan(for widthMHz: Int) -> Int {
        Int(wifi_lens_channel_half_span(Int64(widthMHz)))
    }

    /// Resolve the live scan geometry consistently for Spectrum and its heatmap.
    static func channelBlock(
        for channel: WiFiChannel,
        htOperation: HTChannelOperation?
    ) -> (left: Int, right: Int) {
        channelBlock(
            primaryChannel: channel.channelNumber,
            widthMHz: channel.channelWidthMHz,
            band: channel.band,
            spanDirection: htOperation?.spanDirection ?? channel.spanDirection
        )
    }

    /// Both plots use the same nominal frequency segments. Keep the block
    /// containing the control channel distinct from any secondary block.
    struct SpectrumBlocks {
        let primary: ClosedRange<Int>
        let secondary: ClosedRange<Int>?

        var byFrequency: [ClosedRange<Int>] {
            guard let secondary else { return [primary] }
            return primary.lowerBound < secondary.lowerBound ? [primary, secondary] : [secondary, primary]
        }
    }

    static func spectrumBlocks(for channel: WiFiChannel, operation: IEData?) -> SpectrumBlocks? {
        let block: (left: Int, right: Int)
        if channel.band == .band5GHz, operation?.vhtChannelOperation == .eightyPlusEightyMHz {
            if let (first, second) = operation?.vht80Plus80Centers,
                isFiveGHzEightyMHzCenter(first),
                isFiveGHzEightyMHzCenter(second),
                abs(first - second) > 16
            {
                let primaryUsesFirst = [2, 6].contains(abs(first - channel.channelNumber))
                let primaryUsesSecond = [2, 6].contains(abs(second - channel.channelNumber))
                if primaryUsesFirst || primaryUsesSecond {
                    let primary = primaryUsesFirst ? first : second
                    let secondary = primaryUsesFirst ? second : first
                    return SpectrumBlocks(
                        primary: (primary - 8)...(primary + 8), secondary: (secondary - 8)...(secondary + 8))
                }
            }
            // An advertised 80+80 operation is not an ordinary 160 MHz span.
            // When a second center is untrustworthy, show only the primary.
            block = channelBlock(primaryChannel: channel.channelNumber, widthMHz: 80, band: channel.band)
        } else {
            block = channelBlock(for: channel, htOperation: operation?.htChannelOperation)
        }
        guard block.left < block.right else { return nil }
        return SpectrumBlocks(primary: block.left...block.right, secondary: nil)
    }

    private static func isFiveGHzEightyMHzCenter(_ center: Int) -> Bool {
        guard center > 8, center + 8 <= ChannelBand.band5GHz.maxChannel else { return false }
        // Reject out-of-band or unaligned centers using the canonical block table.
        let block = channelBlock(primaryChannel: center - 6, widthMHz: 80, band: .band5GHz)
        return block.left == center - 8 && block.right == center + 8
    }

    /// Calculate the channel block for a primary channel, width, and band.
    public static func channelBlock(
        primaryChannel: Int,
        widthMHz: Int,
        band: ChannelBand
    ) -> (left: Int, right: Int) {
        channelBlock(
            primaryChannel: primaryChannel,
            widthMHz: widthMHz,
            band: band,
            spanDirection: nil
        )
    }

    static func channelBlock(
        primaryChannel: Int,
        widthMHz: Int,
        band: ChannelBand,
        spanDirection: SpanDirection?
    ) -> (left: Int, right: Int) {
        let directionCode: Int32
        switch spanDirection {
        case .upper: directionCode = 1
        case .lower: directionCode = 2
        case nil: directionCode = 0
        }

        let result = wifi_lens_channel_block(
            Int64(primaryChannel),
            Int64(widthMHz),
            Int32(band.rawValue),
            directionCode
        )
        if result.status == 0 {
            return (Int(result.left), Int(result.right))
        }

        if result.status != 3 {
            assertionFailure("Rust channel span returned status \(result.status)")
        }

        // The legacy Swift API is nonthrowing. Keep narrow 6 GHz input
        // deterministic when Rust reports its explicit invalid-width error.
        let half = channelHalfSpan(for: widthMHz)
        return (primaryChannel - half, primaryChannel + half)
    }
}
