import Foundation

enum TimelineTransformMutation {
    struct Result: Equatable {
        var baseTransform: TimelineTransform
        var keyframes: [TimelineKeyframe]
    }

    static func applying(
        updated: TimelineTransform,
        baseline: TimelineTransform,
        baseTransform: TimelineTransform,
        keyframes: [TimelineKeyframe],
        frame: Int,
        autoKeyframeEnabled: Bool
    ) -> Result {
        var result = Result(baseTransform: baseTransform, keyframes: keyframes)
        let frame = max(frame, 0)

        func apply(
            _ property: String,
            changed: Bool,
            value: TimelineKeyframeValue,
            updateBase: (inout TimelineTransform) -> Void
        ) {
            guard changed else { return }
            if autoKeyframeEnabled || result.keyframes.contains(where: { $0.property == property }) {
                result.keyframes = TimelineGraphEngine.addKeyframe(
                    result.keyframes,
                    property: property,
                    frame: frame,
                    value: value,
                    interpolation: .easeInOut
                )
            } else {
                updateBase(&result.baseTransform)
            }
        }

        apply(
            "position",
            changed: baseline.positionX != updated.positionX || baseline.positionY != updated.positionY,
            value: .vector2(updated.positionX, updated.positionY)
        ) { transform in
            transform.positionX = updated.positionX
            transform.positionY = updated.positionY
        }
        apply(
            "anchor",
            changed: baseline.anchorX != updated.anchorX || baseline.anchorY != updated.anchorY,
            value: .vector2(updated.anchorX, updated.anchorY)
        ) { transform in
            transform.anchorX = updated.anchorX
            transform.anchorY = updated.anchorY
        }
        apply(
            "scale",
            changed: baseline.scaleX != updated.scaleX || baseline.scaleY != updated.scaleY,
            value: .vector2(updated.scaleX, updated.scaleY)
        ) { transform in
            transform.scaleX = updated.scaleX
            transform.scaleY = updated.scaleY
        }
        apply(
            "rotation",
            changed: baseline.rotation != updated.rotation,
            value: .scalar(updated.rotation)
        ) { transform in
            transform.rotation = updated.rotation
        }
        apply(
            "skew",
            changed: baseline.skewX != updated.skewX || baseline.skewY != updated.skewY,
            value: .vector2(updated.skewX, updated.skewY)
        ) { transform in
            transform.skewX = updated.skewX
            transform.skewY = updated.skewY
        }
        apply(
            "opacity",
            changed: baseline.opacity != updated.opacity,
            value: .scalar(updated.opacity)
        ) { transform in
            transform.opacity = updated.opacity
        }

        result.keyframes = TimelineKeyframeEditing.canonicalized(result.keyframes)
        return result
    }
}
