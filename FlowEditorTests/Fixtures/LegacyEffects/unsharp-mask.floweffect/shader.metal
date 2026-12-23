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

    uint2 center = flowInputPosition(position, inputTexture, renderContext);
    float4 source = float4(inputTexture.read(center));
    float alpha = clamp(source.a, 0.0, 1.0);
    if (alpha <= 0.00001) {
        outputTexture.write(half4(0.0h), position);
        return;
    }

    const float amount = clamp(parameters->records[0].value.x / 100.0, 0.0, 5.0);
    const float radius = clamp(parameters->records[1].value.x, 0.1, 8.0);
    const float threshold = clamp(parameters->records[2].value.x / 255.0, 0.0, 1.0);
    const float kernelWeights[5] = {1.0, 4.0, 6.0, 4.0, 1.0};
    float4 blurred = float4(0.0);
    float totalWeight = 0.0;
    const int sampleStep = max(int(floor(radius * 0.5)), 1);

    for (int y = -2; y <= 2; ++y) {
        for (int x = -2; x <= 2; ++x) {
            int2 samplePosition = clamp(
                int2(center) + int2(x * sampleStep, y * sampleStep),
                int2(0),
                int2(inputTexture.get_width(), inputTexture.get_height()) - 1
            );
            float weight = kernelWeights[x + 2] * kernelWeights[y + 2];
            blurred += float4(inputTexture.read(uint2(samplePosition))) * weight;
            totalWeight += weight;
        }
    }
    blurred /= max(totalWeight, 0.0001);

    float3 originalStraight = source.rgb / alpha;
    float3 blurredStraight = alpha > 0.00001 ? blurred.rgb / max(blurred.a, 0.00001) : originalStraight;
    float3 detail = originalStraight - blurredStraight;
    float detailMagnitude = max(abs(detail.r), max(abs(detail.g), abs(detail.b)));
    if (detailMagnitude < threshold) detail = float3(0.0);

    float3 sharpened = clamp(originalStraight + detail * amount, 0.0, 1.0);
    outputTexture.write(half4(half3(sharpened * alpha), half(alpha)), position);
}



