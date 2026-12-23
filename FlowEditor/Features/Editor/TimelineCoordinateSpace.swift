import SwiftUI

struct TimelineCoordinateSpace: Equatable {
    let transform: TimelineViewportTransform
    let laneWidth: CGFloat
    let pointsPerSecond: CGFloat
    let viewportCenterTime: Double

    init(viewport: TimelineViewportModel, laneWidth: CGFloat, frameRate: Int) {
        let transform = viewport.makeTransform(laneWidth: Double(laneWidth), frameRate: frameRate)
        self.transform = transform
        self.laneWidth = laneWidth
        self.pointsPerSecond = CGFloat(transform.pointsPerSecond)
        self.viewportCenterTime = transform.centerTime
    }

    init(laneWidth: CGFloat, pointsPerSecond: CGFloat, viewportCenterTime: Double) {
        let width = max(laneWidth.isFinite ? laneWidth : 1, 1)
        let scale = max(pointsPerSecond.isFinite ? pointsPerSecond : 0.001, 0.001)
        let offset = viewportCenterTime - Double(width / (2 * scale))
        let lower = offset.isFinite ? offset : 0
        let upper = lower + Double(width / scale)
        self.transform = TimelineViewportTransform(
            offset: lower,
            pointsPerSecond: Double(scale),
            laneWidth: Double(width),
            frameRate: 30,
            visibleTimeRange: lower...max(upper, lower)
        )
        self.laneWidth = width
        self.pointsPerSecond = scale
        self.viewportCenterTime = self.transform.centerTime
    }

    init(laneWidth: CGFloat, pointsPerSecond: CGFloat, playheadTime: Double) {
        self.init(laneWidth: laneWidth, pointsPerSecond: pointsPerSecond, viewportCenterTime: playheadTime)
    }

    var contentOffset: CGFloat {
        CGFloat(transform.x(forTime: 0))
    }

    func x(forSeconds seconds: Double) -> CGFloat {
        CGFloat(transform.x(forTime: seconds))
    }

    func seconds(forLaneX x: CGFloat) -> Double {
        let scale = Double(max(pointsPerSecond, 0.001))
        let time = viewportCenterTime + Double(x - laneWidth / 2) / scale
        return time.isFinite ? max(time, 0) : 0
    }

    func compositionFrame(forLocalFrame localFrame: Int, layerStartFrame: Int) -> Int {
        TimelineKeyframeEditing.compositionFrame(localFrame: localFrame, layerStartFrame: layerStartFrame)
    }

    func localFrame(forCompositionFrame compositionFrame: Int, layerStartFrame: Int) -> Int {
        TimelineKeyframeEditing.localFrame(compositionFrame: compositionFrame, layerStartFrame: layerStartFrame)
    }

    func x(forLocalFrame localFrame: Int, layerStartFrame: Int, frameRate: Int) -> CGFloat {
        x(forFrame: compositionFrame(forLocalFrame: localFrame, layerStartFrame: layerStartFrame), frameRate: frameRate)
    }

    func centeredX(
        forLocalFrame localFrame: Int,
        layerStartFrame: Int,
        frameRate: Int,
        itemWidth: CGFloat
    ) -> CGFloat {
        centeredX(
            forFrame: compositionFrame(forLocalFrame: localFrame, layerStartFrame: layerStartFrame),
            frameRate: frameRate,
            itemWidth: itemWidth
        )
    }

    func x(forFrame frame: Int, frameRate: Int) -> CGFloat {
        x(forSeconds: TimelineTimebase.seconds(for: frame, frameRate: frameRate))
    }

    func centeredX(forSeconds seconds: Double, itemWidth: CGFloat) -> CGFloat {
        x(forSeconds: seconds) - max(itemWidth, 0) / 2
    }

    func centeredX(forFrame frame: Int, frameRate: Int, itemWidth: CGFloat) -> CGFloat {
        x(forFrame: frame, frameRate: frameRate) - max(itemWidth, 0) / 2
    }

    func frameDelta(forTranslation translation: CGFloat, frameRate: Int) -> Int {
        transform.frameDelta(forTranslation: Double(translation), frameRate: frameRate)
    }
}
