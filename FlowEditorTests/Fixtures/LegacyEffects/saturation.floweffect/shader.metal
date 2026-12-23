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



kernel void flow_main(texture2d<half, access::read> inputTexture [[texture(0)]], texture2d<half, access::write> outputTexture [[texture(1)]],
    array<texture2d<half, access::read>, 8> layerTextures [[texture(2)]],
    array<texture2d<half, access::read>, 33> temporalTextures [[texture(10)]],
    constant FlowEffectRenderContextV2 *renderContext [[buffer(2)]],
 constant FlowEffectParameterBufferV2 *parameters [[buffer(0)]],
    device const float2 *pathPoints [[buffer(1)]], uint2 position [[thread_position_in_grid]]) {
    if (position.x >= outputTexture.get_width() || position.y >= outputTexture.get_height()) return;
    const float4 source = float4(inputTexture.read(flowInputPosition(position, inputTexture, renderContext)));
    const float saturation = clamp(parameters->records[0].value.x, 0.0, 2.0);
    const float luminance = dot(source.rgb, float3(0.2126, 0.7152, 0.0722));
    const float3 result = mix(float3(luminance), source.rgb, saturation);
    outputTexture.write(half4(half3(max(result, float3(0.0))), half(source.a)), position);
}
