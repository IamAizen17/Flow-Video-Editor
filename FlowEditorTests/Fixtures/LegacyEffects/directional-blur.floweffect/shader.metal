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
    const uint width = outputTexture.get_width();
    const uint height = outputTexture.get_height();
    if (position.x >= width || position.y >= height) return;

    const float blurLength = clamp(parameters->records[0].value.x, 0.0, 1000.0);
    const float direction = parameters->records[1].value.x * (M_PI_F / 180.0);
    const float2 axis = float2(cos(direction), sin(direction));
    const int2 maximum = int2(int(inputTexture.get_width()) - 1, int(inputTexture.get_height()) - 1);
    const float2 center = float2(position);
    constexpr int sampleCount = 33;
    float4 accumulated = float4(0.0);
    float totalWeight = 0.0;
    for (int sample = 0; sample < sampleCount; ++sample) {
        const float t = (float(sample) / float(sampleCount - 1)) - 0.5;
        const float normalizedDistance = t / 0.22;
        const float weight = exp(-0.5 * normalizedDistance * normalizedDistance);
        const float2 samplePoint = center + axis * (t * blurLength);
        const int2 pixel = clamp(int2(round(samplePoint)), int2(0), maximum);
        accumulated += float4(inputTexture.read(uint2(pixel))) * weight;
        totalWeight += weight;
    }
    accumulated /= max(totalWeight, 0.0001);
    outputTexture.write(half4(accumulated), position);
}
