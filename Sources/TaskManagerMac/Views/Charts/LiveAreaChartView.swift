import SwiftUI

/// Windows 11 Task Manager–style crisp scrolling 60-second grid chart.
struct LiveAreaChartView: View {
    let values: [Double]
    var secondaryValues: [Double]? = nil
    let color: Color
    var maxValue: Double = 100
    var autoScale: Bool = false
    var gridColumns: Int = 10
    var gridRows: Int = 10
    var lineWidth: CGFloat = 1.5

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(rect), with: .color(TMPalette.chartBackground))

            // Draw crisp background grid lines matching Windows Task Manager.
            var gridPath = Path()
            if gridRows > 1 {
                for r in 1..<gridRows {
                    let y = (size.height / CGFloat(gridRows)) * CGFloat(r)
                    gridPath.move(to: CGPoint(x: 0, y: y))
                    gridPath.addLine(to: CGPoint(x: size.width, y: y))
                }
            }
            if gridColumns > 1 {
                for c in 1..<gridColumns {
                    let x = (size.width / CGFloat(gridColumns)) * CGFloat(c)
                    gridPath.move(to: CGPoint(x: x, y: 0))
                    gridPath.addLine(to: CGPoint(x: x, y: size.height))
                }
            }
            context.stroke(gridPath, with: .color(TMPalette.gridLine), lineWidth: 0.75)

            let ceiling: Double
            if autoScale {
                let m1 = values.max() ?? 0
                let m2 = secondaryValues?.max() ?? 0
                ceiling = max(1, max(m1, m2) * 1.15)
            } else {
                ceiling = max(1, maxValue)
            }

            if let secondary = secondaryValues, secondary.count >= 2 {
                drawSeries(context: context, size: size, data: secondary, ceiling: ceiling, color: color, dashed: true, fillOpacity: 0.08)
            }
            if values.count >= 2 {
                drawSeries(context: context, size: size, data: values, ceiling: ceiling, color: color, dashed: false, fillOpacity: 0.24)
            }

            context.stroke(
                Path(rect.insetBy(dx: 0.5, dy: 0.5)),
                with: .color(TMPalette.chartBorderStrong),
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
        fillOpacity: Double
    ) {
        let stepX = size.width / CGFloat(max(1, data.count - 1))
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

        context.fill(fillPath, with: .color(color.opacity(fillOpacity)))
        if dashed {
            context.stroke(
                linePath,
                with: .color(color.opacity(0.9)),
                style: StrokeStyle(lineWidth: lineWidth, dash: [4, 3])
            )
        } else {
            context.stroke(linePath, with: .color(color), lineWidth: lineWidth)
        }
    }
}

