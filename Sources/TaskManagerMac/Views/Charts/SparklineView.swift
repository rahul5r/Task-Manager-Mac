import SwiftUI

/// Windows 11 Task Manager–style bordered mini sparkline for the Performance selector list.
struct SparklineView: View {
    let values: [Double]
    var secondaryValues: [Double]? = nil
    let color: Color
    var maxValue: Double = 100
    var autoScale: Bool = false

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(rect), with: .color(TMPalette.chartBackground))

            let ceiling: Double
            if autoScale {
                let m1 = values.max() ?? 0
                let m2 = secondaryValues?.max() ?? 0
                ceiling = max(1, max(m1, m2) * 1.15)
            } else {
                ceiling = max(1, maxValue)
            }

            if let secondary = secondaryValues, secondary.count >= 2 {
                drawSeries(context: context, size: size, data: secondary, ceiling: ceiling, color: color, dashed: true, fillAlpha: 0.08)
            }
            if values.count >= 2 {
                drawSeries(context: context, size: size, data: values, ceiling: ceiling, color: color, dashed: false, fillAlpha: 0.22)
            }

            // Crisp thin border colored like the metric in Windows Task Manager.
            context.stroke(
                Path(rect.insetBy(dx: 0.5, dy: 0.5)),
                with: .color(color.opacity(0.65)),
                lineWidth: 1
            )
        }
    }

    private func drawSeries(
        context: GraphicsContext,
        size: CGSize,
        data: [Double],
        ceiling: Double,
        color: Color,
        dashed: Bool,
        fillAlpha: Double
    ) {
        guard data.count >= 2 else { return }
        let stepX = size.width / CGFloat(data.count - 1)

        var linePath = Path()
        var fillPath = Path()
        for (idx, val) in data.enumerated() {
            let x = CGFloat(idx) * stepX
            let ratio = min(1, max(0, val / ceiling))
            let y = size.height - CGFloat(ratio) * (size.height - 2) - 1
            let pt = CGPoint(x: x, y: y)
            if idx == 0 {
                linePath.move(to: pt)
                fillPath.move(to: CGPoint(x: x, y: size.height))
                fillPath.addLine(to: pt)
            } else {
                linePath.addLine(to: pt)
                fillPath.addLine(to: pt)
            }
        }
        fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
        fillPath.closeSubpath()

        context.fill(fillPath, with: .color(color.opacity(fillAlpha)))
        if dashed {
            context.stroke(
                linePath,
                with: .color(color.opacity(0.85)),
                style: StrokeStyle(lineWidth: 1, dash: [2, 2])
            )
        } else {
            context.stroke(linePath, with: .color(color), lineWidth: 1.15)
        }
    }
}

