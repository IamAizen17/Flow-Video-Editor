# Apple Vision capability catalogue for FLOW

This document distinguishes framework capabilities from implemented FLOW features. API availability varies by OS release and device; verify the deployment SDK and guard newer APIs with @available.

## Segmentation

- Person segmentation: VNGeneratePersonSegmentationRequest; produces a pixel-buffer mask for a person in an image.
- Person instance masks and foreground instance masks: use the matching Vision requests where supported by the deployment OS.
- Interactive/iterative segmentation: newer Vision APIs; availability-gate and evaluate model asset requirements before exposing them.
- Custom segmentation: VNCoreMLRequest with a compatible Core ML model.

## Detection and recognition

- Image classification: VNClassifyImageRequest.
- Human rectangles: VNDetectHumanRectanglesRequest.
- Face rectangles and landmarks: VNDetectFaceRectanglesRequest, VNDetectFaceLandmarksRequest.
- Text recognition: VNRecognizeTextRequest.
- Barcode detection: VNDetectBarcodesRequest.
- Rectangle detection: VNDetectRectanglesRequest.
- Contours: VNDetectContoursRequest.
- Horizon detection: VNHorizonRequest.
- Custom object detection/classification: Core ML models through VNCoreMLRequest.

## Tracking and motion

- Object tracking: VNTrackObjectRequest with a detected object observation as the tracking seed.
- Rectangle tracking: VNTrackRectangleRequest.
- Optical flow: VNGenerateOpticalFlowRequest.
- Trajectory detection: VNDetectTrajectoriesRequest.
- Image registration/homography: Vision image-registration requests.

Video support is built by sampling AVFoundation frames and submitting image requests. Vision is not a complete video editing or tracking UI by itself. FLOW must own frame sampling, timebase mapping, cancellation, caching and conversion of observations into timeline data.

## Body and hand pose

- 2D body pose: VNDetectHumanBodyPoseRequest.
- 3D body pose: VNDetectHumanBodyPose3DRequest on supported OS/device combinations.
- Hand pose: VNDetectHumanHandPoseRequest.
- Animal pose: supported Vision releases provide animal pose detection.

## Image intelligence

- Attention and objectness saliency: VNGenerateAttentionBasedSaliencyImageRequest, VNGenerateObjectnessBasedSaliencyImageRequest.
- Visual similarity: VNGenerateImageFeaturePrintRequest.
- Aesthetic scoring: VNCalculateImageAestheticsScoresRequest on supported OS releases.
- Lens-smudge detection: VNDetectLensSmudgeRequest, subject to hardware availability; it is not supported on every device.
- Image alignment/registration and horizon estimation can assist stabilisation and framing workflows.

## VisionKit companion APIs

VisionKit adds user-facing scanning and text interaction experiences such as Live Text, document scanning, ImageAnalyzer and DataScannerViewController. These are distinct from the lower-level Vision requests and should be selected only when their interaction model fits the FLOW workflow.

## Boundaries

- OCR recognises visible text; it does not transcribe speech. Speech transcription requires Speech or another speech-recognition system.
- Vision is not generative video/image AI. Generative fill, inpainting, denoising, super-resolution and video generation require separate models or services.
- Face landmarks do not identify a person's identity.
- Expensive analysis must not run unbounded on every frame. Sample, track between samples where appropriate, cache and cancel stale work.
- Device-specific capabilities must be checked at runtime; for example, lens-smudge detection has a newer hardware requirement than the app's iOS 17 baseline.
