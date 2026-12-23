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
    float3 redRow = float3(parameters->records[0].value.x, parameters->records[1].value.x, parameters->records[2].value.x) / 100.0;
    float3 greenRow = float3(parameters->records[4].value.x, parameters->records[5].value.x, parameters->records[6].value.x) / 100.0;
    float3 blueRow = float3(parameters->records[8].value.x, parameters->records[9].value.x, parameters->records[10].value.x) / 100.0;
    float red = dot(rgb, redRow) + parameters->records[3].value.x / 100.0;
    float green = dot(rgb, greenRow) + parameters->records[7].value.x / 100.0;
    float blue = dot(rgb, blueRow) + parameters->records[11].value.x / 100.0;
    float3 result = float3(red, green, blue);

    if (parameters->records[12].value.x >= 0.5) {
        result = float3(result.r);
    }

    outputTexture.write(half4(half3(clamp(result, 0.0, 1.0) * alpha), half(alpha)), position);
}

