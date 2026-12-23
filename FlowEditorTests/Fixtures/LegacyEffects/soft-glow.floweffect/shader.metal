#include <metal_stdlib>
using namespace metal;

struct FlowEffectParameterRecordV2 {
    uint keyHash;
    uint typeTag;
    uint flags;
    uint payloadOffset;
    float4 value;
};
struct FlowEffectParameterBufferV2 {
    uint magic;
    uint version;
    uint recordCount;
    uint pathPointCount;
    FlowEffectParameterRecordV2 records[64];
};

struct FlowEffectRenderContextV2 {
    int4 inputRegion;
    int4 outputRegion;
    int4 sourceExtent;
    uint4 counts;
    int4 temporalOffsets[9];
};

inline uint2 flowInputPosition(
    uint2 outputPosition,
    texture2d<half, access::read> inputTexture,
    constant FlowEffectRenderContextV2 *renderContext
) {
    const int2 globalPosition = int2(outputPosition) + renderContext->outputRegion.xy;
    const int2 localPosition = globalPosition - renderContext->inputRegion.xy;
    const int2 maximum = int2(inputTexture.get_width(), inputTexture.get_height()) - 1;
    return uint2(clamp(localPosition, int2(0), maximum));
}



kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    array<texture2d<half, access::read>, 8> layerTextures [[texture(2)]],
    array<texture2d<half, access::read>, 33> temporalTextures [[texture(10)]],
    constant FlowEffectRenderContextV2 *renderContext [[buffer(2)]],

    constant FlowEffectParameterBufferV2 *parameters [[buffer(0)]],
    device const float2 *pathPoints [[buffer(1)]],
    uint2 position [[thread_position_in_grid]]
) {
    if (position.x >= outputTexture.get_width() || position.y >= outputTexture.get_height()) return;

    const int2 sourceSize = int2(inputTexture.get_width(), inputTexture.get_height());
    const int2 origin = int2(flowInputPosition(position, inputTexture, renderContext));
    const float threshold = clamp(parameters->records[0].value.x / 100.0, 0.0, 1.0);
    const float radius = clamp(parameters->records[1].value.x, 0.0, 100.0);
    const float intensity = clamp(parameters->records[2].value.x, 0.0, 3.0);
    const uint basedOn = uint(max(parameters->records[3].value.x, 0.0) + 0.5);
    const uint composite = uint(max(parameters->records[4].value.x, 0.0) + 0.5);
    const uint operation = uint(max(parameters->records[5].value.x, 0.0) + 0.5);
    const uint dimensions = uint(max(parameters->records[6].value.x, 0.0) + 0.5);
    const uint colors = uint(max(parameters->records[7].value.x, 0.0) + 0.5);
    const float3 colorA = parameters->records[8].value.rgb;
    const float3 colorB = parameters->records[9].value.rgb;
    const float4 source = float4(inputTexture.read(flowInputPosition(position, inputTexture, renderContext)));
    constexpr float weights[5] = {1.0, 4.0, 6.0, 4.0, 1.0};
    const int sampleRadius = max(int(round(radius * 0.5)), 0);
    float3 bloom = float3(0.0);
    float bloomAlpha = 0.0;
    float weightTotal = 0.0;

    for (int y = -2; y <= 2; ++y) {
        for (int x = -2; x <= 2; ++x) {
            if (dimensions == 1 && y != 0) continue;
            if (dimensions == 2 && x != 0) continue;
            const int2 delta = int2(x, y) * sampleRadius;
            const int2 samplePosition = clamp(origin + delta, int2(0), sourceSize - 1);
            const float4 sampleColor = float4(inputTexture.read(uint2(samplePosition)));
            const float3 sampleStraight = sampleColor.a > 0.00001 ? sampleColor.rgb / sampleColor.a : float3(0.0);
            const float luminance = dot(sampleStraight, float3(0.2126, 0.7152, 0.0722));
            const float sourceValue = basedOn == 1 ? sampleColor.a : luminance;
            const float highlight = max(sourceValue - threshold, 0.0);
            const float weight = weights[x + 2] * weights[y + 2];
            float3 glowColor = max(sampleStraight - threshold, float3(0.0));
            if (basedOn == 1) glowColor = float3(highlight);
            if (colors == 1) glowColor = mix(colorA, colorB, clamp(luminance, 0.0, 1.0)) * highlight;
            else glowColor *= step(0.0001, highlight);
            bloom += glowColor * weight;
            bloomAlpha += highlight * weight;
            weightTotal += weight;
        }
    }

    bloom /= max(weightTotal, 1.0);
    bloomAlpha = clamp((bloomAlpha / max(weightTotal, 1.0)) * intensity, 0.0, 1.0);
    const float3 glowRGB = max(bloom * intensity, float3(0.0));
    const float sourceAlpha = clamp(source.a, 0.0, 1.0);
    const float glowAlpha = clamp(bloomAlpha, 0.0, 1.0);
    const float3 sourceStraight = sourceAlpha > 0.00001 ? source.rgb / sourceAlpha : float3(0.0);
    float3 blendedGlow;
    switch (operation) {
        case 1: blendedGlow = 1.0 - (1.0 - sourceStraight) * (1.0 - glowRGB); break;
        case 2: blendedGlow = sourceStraight / max(1.0 - glowRGB, float3(0.0001)); break;
        case 3: blendedGlow = max(sourceStraight, glowRGB); break;
        case 4: blendedGlow = sourceStraight * glowRGB; break;
        case 5: blendedGlow = mix(
            2.0 * sourceStraight * glowRGB,
            1.0 - 2.0 * (1.0 - sourceStraight) * (1.0 - glowRGB),
            step(float3(0.5), sourceStraight)
        ); break;
        case 6: {
            const float3 curve = select(
                ((16.0 * sourceStraight - 12.0) * sourceStraight + 4.0) * sourceStraight,
                sqrt(max(sourceStraight, float3(0.0))),
                sourceStraight > 0.25
            );
            blendedGlow = sourceStraight + (2.0 * glowRGB - 1.0) * (curve - sourceStraight);
            break;
        }
        case 7: blendedGlow = mix(
            2.0 * sourceStraight * glowRGB,
            1.0 - 2.0 * (1.0 - sourceStraight) * (1.0 - glowRGB),
            step(float3(0.5), glowRGB)
        ); break;
        default: blendedGlow = sourceStraight + glowRGB;
    }

    float4 outputColor;
    if (composite == 2) {
        outputColor = float4(glowRGB * glowAlpha, glowAlpha);
    } else {
        const float outAlpha = sourceAlpha + glowAlpha * (1.0 - sourceAlpha);
        if (composite == 1) {
            outputColor = float4(
                source.rgb + glowRGB * glowAlpha * (1.0 - sourceAlpha),
                outAlpha
            );
        } else {
            const float3 outPremultiplied =
                source.rgb * (1.0 - glowAlpha)
                + glowRGB * glowAlpha * (1.0 - sourceAlpha)
                + blendedGlow * sourceAlpha * glowAlpha;
            outputColor = float4(outPremultiplied, outAlpha);
        }
    }

    outputTexture.write(half4(half3(max(outputColor.rgb, float3(0.0))), half(clamp(outputColor.a, 0.0, 1.0))), position);
}
