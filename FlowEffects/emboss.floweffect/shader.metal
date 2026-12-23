#include <metal_stdlib>
using namespace metal;

struct FlowEffectParameterRecordV1 { uint keyHash; uint typeTag; uint flags; uint payloadOffset; float4 value; };
struct FlowEffectParameterBufferV1 { uint magic; uint version; uint recordCount; uint pathPointCount; FlowEffectParameterRecordV1 records[64]; };

inline float flow_emboss_luminance(texture2d<half, access::read> texture, int2 position) {
    const int2 maximum = int2(int(texture.get_width()) - 1, int(texture.get_height()) - 1);
    const int2 samplePosition = clamp(position, int2(0), maximum);
    const float4 sample = float4(texture.read(uint2(samplePosition)));
    const float alpha = max(sample.a, 0.00001);
    return dot(sample.rgb / alpha, float3(0.2126, 0.7152, 0.0722));
}

kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    constant FlowEffectParameterBufferV1 *parameters [[buffer(0)]],
    device const float2 *pathPoints [[buffer(1)]],
    uint2 position [[thread_position_in_grid]]
) {
    if (position.x >= outputTexture.get_width() || position.y >= outputTexture.get_height()) return;

    const int2 p = int2(position);
    const float tl = flow_emboss_luminance(inputTexture, p + int2(-1, -1));
    const float tc = flow_emboss_luminance(inputTexture, p + int2(0, -1));
    const float tr = flow_emboss_luminance(inputTexture, p + int2(1, -1));
    const float ml = flow_emboss_luminance(inputTexture, p + int2(-1, 0));
    const float mr = flow_emboss_luminance(inputTexture, p + int2(1, 0));
    const float bl = flow_emboss_luminance(inputTexture, p + int2(-1, 1));
    const float bc = flow_emboss_luminance(inputTexture, p + int2(0, 1));
    const float br = flow_emboss_luminance(inputTexture, p + int2(1, 1));
    const float gx = (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl);
    const float gy = (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr);

    const float direction = parameters->records[0].value.x * (M_PI_F / 180.0);
    const float relief = clamp(parameters->records[1].value.x, 0.0, 10.0);
    const float contrast = clamp(parameters->records[2].value.x, 0.0, 10.0);
    const float blend = clamp(parameters->records[3].value.x, 0.0, 100.0) / 100.0;
    const float directionalEdge = cos(direction) * gx + sin(direction) * gy;
    const float embossed = clamp(0.5 + directionalEdge * relief * contrast * 0.25, 0.0, 1.0);

    const float4 source = float4(inputTexture.read(position));
    const float alpha = clamp(source.a, 0.0, 1.0);
    const float3 original = alpha > 0.00001 ? source.rgb / alpha : float3(0.0);
    const float3 result = mix(float3(embossed), original, blend);
    outputTexture.write(half4(half3(result * alpha), half(alpha)), position);
}
