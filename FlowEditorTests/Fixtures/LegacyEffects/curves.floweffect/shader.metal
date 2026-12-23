#include <metal_stdlib>
using namespace metal;

struct FlowEffectParameterRecordV2 {
    uint keyHash;
    uint typeTag;
    uint flags;
    uint payloadOffset;
    float4 value;
};
struct FlowEffectParameterBufferV2 {
    uint magic;
    uint version;
    uint recordCount;
    uint pathPointCount;
    FlowEffectParameterRecordV2 records[64];
};

inline float evaluateCurve(
    float input,
    constant FlowEffectParameterRecordV2 *curveRecord,
    device const float2 *pathPoints
) {
    const uint count = uint(max(curveRecord->value.x, 0.0));
    if (count < 2) return input;

    const uint offset = curveRecord->payloadOffset;
    const float x = clamp(input, 0.0, 1.0);
    uint lower = 1;
    uint upper = count - 1;

    while (lower < upper) {
        const uint middle = lower + (upper - lower) / 2;
        if (x <= pathPoints[offset + middle].x) {
            upper = middle;
        } else {
            lower = middle + 1;
        }
    }

    const uint index = lower;
    const float2 previous = pathPoints[offset + index - 1];
    const float2 current = pathPoints[offset + index];
    const float dx = max(current.x - previous.x, 0.00001);
    const float t = clamp((x - previous.x) / dx, 0.0, 1.0);
    const float2 before = index > 1 ? pathPoints[offset + index - 2] : previous;
    const float2 after = index + 1 < count ? pathPoints[offset + index + 1] : current;
    const float tangentStart = (current.y - before.y) / max(current.x - before.x, 0.00001);
    const float tangentEnd = (after.y - previous.y) / max(after.x - previous.x, 0.00001);
    const float t2 = t * t;
    const float t3 = t2 * t;
    const float value =
        (2.0 * t3 - 3.0 * t2 + 1.0) * previous.y +
        (t3 - 2.0 * t2 + t) * dx * tangentStart +
        (-2.0 * t3 + 3.0 * t2) * current.y +
        (t3 - t2) * dx * tangentEnd;
    return clamp(value, 0.0, 1.0);
}

kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    constant FlowEffectParameterBufferV2 *parameters [[buffer(0)]],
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

    float3 rgb = clamp(float3(source.rgb) / alpha, 0.0, 1.0);
    const uint channel = uint(max(parameters->records[0].value.x, 0.0));
    constant FlowEffectParameterRecordV2 *curveRecord = &parameters->records[1];

    if (channel == 0 || channel == 1) rgb.r = evaluateCurve(rgb.r, curveRecord, pathPoints);
    if (channel == 0 || channel == 2) rgb.g = evaluateCurve(rgb.g, curveRecord, pathPoints);
    if (channel == 0 || channel == 3) rgb.b = evaluateCurve(rgb.b, curveRecord, pathPoints);

    outputTexture.write(half4(half3(clamp(rgb, 0.0, 1.0) * alpha), half(alpha)), position);
}
