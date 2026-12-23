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

// Record order matches effects.json "typedParameters": 0 = sharpenAmount (0..400)
kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    constant FlowEffectParameterBufferV2 *parameters [[buffer(0)]],
    device const float2 *pathPoints [[buffer(1)]],
    uint2 position [[thread_position_in_grid]]
) {
    const uint width = outputTexture.get_width();
    const uint height = outputTexture.get_height();
    if (position.x >= width || position.y >= height) return;

    const float amount = clamp(parameters->records[0].value.x, 0.0, 400.0) / 100.0;

    const float4 source = float4(inputTexture.read(position));
    const float alpha = clamp(source.a, 0.0, 1.0);
    const float3 center = alpha > 0.0001 ? source.rgb / alpha : float3(0.0);

    if (amount <= 0.0001) {
        outputTexture.write(half4(source), position);
        return;
    }

    float3 blurSum = float3(0.0);
    for (int dy = -1; dy <= 1; ++dy) {
        for (int dx = -1; dx <= 1; ++dx) {
            const int x = clamp(int(position.x) + dx, 0, int(width) - 1);
            const int y = clamp(int(position.y) + dy, 0, int(height) - 1);
            const float4 sample = float4(inputTexture.read(uint2(x, y)));
            const float sampleAlpha = max(sample.a, 0.0001);
            blurSum += sample.rgb / sampleAlpha;
        }
    }
    const float3 blurred = blurSum / 9.0;

    // Unsharp mask: push the pixel away from its local blurred average,
    // scaled by Sharpen Amount.
    const float3 sharpened = center + (center - blurred) * amount;

    outputTexture.write(half4(half3(clamp(sharpened, 0.0, 1.0) * alpha), half(alpha)), position);
}
