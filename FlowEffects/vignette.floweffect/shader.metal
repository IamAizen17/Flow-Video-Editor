#include <metal_stdlib>
using namespace metal;

struct FlowEffectParameterRecordV1 {
    uint keyHash;
    uint typeTag;
    uint flags;
    uint payloadOffset;
    float4 value;
};
struct FlowEffectParameterBufferV1 {
    uint magic;
    uint version;
    uint recordCount;
    uint pathPointCount;
    FlowEffectParameterRecordV1 records[64];
};

struct FlowEffectRenderContextV1 {
    int4 inputRegion;
    int4 outputRegion;
    int4 sourceExtent;
    uint4 counts;
    int4 temporalOffsets[9];
};

inline uint2 flowInputPosition(
    uint2 outputPosition,
    texture2d<half, access::read> inputTexture,
    constant FlowEffectRenderContextV1 *renderContext
) {
    const int2 globalPosition = int2(outputPosition) + renderContext->outputRegion.xy;
    const int2 localPosition = globalPosition - renderContext->inputRegion.xy;
    const int2 maximum = int2(inputTexture.get_width(), inputTexture.get_height()) - 1;
    return uint2(clamp(localPosition, int2(0), maximum));
}



kernel void flow_main(texture2d<half, access::read> inputTexture [[texture(0)]], texture2d<half, access::write> outputTexture [[texture(1)]],
    array<texture2d<half, access::read>, 8> layerTextures [[texture(2)]],
    array<texture2d<half, access::read>, 33> temporalTextures [[texture(10)]],
    constant FlowEffectRenderContextV1 *renderContext [[buffer(2)]],
 constant FlowEffectParameterBufferV1 *parameters [[buffer(0)]],
    device const float2 *pathPoints [[buffer(1)]], uint2 position [[thread_position_in_grid]]) {
    if (position.x >= outputTexture.get_width() || position.y >= outputTexture.get_height()) return;
    const float4 source = float4(inputTexture.read(flowInputPosition(position, inputTexture, renderContext)));
    const float intensity = clamp(parameters->records[0].value.x, 0.0, 2.0);
    const float radius = clamp(parameters->records[1].value.x, 0.0, 3.0);
    const float2 size = max(float2(renderContext->sourceExtent.zw), float2(1.0));
    const float2 globalPosition = float2(position) + float2(renderContext->outputRegion.xy);
    const float2 uv = (globalPosition - float2(renderContext->sourceExtent.xy) + 0.5) / size;
    const float distanceFromCenter = length((uv - 0.5) * 2.0);
    const float edge = smoothstep(max(radius * 0.35, 0.001), max(radius, 0.002), distanceFromCenter);
    const float factor = clamp(1.0 - intensity * edge, 0.0, 1.0);
    outputTexture.write(half4(half3(source.rgb * factor), half(source.a)), position);
}
