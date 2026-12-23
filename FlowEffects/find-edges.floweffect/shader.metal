#include <metal_stdlib>
using namespace metal;

struct FlowEffectParameterRecordV1 { uint keyHash; uint typeTag; uint flags; uint payloadOffset; float4 value; };
struct FlowEffectParameterBufferV1 { uint magic; uint version; uint recordCount; uint pathPointCount; FlowEffectParameterRecordV1 records[64]; };

inline float flow_luminance(texture2d<half, access::read> texture, int2 position) {
    const int2 maximum = int2(int(texture.get_width()) - 1, int(texture.get_height()) - 1);
    const int2 clampedPosition = clamp(position, int2(0), maximum);
    const float4 sample = float4(texture.read(uint2(clampedPosition)));
    const float alpha = max(sample.a, 0.0001);
    const float3 straight = sample.rgb / alpha;
    return dot(straight, float3(0.2126, 0.7152, 0.0722));
}

kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    constant FlowEffectParameterBufferV1 *parameters [[buffer(0)]],
    device const float2 *pathPoints [[buffer(1)]],
    uint2 position [[thread_position_in_grid]]
) {
    const uint width = outputTexture.get_width();
    const uint height = outputTexture.get_height();
    if (position.x >= width || position.y >= height) return;

    const int2 p = int2(position);
    const float tl = flow_luminance(inputTexture, p + int2(-1, -1));
    const float tc = flow_luminance(inputTexture, p + int2(0, -1));
    const float tr = flow_luminance(inputTexture, p + int2(1, -1));
    const float ml = flow_luminance(inputTexture, p + int2(-1, 0));
    const float mr = flow_luminance(inputTexture, p + int2(1, 0));
    const float bl = flow_luminance(inputTexture, p + int2(-1, 1));
    const float bc = flow_luminance(inputTexture, p + int2(0, 1));
    const float br = flow_luminance(inputTexture, p + int2(1, 1));
    const float gx = (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl);
    const float gy = (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr);
    float edge = clamp(length(float2(gx, gy)), 0.0, 1.0);
    if (parameters->records[0].value.x >= 0.5) edge = 1.0 - edge;

    const float4 source = float4(inputTexture.read(position));
    const float alpha = clamp(source.a, 0.0, 1.0);
    const float3 straightSource = alpha > 0.0001 ? source.rgb / alpha : float3(0.0);
    const float blend = clamp(parameters->records[1].value.x, 0.0, 100.0) / 100.0;
    const float3 result = mix(float3(edge), straightSource, blend);
    outputTexture.write(half4(half3(clamp(result, 0.0, 1.0) * alpha), half(alpha)), position);
}