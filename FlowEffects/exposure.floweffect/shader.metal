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

inline float3 flow_exposure_srgb_to_linear(float3 value) {
    const float3 positive = max(value, 0.0);
    const float3 linearSegment = positive / 12.92;
    const float3 nonlinearSegment = pow((positive + 0.055) / 1.055, float3(2.4));
    return select(nonlinearSegment, linearSegment, positive <= 0.04045);
}

inline float3 flow_exposure_linear_to_srgb(float3 value) {
    const float3 positive = max(value, 0.0);
    const float3 linearSegment = value * 12.92;
    const float3 nonlinearSegment = 1.055 * pow(positive, float3(1.0 / 2.4)) - 0.055;
    return select(nonlinearSegment, linearSegment, value <= 0.0031308);
}

inline float3 flow_exposure_apply_channel(
    float3 value,
    float3 exposureStops,
    float3 offset,
    float3 gammaCorrection
) {
    const float3 exposed = value * exp2(exposureStops) + offset;
    const float3 gamma = max(gammaCorrection, float3(0.1));
    return sign(exposed) * pow(abs(exposed), 1.0 / gamma);
}

kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    constant FlowEffectParameterBufferV1 *parameters [[buffer(0)]],
    device const float2 *pathPoints [[buffer(1)]],
    uint2 position [[thread_position_in_grid]]
) {
    if (position.x >= outputTexture.get_width() || position.y >= outputTexture.get_height()) return;

    // ABI v2 records follow typedParameters order:
    // 0 Channel; 1-3 Master; 4-6 Red; 7-9 Green; 10-12 Blue; 13 Bypass Linear Light Conversion.
    const bool individualChannels = parameters->records[0].value.x >= 0.5;
    const bool bypassLinearLightConversion = parameters->records[13].value.x >= 0.5;

    float3 exposureStops;
    float3 offset;
    float3 gammaCorrection;
    if (individualChannels) {
        exposureStops = float3(
            parameters->records[4].value.x,
            parameters->records[7].value.x,
            parameters->records[10].value.x
        );
        offset = float3(
            parameters->records[5].value.x,
            parameters->records[8].value.x,
            parameters->records[11].value.x
        );
        gammaCorrection = float3(
            parameters->records[6].value.x,
            parameters->records[9].value.x,
            parameters->records[12].value.x
        );
    } else {
        exposureStops = float3(parameters->records[1].value.x);
        offset = float3(parameters->records[2].value.x);
        gammaCorrection = float3(parameters->records[3].value.x);
    }

    const float4 source = float4(inputTexture.read(position));
    const float alpha = clamp(source.a, 0.0, 1.0);
    const float3 straight = alpha > 0.0001 ? source.rgb / alpha : float3(0.0);
    const float3 working = bypassLinearLightConversion ? straight : flow_exposure_srgb_to_linear(straight);
    const float3 adjusted = flow_exposure_apply_channel(working, exposureStops, offset, gammaCorrection);
    const float3 result = bypassLinearLightConversion ? adjusted : flow_exposure_linear_to_srgb(adjusted);

    outputTexture.write(half4(half3(result * alpha), half(alpha)), position);
}
