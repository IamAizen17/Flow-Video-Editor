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
    const float4 source = float4(inputTexture.read(position));
    const float brightness = clamp(parameters->records[0].value.x, -100.0, 100.0) / 100.0;
    const float contrastPercent = clamp(parameters->records[1].value.x, -100.0, 300.0);
    const float contrast = (contrastPercent + 100.0) / 100.0;
    const bool useLegacy = parameters->records[2].value.x >= 0.5;

    float3 adjusted;
    if (useLegacy) {
        adjusted = (source.rgb - 0.5) * contrast + 0.5 + brightness;
    } else {
        const float3 lifted = source.rgb + brightness;
        const float3 pivoted = (lifted - 0.5) * contrast + 0.5;
        const float3 softClipped = smoothstep(float3(-0.25), float3(1.25), pivoted);
        adjusted = mix(pivoted, softClipped, step(1.0, abs(contrast - 1.0)));
    }
    outputTexture.write(half4(half3(clamp(adjusted, 0.0, 1.0)), half(source.a)), position);
}