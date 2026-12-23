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

kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    constant FlowEffectParameterBufferV1 *parameters [[buffer(0)]],
    device const float2 *pathPoints [[buffer(1)]],
    uint2 position [[thread_position_in_grid]]
) {
    if (position.x >= outputTexture.get_width() || position.y >= outputTexture.get_height()) return;

    const half4 source = inputTexture.read(position);
    const float alpha = clamp(float(source.a), 0.0, 1.0);
    if (alpha <= 0.0001) {
        outputTexture.write(half4(0.0h), position);
        return;
    }

    const float3 original = clamp(float3(source.rgb) / alpha, 0.0, 1.0);
    const float3 highlights = parameters->records[0].value.rgb;
    const float3 midtones = parameters->records[1].value.rgb;
    const float3 shadows = parameters->records[2].value.rgb;
    const float blendWithOriginal = clamp(parameters->records[3].value.x / 100.0, 0.0, 1.0);

    const float luminance = dot(original, float3(0.2126, 0.7152, 0.0722));
    float3 mapped;
    if (luminance < 0.5) {
        const float shadowMix = smoothstep(0.0, 0.5, luminance);
        mapped = mix(shadows, midtones, shadowMix);
    } else {
        const float highlightMix = smoothstep(0.5, 1.0, luminance);
        mapped = mix(midtones, highlights, highlightMix);
    }

    const float3 result = clamp(mix(mapped, original, blendWithOriginal), 0.0, 1.0);
    outputTexture.write(half4(half3(result * alpha), half(alpha)), position);
}
