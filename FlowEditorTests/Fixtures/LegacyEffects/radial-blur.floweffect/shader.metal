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

    const uint width = uint(max(renderContext->sourceExtent.z, 1));
    const uint height = uint(max(renderContext->sourceExtent.w, 1));
    const float amount = clamp(parameters->records[0].value.x, 0.0, 1000.0);
    const float2 normalizedCenter = clamp(parameters->records[1].value.xy, float2(0.0), float2(1.0));
    const float2 centerGlobal = float2(renderContext->sourceExtent.xy) + normalizedCenter * (float2(float(width), float(height)) - 1.0);
    const float2 center = centerGlobal - float2(renderContext->inputRegion.xy);
    const uint blurType = uint(max(parameters->records[2].value.x, 0.0) + 0.5);
    const uint antialiasing = uint(max(parameters->records[3].value.x, 0.0) + 0.5);
    const uint sampleCount = antialiasing == 2 ? 32 : (antialiasing == 1 ? 16 : 8);
    const float2 origin = float2(flowInputPosition(position, inputTexture, renderContext));
    const float2 radial = origin - center;
    float4 accumulated = float4(0.0);
    const int2 maximum = int2(inputTexture.get_width(), inputTexture.get_height()) - 1;

    for (uint index = 0; index < sampleCount; ++index) {
        const float progress = sampleCount > 1 ? float(index) / float(sampleCount - 1) : 0.0;
        float2 samplePosition = origin;
        if (blurType == 0) {
            const float angle = amount * progress * 0.017453292519943295;
            const float cosine = cos(angle);
            const float sine = sin(angle);
            const float2 rotated = float2(
                radial.x * cosine - radial.y * sine,
                radial.x * sine + radial.y * cosine
            );
            samplePosition = center + rotated;
        } else {
            samplePosition = origin + (center - origin) * (progress * amount / 1000.0);
        }
        const int2 bounded = clamp(int2(round(samplePosition)), int2(0), maximum);
        accumulated += float4(inputTexture.read(uint2(bounded)));
    }

    const float4 result = accumulated / float(sampleCount);
    outputTexture.write(half4(half3(result.rgb), half(result.a)), position);
}
