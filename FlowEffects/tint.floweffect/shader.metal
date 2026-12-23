#include <metal_stdlib>
using namespace metal;

struct FlowEffectParameterRecordV1 { uint keyHash; uint typeTag; uint flags; uint payloadOffset; float4 value; };
struct FlowEffectParameterBufferV1 { uint magic; uint version; uint recordCount; uint pathPointCount; FlowEffectParameterRecordV1 records[64]; };

kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    constant FlowEffectParameterBufferV1 *parameters [[buffer(0)]],
    device const float2 *pathPoints [[buffer(1)]],
    uint2 position [[thread_position_in_grid]]
) {
    if (position.x >= outputTexture.get_width() || position.y >= outputTexture.get_height()) return;

    const float4 source = float4(inputTexture.read(position));
    const float alpha = clamp(source.a, 0.0, 1.0);
    const float3 original = alpha > 0.00001 ? source.rgb / alpha : float3(0.0);
    const float luminance = dot(original, float3(0.2126, 0.7152, 0.0722));
    const float3 mapBlack = parameters->records[0].value.rgb;
    const float3 mapWhite = parameters->records[1].value.rgb;
    const float amount = clamp(parameters->records[2].value.x, 0.0, 100.0) / 100.0;
    const float3 mapped = mix(mapBlack, mapWhite, luminance);
    const float3 result = mix(original, mapped, amount);
    outputTexture.write(half4(half3(result * alpha), half(alpha)), position);
}
