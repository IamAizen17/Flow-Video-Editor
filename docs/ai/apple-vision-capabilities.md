# Apple Vision capability catalogue for FLOW

This catalogue separates framework-level APIs from complete FLOW workflows. The app minimum is iOS/iPadOS 17. Use the original `VN*` request API for the baseline and gate newer APIs or hardware-specific features at runtime.

## Implemented in the current engine source

| Capability | Apple API | FLOW workflow |
|---|---|---|
| Person segmentation | `VNGeneratePersonSegmentationRequest` | Still-image transparent PNG cutout; video-frame segmentation for transparent MOV export |
| Foreground instance masks | `VNGenerateForegroundInstanceMaskRequest` | Still-image foreground cutout PNG |
| Text recognition | `VNRecognizeTextRequest` | OCR text, confidence and normalized bounds in JSON |
| Image classification | `VNClassifyImageRequest` | Ranked labels and confidence |
| Face detection/landmarks | `VNDetectFaceLandmarksRequest` | Face bounds, roll/yaw and capture-quality analysis |
| Human rectangles | `VNDetectHumanRectanglesRequest` | Normalized human bounds |
| Barcodes | `VNDetectBarcodesRequest` | Payload, symbology, confidence and bounds |
| Rectangles | `VNDetectRectanglesRequest` | Normalized corners and confidence |
| Document regions | `VNDetectDocumentSegmentationRequest` | Document quadrilaterals |
| Contours | `VNDetectContoursRequest` | Contour count |
| Horizon | `VNDetectHorizonRequest` | Horizon angle |
| 2D human pose | `VNDetectHumanBodyPoseRequest` | Named normalized joints |
| 3D human pose | `VNDetectHumanBodyPose3DRequest` | Camera-relative 3D joint positions (iOS 17+) |
| Hand pose | `VNDetectHumanHandPoseRequest` | Named normalized hand joints |
| Animal pose | `VNDetectAnimalBodyPoseRequest` | Named normalized animal joints (iOS 17+) |
| Attention/objectness saliency | `VNGenerateAttentionBasedSaliencyImageRequest`, `VNGenerateObjectnessBasedSaliencyImageRequest` | Salient-region bounds in analysis JSON |
| Aesthetics | `VNCalculateImageAestheticsScoresRequest` | Overall aesthetics score |
| Visual similarity | `VNGenerateImageFeaturePrintRequest` | Feature-print distance comparison |
| Optical flow | `VNGenerateOpticalFlowRequest` | Raw two-component flow pixel buffer |
| Video object tracking | `VNTrackObjectRequest`, `VNSequenceRequestHandler` | Bounded normalized bounding-box samples |

Source presence does not mean every tool UI and export path has passed acceptance testing. See `task.md` for the verification gates.

## Additional Vision capabilities to evaluate

- Person-instance masks via `VNGeneratePersonInstanceMaskRequest`, allowing individual people in a group to be selected separately.
- Rectangle tracking via `VNTrackRectangleRequest`.
- Trajectory detection via `VNDetectTrajectoriesRequest`.
- Homographic and translational image registration.
- Lens-smudge detection, subject to supported hardware.
- Custom Core ML models through `VNCoreMLRequest`.
- Interactive segmentation and newer Swift-only Vision requests, with explicit OS availability checks.

## Video processing rules

Vision processes frames and observations; it does not provide a complete video editing pipeline. FLOW owns AVFoundation frame extraction, timebase mapping, preferred-transform handling, sampling density, cancellation, memory limits and output encoding. Expensive optical-flow inference is performed only on selected equal-sized frame pairs. Object tracking uses a sequence handler and a nominated initial region.

The current transparent-video exporter uses HEVC with alpha when the writer reports support. It currently writes a silent MOV; audio muxing is a separate task. HEVC-with-alpha is not assumed to be supported by every device or simulator.

## VisionKit companion APIs

VisionKit provides higher-level document scanning, Live Text interaction, ImageAnalyzer and DataScanner experiences. These are separate from the lower-level Vision request engine and should be adopted only where their interaction model fits FLOW.

## Boundaries

- OCR recognises visible text; it does not transcribe speech.
- Face landmarks and face rectangles do not identify a person's identity.
- Vision is not generative AI. Generative fill, inpainting, denoising, super-resolution and video generation require separate models/services.
- Normalized Vision points use a lower-left origin; convert them deliberately before presenting in top-left-origin UI or timeline coordinates.
- Optical flow is resource-intensive; Apple's documentation recommends one request at a time and prompt release.
