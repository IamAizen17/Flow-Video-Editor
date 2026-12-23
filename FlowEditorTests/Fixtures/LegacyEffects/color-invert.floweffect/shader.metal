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

struct FlowEffectRenderContextV2 {
    int4 inputRegion;
    int4 outputRegion;
    int4 sourceExtent;
    uint4 counts;
    int4 temporalOffsets[9];
};

inline uint2 flowInputPosition(
    uint2 outputPosition,
    texture2d<half, access::read> inputTexture,
    constant FlowEffectRenderContextV2 *renderContext
) {
    const int2 globalPosition = int2(outputPosition) + renderContext->outputRegion.xy;
    const int2 localPosition = globalPosition - renderContext->inputRegion.xy;
    const int2 maximum = int2(inputTexture.get_width(), inputTexture.get_height()) - 1;
    return uint2(clamp(localPosition, int2(0), maximum));
}



float hueChannel(float p, float q, float t) {
    if (t < 0.0) t += 1.0;
    if (t > 1.0) t -= 1.0;
    if (t < 1.0 / 6.0) return p + (q - p) * 6.0 * t;
    if (t < 1.0 / 2.0) return q;
    if (t < 2.0 / 3.0) return p + (q - p) * (2.0 / 3.0 - t) * 6.0;
    return p;
}

float3 rgbToHLS(float3 color) {
    const float maximum = max(color.r, max(color.g, color.b));
    const float minimum = min(color.r, min(color.g, color.b));
    const float lightness = (maximum + minimum) * 0.5;
    if (maximum - minimum < 0.00001) return float3(0.0, 0.0, lightness);
    const float delta = maximum - minimum;
    const float saturation = lightness > 0.5
        ? delta / max(2.0 - maximum - minimum, 0.00001)
        : delta / max(maximum + minimum, 0.00001);
    float hue;
    if (maximum == color.r) hue = (color.g - color.b) / delta + (color.g < color.b ? 6.0 : 0.0);
    else if (maximum == color.g) hue = (color.b - color.r) / delta + 2.0;
    else hue = (color.r - color.g) / delta + 4.0;
    return float3(hue / 6.0, saturation, lightness);
}

float3 hlsToRGB(float3 hls) {
    const float h = fract(hls.x);
    const float s = clamp(hls.y, 0.0, 1.0);
    const float l = clamp(hls.z, 0.0, 1.0);
    if (s < 0.00001) return float3(l);
    const float q = l < 0.5 ? l * (1.0 + s) : l + s - l * s;
    const float p = 2.0 * l - q;
    return float3(
        hueChannel(p, q, h + 1.0 / 3.0),
        hueChannel(p, q, h),
        hueChannel(p, q, h - 1.0 / 3.0)
    );
}

float3 rgbToYIQ(float3 color) {
    const float y = dot(color, float3(0.299, 0.587, 0.114));
    const float i = dot(color, float3(0.596, -0.274, -0.322));
    const float q = dot(color, float3(0.211, -0.523, 0.312));
    return float3(y, (i + 0.5957) / 1.1914, (q + 0.5226) / 1.0452);
}

float3 yiqToRGB(float3 yiq) {
    const float i = yiq.y * 1.1914 - 0.5957;
    const float q = yiq.z * 1.0452 - 0.5226;
    return float3(
        yiq.x + 0.9563 * i + 0.6210 * q,
        yiq.x - 0.2721 * i - 0.6474 * q,
        yiq.x - 1.1070 * i + 1.7046 * q
    );
}

kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    array<texture2d<half, access::read>, 8> layerTextures [[texture(2)]],
    array<texture2d<half, access::read>, 33> temporalTextures [[texture(10)]],
    constant FlowEffectRenderContextV2 *renderContext [[buffer(2)]],

    constant FlowEffectParameterBufferV2 *parameters [[buffer(0)]],
    device const float2 *pathPoints [[buffer(1)]],
    uint2 position [[thread_position_in_grid]]
) {
    if (position.x >= outputTexture.get_width() || position.y >= outputTexture.get_height()) return;

    const float4 source = float4(inputTexture.read(flowInputPosition(position, inputTexture, renderContext)));
    const float sourceAlpha = clamp(source.a, 0.0, 1.0);
    const float3 originalStraight = sourceAlpha > 0.00001 ? source.rgb / sourceAlpha : float3(0.0);
    float3 invertedStraight = originalStraight;
    float invertedAlpha = sourceAlpha;
    const uint channel = uint(max(parameters->records[0].value.x, 0.0) + 0.5);

    switch (channel) {
        case 0:
            invertedStraight = 1.0 - originalStraight;
            break;
        case 1:
            invertedStraight.r = 1.0 - originalStraight.r;
            break;
        case 2:
            invertedStraight.g = 1.0 - originalStraight.g;
            break;
        case 3:
            invertedStraight.b = 1.0 - originalStraight.b;
            break;
        case 4:
        case 5:
        case 6:
        case 7: {
            float3 hls = rgbToHLS(clamp(originalStraight, 0.0, 1.0));
            if (channel == 4) hls = 1.0 - hls;
            else if (channel == 5) hls.x = 1.0 - hls.x;
            else if (channel == 6) hls.z = 1.0 - hls.z;
            else hls.y = 1.0 - hls.y;
            invertedStraight = hlsToRGB(hls);
            break;
        }
        case 8:
        case 9:
        case 10:
        case 11: {
            float3 yiq = rgbToYIQ(clamp(originalStraight, 0.0, 1.0));
            if (channel == 8) yiq = 1.0 - yiq;
            else if (channel == 9) yiq.x = 1.0 - yiq.x;
            else if (channel == 10) yiq.y = 1.0 - yiq.y;
            else yiq.z = 1.0 - yiq.z;
            invertedStraight = clamp(yiqToRGB(yiq), 0.0, 1.0);
            break;
        }
        case 12:
            invertedAlpha = 1.0 - sourceAlpha;
            break;
        default:
            break;
    }

    const float blendWithOriginal = clamp(parameters->records[1].value.x / 100.0, 0.0, 1.0);
    const float effectAmount = 1.0 - blendWithOriginal;
    const float3 resultStraight = mix(originalStraight, invertedStraight, effectAmount);
    const float resultAlpha = mix(sourceAlpha, invertedAlpha, effectAmount);
    outputTexture.write(
        half4(half3(resultStraight * resultAlpha), half(resultAlpha)),
        position
    );
}
