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
    const uint outWidth = outputTexture.get_width();
    const uint outHeight = outputTexture.get_height();
    if (position.x >= outWidth || position.y >= outHeight) return;

    const uint sourceWidth = inputTexture.get_width();
    const uint sourceHeight = inputTexture.get_height();
    const uint hBlocks = max(uint(round(parameters->records[0].value.x)), 1u);
    const uint vBlocks = max(uint(round(parameters->records[1].value.x)), 1u);
    const bool sharpColors = parameters->records[2].value.x >= 0.5;
    const float blockWidth = float(sourceWidth) / float(hBlocks);
    const float blockHeight = float(sourceHeight) / float(vBlocks);
    const uint blockX = min(uint(float(position.x) / blockWidth), hBlocks - 1);
    const uint blockY = min(uint(float(position.y) / blockHeight), vBlocks - 1);
    const float originX = float(blockX) * blockWidth;
    const float originY = float(blockY) * blockHeight;

    float4 accumulated = float4(0.0);
    if (sharpColors) {
        const uint sampleX = min(uint(originX + blockWidth * 0.5), sourceWidth - 1);
        const uint sampleY = min(uint(originY + blockHeight * 0.5), sourceHeight - 1);
        accumulated = float4(inputTexture.read(uint2(sampleX, sampleY)));
    } else {
        constexpr int grid = 4;
        for (int gy = 0; gy < grid; ++gy) {
            for (int gx = 0; gx < grid; ++gx) {
                const float fx = originX + (float(gx) + 0.5) * (blockWidth / float(grid));
                const float fy = originY + (float(gy) + 0.5) * (blockHeight / float(grid));
                const uint sx = min(uint(fx), sourceWidth - 1);
                const uint sy = min(uint(fy), sourceHeight - 1);
                accumulated += float4(inputTexture.read(uint2(sx, sy)));
            }
        }
        accumulated /= 16.0;
    }
    outputTexture.write(half4(accumulated), position);
}