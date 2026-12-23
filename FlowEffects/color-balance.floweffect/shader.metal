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

// Record order matches effects.json "typedParameters": 0 = shadowRed, 1 = shadowGreen,
// 2 = shadowBlue, 3 = midtoneRed, 4 = midtoneGreen, 5 = midtoneBlue, 6 = highlightRed,
// 7 = highlightGreen, 8 = highlightBlue (all -100..100), 9 = preserveLuminosity (bool)
//
// Note: Photoshop/After Effects' exact shadow/midtone/highlight weighting
// curves for Color Balance aren't publicly documented as an exact formula.
// This uses a standard smooth luminance-based weighting (each range peaks
// near its own tonal zone and tapers into its neighbors) as a close,
// commonly-used approximation.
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
    const float3 straight = alpha > 0.0001 ? source.rgb / alpha : float3(0.0);

    const float3 shadowShift = float3(parameters->records[0].value.x, parameters->records[1].value.x, parameters->records[2].value.x) / 100.0;
    const float3 midtoneShift = float3(parameters->records[3].value.x, parameters->records[4].value.x, parameters->records[5].value.x) / 100.0;
    const float3 highlightShift = float3(parameters->records[6].value.x, parameters->records[7].value.x, parameters->records[8].value.x) / 100.0;
    const bool preserveLuminosity = parameters->records[9].value.x >= 0.5;

    const float luminance = clamp(dot(straight, float3(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
    const float shadowWeight = clamp(1.0 - luminance * 2.0, 0.0, 1.0);
    const float highlightWeight = clamp((luminance - 0.5) * 2.0, 0.0, 1.0);
    const float midtoneWeight = clamp(1.0 - shadowWeight - highlightWeight, 0.0, 1.0);

    float3 result = straight
        + shadowShift * shadowWeight * 0.5
        + midtoneShift * midtoneWeight * 0.5
        + highlightShift * highlightWeight * 0.5;
    result = clamp(result, 0.0, 1.0);

    if (preserveLuminosity) {
        const float resultLuminance = max(dot(result, float3(0.2126, 0.7152, 0.0722)), 0.0001);
        result *= luminance / resultLuminance;
    }

    outputTexture.write(half4(half3(clamp(result, 0.0, 1.0) * alpha), half(alpha)), position);
}
