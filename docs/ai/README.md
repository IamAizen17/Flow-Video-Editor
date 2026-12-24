# FLOW Intelligence

FLOW Intelligence is a standalone on-device visual-analysis workspace. It uses Apple's Vision framework for image and video analysis, while keeping request execution independent from SwiftUI and project/timeline mutation.

## User workflow

1. Open AI from the app dock.
2. Choose a tool from its category.
3. Select a photo from Photos or a video from Files, depending on the tool.
4. Configure the tool where required and run processing.
5. Review the result and its analysis summary.
6. Save supported PNG/MOV outputs to Photos, share/export any result, or add the generated file to a selected FLOW project's media bin.

Adding an output to a project copies it into that project's Media directory and updates the project manifest. It does not create a layer, clip, keyframe, effect or timeline edit. Main-editor integration is a later phase.

## Current implementation

- `Features/AI/AIWorkspaceView.swift`: tool catalogue, categories, source selection, processing UI, preview, retryable history and export actions.
- `Features/AI/FlowAIAdvancedWorkspaceView.swift`: dedicated optical-flow, similarity, registration, tracking, trajectory, Core ML, lens-smudge, person-instance, document-scan and live-scanner workflows.
- `Core/AI/FlowVisionModels.swift`: typed normalized observations and video report models.
- `Core/AI/FlowVisionEngine.swift`: still-image segmentation, OCR, classification, face analysis, barcode detection, rectangle/document/contour/horizon detection, human/animal pose, saliency, aesthetics, feature-print comparison and optical flow.
- `Core/AI/FlowVisionVideoTracker.swift`: bounded manual-ROI object tracking across sampled video frames.
- `Core/AI/FlowVisionAdvancedEngine.swift`: rectangle tracking, trajectory detection with frame-spacing-derived approximate point times, translation/homography registration, Core ML inference, lens-smudge confidence, and sampled optical-flow vectors.
- `docs/ai/advanced-vision-task.md`: advanced engine and UI acceptance checklist.
- `Core/AI/FlowVisionVideoCutoutExporter.swift`: frame-by-frame person segmentation and transparent HEVC-with-alpha MOV export.
- `Core/AI/FlowAIExportService.swift`: PNG/JSON output files and Photos save operations.
- `Core/AI/FlowAIHistoryStore.swift`: persistent bounded activity history, primary/secondary source restoration for retry, per-item/bulk deletion, and managed-output cleanup.
- `ProjectStore.addGeneratedMedia`: project media-bin import without timeline mutation.

## Export formats and limitations

- Person and foreground cutouts export as transparent PNG.
- Video person cutout exports as a transparent HEVC-with-alpha QuickTime MOV when the device encoder and source audio format support passthrough. The first source audio track is copied without re-encoding; unsupported passthrough fails explicitly rather than silently dropping audio.
- Image/video analysis and tracking export as JSON reports. Optical flow also renders a sampled motion-vector overlay; visual similarity compares feature-print distance and explicitly labels the derived score as a relative indicator, not a probability.
- Photos saving is offered for compatible image and video artifacts. JSON is shared/exported or added to project media storage. Multi-page document scans export as PDF, and live VisionKit scanning lets users tap recognized text/barcodes to copy them.
- Video analysis is sampled, not run at every source frame. The current workspace caps frame analysis to 90 samples.
- Object tracking starts from a normalized user-selected region and reports bounding boxes/confidence. It does not yet generate editor keyframes.
- Saliency, pose, detection and OCR are analysis results, not generative edits.

## Availability and privacy

The deployment target is iOS/iPadOS 17. Newer APIs and device-specific encoder support must be availability/capability checked. Image aesthetics is blocked below iOS 18 with the requested iOS 17 joke notice. Lens-smudge detection requires iOS 26 and supported hardware. VisionKit live scanning requires A12 Bionic or later and camera availability. Image aesthetics is blocked below iOS 18 with an in-app update notice. Lens-smudge detection is gated to iOS 26+ and supported hardware (A14 Bionic or M1 and later). Live DataScanner requires A12 Bionic or later and camera availability. Optical flow is resource-intensive and is sampled into a bounded vector grid. Apple Vision runs locally; selected source media is copied into app-owned temporary storage for video processing. Original media is never overwritten.

Vision does not provide speech transcription, generative fill, generative video, denoising or super-resolution. Those require separate frameworks/models and are outside this Apple Vision engine.
