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

    const float2 sourceSize = float2(renderContext->sourceExtent.zw);
    const float2 outputOrigin = float2(renderContext->outputRegion.xy);
    const float2 inputOrigin = float2(renderContext->inputRegion.xy);
    const float2 center = clamp(parameters->records[0].value.xy, float2(0.0), float2(1.0)) * sourceSize;
    const float angle = (parameters->records[1].value.x * 0.017453292519943295);
    const float2 lineDirection = float2(cos(angle), sin(angle));
    const float2 lineNormal = float2(-lineDirection.y, lineDirection.x);
    const float2 globalPosition = float2(position) + outputOrigin;
    const float2 relative = globalPosition - center;
    const float signedDistance = dot(relative, lineNormal);
    const float2 reflectedGlobal = signedDistance > 0.0
        ? globalPosition - 2.0 * signedDistance * lineNormal
        : globalPosition;
    const float2 localSample = reflectedGlobal - inputOrigin;
    const int2 maximum = int2(inputTexture.get_width(), inputTexture.get_height()) - 1;
    const uint2 samplePosition = uint2(clamp(int2(round(localSample)), int2(0), maximum));
    outputTexture.write(inputTexture.read(samplePosition), position);
}