#include <metal_stdlib>

using namespace metal;

// Mirrors SpectrumHeatmapRaster.blueCeiling.
constant float heatmapBlueCeiling = 0.10f;

struct HeatmapEnvelope {
    float4 geometry;
    float4 controlAndPadding;
};

struct HeatmapParameters {
    float4 domainAndRSSI;
    uint4 raster;
};

inline float heatmapSmoothstep(float value) {
    float clamped = clamp(value, 0.0f, 1.0f);
    return clamped * clamped * (3.0f - 2.0f * clamped);
}

inline float gaussianValue(float x, float4 geometry) {
    float leftX = geometry.x;
    float rightX = geometry.y;
    float peakRSSI = geometry.z;
    float baselineRSSI = geometry.w;
    float amplitude = max(0.0f, peakRSSI - baselineRSSI);
    if (amplitude <= 0.0f) {
        return baselineRSSI;
    }

    float center = (leftX + rightX) * 0.5f;
    float halfWidth = max(0.0f, rightX - leftX) * 0.5f;
    float sigma = halfWidth * 0.25f;
    if (sigma <= 0.0f) {
        return baselineRSSI;
    }

    float normalizedDistance = (x - center) / sigma;
    return baselineRSSI + amplitude * exp(-0.5f * normalizedDistance * normalizedDistance);
}

kernel void heatmapFieldKernel(
    device const HeatmapEnvelope *envelopes [[buffer(0)]],
    device float *output [[buffer(1)]],
    constant HeatmapParameters &parameters [[buffer(2)]],
    uint2 position [[thread_position_in_grid]]) {
    uint width = parameters.raster.x;
    uint height = parameters.raster.y;
    if (position.x >= width || position.y >= height) {
        return;
    }

    float minX = parameters.domainAndRSSI.x;
    float maxX = parameters.domainAndRSSI.y;
    float rssiMin = parameters.domainAndRSSI.z;
    float rssiMax = parameters.domainAndRSSI.w;
    float span = maxX - minX;
    float rssiSpan = rssiMax - rssiMin;
    uint index = position.y * width + position.x;

    if (span <= 0.0f || rssiSpan <= 0.0f) {
        output[index] = 0.0f;
        return;
    }

    float x = minX + ((float(position.x) + 0.5f) / float(width)) * span;
    float rssi = rssiMin + (1.0f - (float(position.y) + 0.5f) / float(height)) * rssiSpan;
    float primary = 0.0f;
    float background = 0.0f;
    uint envelopeCount = parameters.raster.z;
    uint focusedCount = parameters.raster.w;
    float halfColumnWidth = span / (2.0f * float(width));

    for (uint envelopeIndex = 0; envelopeIndex < envelopeCount; ++envelopeIndex) {
        float4 geometry = envelopes[envelopeIndex].geometry;
        bool isPrimary = focusedCount == 0 || envelopeIndex < focusedCount;
        float inset = focusedCount > 0 && isPrimary ? halfColumnWidth : 0.0f;
        if (x < geometry.x + inset || x > geometry.y - inset) {
            continue;
        }
        if (rssi < geometry.w) {
            continue;
        }

        float curve = gaussianValue(x, geometry);
        float envelopeHeight = curve - geometry.w;
        float amplitude = geometry.z - geometry.w;
        if (envelopeHeight <= 0.0f || amplitude <= 0.0f) {
            continue;
        }
        float depth = curve - rssi;
        float edgeFade = min(1.35f, envelopeHeight * 0.45f);
        if (depth <= -edgeFade) {
            continue;
        }

        float tail = heatmapSmoothstep(envelopeHeight / 0.8f);
        float coverage = tail * heatmapSmoothstep((depth + edgeFade) / (2.2f * edgeFade));
        float profile = min(1.0f, envelopeHeight / amplitude);
        float transverse = sqrt(profile);
        float strength = 0.36f + 0.64f * heatmapSmoothstep((geometry.z + 94.0f) / 44.0f);
        if (isPrimary) {
            float body = 0.31f + 0.69f * (1.0f - exp(-max(0.0f, depth) / 15.0f));
            float halfWidth = (geometry.y - geometry.x) * 0.5f;
            float center = (geometry.x + geometry.y) * 0.5f;
            float controlX = envelopes[envelopeIndex].controlAndPadding.x;
            float controlOffset = min(1.0f, abs(controlX - center) / halfWidth);
            float controlDistance = heatmapSmoothstep(abs(x - controlX) / halfWidth);
            float controlWeight = 1.0f - 0.18f * controlOffset * controlDistance;
            float inside = 0.72f * heatmapSmoothstep((depth - 6.0f) / 10.0f);
            float lateral = transverse + (1.0f - transverse) * inside;
            primary = max(primary, coverage * lateral * strength * body * controlWeight);
        } else {
            float intensity = (0.30f + 0.70f * transverse) * (0.55f + 0.45f * strength);
            background = max(background, coverage * intensity);
        }
    }
    output[index] = primary > background * heatmapBlueCeiling ? primary : -background;
}

kernel void heatmapSmoothKernel(
    device const float *input [[buffer(0)]],
    device float *output [[buffer(1)]],
    constant HeatmapParameters &parameters [[buffer(2)]],
    uint2 position [[thread_position_in_grid]]) {
    uint width = parameters.raster.x;
    uint height = parameters.raster.y;
    if (position.x >= width || position.y >= height) {
        return;
    }

    uint index = position.y * width + position.x;
    float center = input[index];
    if (center == 0.0f) {
        output[index] = 0.0f;
        return;
    }
    bool isCoolFront = center > 0.0f && center <= heatmapBlueCeiling;
    float sum = 0.0f;
    float count = 0.0f;
    int centerX = int(position.x);
    int centerY = int(position.y);
    for (int sampleY = max(0, centerY - 1); sampleY <= min(int(height) - 1, centerY + 1); ++sampleY) {
        for (int sampleX = max(0, centerX - 1); sampleX <= min(int(width) - 1, centerX + 1); ++sampleX) {
            float weight = (sampleX == centerX ? 2.0f : 1.0f) * (sampleY == centerY ? 2.0f : 1.0f);
            float sample = input[uint(sampleY) * width + uint(sampleX)];
            float contribution = 0.0f;
            if (center < 0.0f) {
                contribution = sample <= 0.0f ? sample : -min(1.0f, sample / heatmapBlueCeiling);
            } else if (sample >= 0.0f) {
                contribution = isCoolFront ? min(sample, heatmapBlueCeiling) : sample;
            } else if (isCoolFront) {
                contribution = -sample * heatmapBlueCeiling;
            }
            sum += contribution * weight;
            count += weight;
        }
    }

    output[index] = clamp(sum / max(count, 1.0f), -1.0f, 1.0f);
}
