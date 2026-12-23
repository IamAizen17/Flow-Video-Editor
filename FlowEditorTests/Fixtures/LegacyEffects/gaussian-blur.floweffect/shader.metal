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

    float radius = max(parameters->records[0].value.x, 0.0);
    uint dimensions = uint(max(parameters->records[1].value.x, 0.0));
    bool repeatEdges = parameters->records[2].value.x >= 0.5;
    if (radius <= 0.001) {
        outputTexture.write(inputTexture.read(flowInputPosition(position, inputTexture, renderContext)), position);
        return;
    }

    constexpr float weights[5] = {0.06136, 0.24477, 0.38774, 0.24477, 0.06136};
    float2 stepSize = float2(radius * 0.5);
    float4 accumulated = float4(0.0);
    float weightSum = 0.0;
    int2 sourceSize = int2(inputTexture.get_width(), inputTexture.get_height());
    int2 origin = int2(flowInputPosition(position, inputTexture, renderContext));

    for (int y = -2; y <= 2; ++y) {
        for (int x = -2; x <= 2; ++x) {
            if (dimensions == 1 && y != 0) continue;
            if (dimensions == 2 && x != 0) continue;
            int2 samplePosition = origin + int2(round(float2(x, y) * stepSize));
            bool inside = all(samplePosition >= int2(0)) && all(samplePosition < sourceSize);
            float weight = weights[x + 2] * weights[y + 2];
            if (dimensions == 1) weight = weights[x + 2];
            if (dimensions == 2) weight = weights[y + 2];
            weightSum += weight;
            if (!inside && !repeatEdges) continue;
            samplePosition = clamp(samplePosition, int2(0), sourceSize - 1);
            accumulated += float4(inputTexture.read(uint2(samplePosition))) * weight;
        }
    }
    float4 result = weightSum > 0.0 ? accumulated / weightSum : float4(inputTexture.read(flowInputPosition(position, inputTexture, renderContext)));
    outputTexture.write(half4(half3(result.rgb), half(result.a)), position);
}
