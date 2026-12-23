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

inline uint2 flowInputPosition(uint2 outputPosition,
    texture2d<half, access::read> inputTexture,
    constant FlowEffectRenderContextV2 *context) {
    int2 globalPosition = int2(outputPosition) + context->outputRegion.xy;
    int2 localPosition = globalPosition - context->inputRegion.xy;
    int2 maximum = int2(inputTexture.get_width(), inputTexture.get_height()) - 1;
    return uint2(clamp(localPosition, int2(0), maximum));
}

inline float rangeWeight(float hue, float center) {
    float distance = abs(fract(hue - center + 0.5) - 0.5);
    return 1.0 - smoothstep(0.055, 0.19, distance);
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

    float4 source = float4(inputTexture.read(flowInputPosition(position, inputTexture, renderContext)));
    float alpha = clamp(source.a, 0.0, 1.0);
    if (alpha <= 0.00001) {
        outputTexture.write(half4(0.0h), position);
        return;
    }

    float3 rgb = clamp(source.rgb / alpha, 0.0, 1.0);
    float maximum = max(rgb.r, max(rgb.g, rgb.b));
    float minimum = min(rgb.r, min(rgb.g, rgb.b));
    float delta = maximum - minimum;
    float hue = 0.0;
    if (delta > 0.00001) {
        if (maximum == rgb.r) hue = fract((rgb.g - rgb.b) / delta / 6.0 + 1.0);
        else if (maximum == rgb.g) hue = (rgb.b - rgb.r) / delta / 6.0 + 1.0 / 3.0;
        else hue = (rgb.r - rgb.g) / delta / 6.0 + 2.0 / 3.0;
    }

    float weights[6] = {
        parameters->records[0].value.x,
        parameters->records[1].value.x,
        parameters->records[2].value.x,
        parameters->records[3].value.x,
        parameters->records[4].value.x,
        parameters->records[5].value.x
    };
    float hueCenters[6] = {0.0, 1.0 / 6.0, 1.0 / 3.0, 0.5, 2.0 / 3.0, 5.0 / 6.0};
    float contribution = 0.0;
    float totalWeight = 0.0;
    for (uint index = 0; index < 6; ++index) {
        float weight = rangeWeight(hue, hueCenters[index]);
        contribution += weight * (weights[index] - 50.0);
        totalWeight += weight;
    }
    float baseLuminance = dot(rgb, float3(0.2126, 0.7152, 0.0722));
    float saturation = maximum - minimum;
    float hueAdjustment = totalWeight > 0.00001 ? contribution / totalWeight / 100.0 : 0.0;
    float luminance = baseLuminance + hueAdjustment * saturation;
    float3 monochrome = float3(clamp(luminance, 0.0, 1.0));

    bool tintEnabled = parameters->records[6].value.x >= 0.5;
    float4 tintColor = parameters->records[7].value;
    if (tintEnabled) {
        monochrome *= max(tintColor.rgb, float3(0.0));
    }

    outputTexture.write(half4(half3(clamp(monochrome, 0.0, 1.0) * alpha), half(alpha)), position);
}
