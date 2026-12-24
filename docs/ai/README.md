# FLOW Intelligence

FLOW Intelligence is the app's on-device visual-analysis workspace. The initial implementation uses Apple Vision and keeps analysis services separate from SwiftUI, project persistence and timeline mutation.

## Initial capability

The first enabled workflow is still-image Person Cutout. It uses VNGeneratePersonSegmentationRequest and returns a transparent image. The source image is never overwritten. The result can be shared from the tool workspace.

## Architecture

- Features/AI/AIWorkspaceView.swift: AI page, category browser and tool workspaces.
- Core/AI/FlowVisionService.swift: Vision request execution and image result generation.
- Future video analysis belongs in Core/AI and should use bounded AVFoundation frame sampling.
- Timeline changes must go through the existing command/history boundary; Vision services must not mutate projects directly.

## Availability policy

The app targets iOS/iPadOS 17. Use compatible VN request APIs for the baseline. Newer Swift Vision APIs must be availability-gated. A Vision request being available in the SDK does not mean its FLOW workflow is implemented.

## Performance and privacy

Run analysis away from the main actor, bound concurrent work, support cancellation, avoid running expensive inference on every playback frame, and cache only with stable source/request identity. Image analysis is performed on-device. Original media remains unchanged.
