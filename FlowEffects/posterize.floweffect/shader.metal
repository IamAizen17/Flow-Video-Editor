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

    const float levels = clamp(round(parameters->records[0].value.x), 2.0, 255.0);
    const float4 source = float4(inputTexture.read(position));
    const float alpha = clamp(source.a, 0.0, 1.0);
    const float3 straight = alpha > 0.00001 ? source.rgb / alpha : float3(0.0);
    const float3 quantized = round(straight * (levels - 1.0)) / (levels - 1.0);
    outputTexture.write(half4(half3(quantized * alpha), half(alpha)), position);
}
