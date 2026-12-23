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

float3 rgbToHsl(float3 color) {
    float maximum = max(color.r, max(color.g, color.b));
    float minimum = min(color.r, min(color.g, color.b));
    float lightness = (maximum + minimum) * 0.5;
    if (maximum - minimum < 0.00001) return float3(0.0, 0.0, lightness);
    float delta = maximum - minimum;
    float saturation = lightness > 0.5 ? delta / max(2.0 - maximum - minimum, 0.00001) : delta / max(maximum + minimum, 0.00001);
    float hue;
    if (maximum == color.r) hue = (color.g - color.b) / delta + (color.g < color.b ? 6.0 : 0.0);
    else if (maximum == color.g) hue = (color.b - color.r) / delta + 2.0;
    else hue = (color.r - color.g) / delta + 4.0;
    return float3(hue / 6.0, saturation, lightness);
}

float3 hslToRgb(float3 hsl) {
    float h = fract(hsl.x);
    float s = clamp(hsl.y, 0.0, 1.0);
    float l = clamp(hsl.z, 0.0, 1.0);
    if (s < 0.00001) return float3(l);
    float q = l < 0.5 ? l * (1.0 + s) : l + s - l * s;
    float p = 2.0 * l - q;
    return float3(hueChannel(p, q, h + 1.0 / 3.0), hueChannel(p, q, h), hueChannel(p, q, h - 1.0 / 3.0));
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
    const float3 straight = source.a > 0.00001 ? source.rgb / source.a : float3(0.0);
    float3 hsl = rgbToHsl(clamp(straight, 0.0, 1.0));
    const uint channel = uint(max(parameters->records[0].value.x, 0.0) + 0.5);

    float hueAmount = 0.0;
    float saturationAmount = 0.0;
    float lightnessAmount = 0.0;
    float centerHue = 0.0;
    if (channel == 0) {
        hueAmount = parameters->records[1].value.x;
        saturationAmount = parameters->records[2].value.x;
        lightnessAmount = parameters->records[3].value.x;
    } else {
        centerHue = float(channel - 1) / 6.0;
        const uint recordIndex = 4 + (channel - 1) * 3;
        hueAmount = parameters->records[recordIndex].value.x;
        saturationAmount = parameters->records[recordIndex + 1].value.x;
        lightnessAmount = parameters->records[recordIndex + 2].value.x;
    }

    float channelWeight = 1.0;
    if (channel != 0) {
        const float hueDistance = abs(fract(hsl.x - centerHue + 0.5) - 0.5);
        channelWeight = 1.0 - smoothstep(15.0 / 360.0, 45.0 / 360.0, hueDistance);
    }

    const bool colorize = parameters->records[22].value.x >= 0.5;
    if (colorize) {
        float3 colorized = hsl;
        colorized.x = parameters->records[23].value.x / 360.0;
        colorized.y = parameters->records[24].value.x / 100.0;
        colorized.z = clamp(colorized.z + parameters->records[25].value.x / 100.0, 0.0, 1.0);
        hsl = mix(hsl, colorized, channelWeight);
    } else {
        hsl.x = fract(hsl.x + hueAmount / 360.0 * channelWeight);
        hsl.y = clamp(hsl.y * (1.0 + saturationAmount / 100.0 * channelWeight), 0.0, 1.0);
        hsl.z = clamp(hsl.z + lightnessAmount / 100.0 * channelWeight, 0.0, 1.0);
    }

    const float3 result = hslToRgb(hsl);
    outputTexture.write(half4(half3(result * source.a), half(source.a)), position);
}
