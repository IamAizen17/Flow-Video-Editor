#include <metal_stdlib>
using namespace metal;

struct FlowEffectParameterRecordV2 { uint keyHash; uint typeTag; uint flags; uint payloadOffset; float4 value; };
struct FlowEffectParameterBufferV2 { uint magic; uint version; uint recordCount; uint pathPointCount; FlowEffectParameterRecordV2 records[64]; };

kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    constant FlowEffectParameterBufferV2 *parameters [[buffer(0)]],
    device const float2 *pathPoints [[buffer(1)]],
    uint2 position [[thread_position_in_grid]]
) {
    if (position.x >= outputTexture.get_width() || position.y >= outputTexture.get_height()) return;
    const float4 source = float4(inputTexture.read(position));
    const float alpha = clamp(source.a, 0.0, 1.0);
    const float3 straight = alpha > 0.0001 ? source.rgb / alpha : float3(0.0);

    const float inputBlack = clamp(parameters->records[0].value.x, 0.0, 255.0) / 255.0;
    const float inputWhite = clamp(parameters->records[1].value.x, 0.0, 255.0) / 255.0;
    const float gamma = max(parameters->records[2].value.x, 0.01);
    const float outputBlack = clamp(parameters->records[3].value.x, 0.0, 255.0) / 255.0;
    const float outputWhite = clamp(parameters->records[4].value.x, 0.0, 255.0) / 255.0;
    const bool clipToOutput = parameters->records[5].value.x >= 0.5;

    const float inputRange = max(inputWhite - inputBlack, 0.0001);
    float3 normalized = (straight - inputBlack) / inputRange;
    if (clipToOutput) normalized = clamp(normalized, 0.0, 1.0);
    const float3 gammaCorrected = sign(normalized) * pow(abs(normalized), float3(1.0 / gamma));
    float3 result = mix(float3(outputBlack), float3(outputWhite), gammaCorrected);
    if (clipToOutput) result = clamp(result, min(outputBlack, outputWhite), max(outputBlack, outputWhite));
    outputTexture.write(half4(half3(clamp(result, 0.0, 1.0) * alpha), half(alpha)), position);
}