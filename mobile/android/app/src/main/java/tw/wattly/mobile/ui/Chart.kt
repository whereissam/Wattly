package tw.wattly.mobile.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.dp

/** Area chart of battery-side watts; the y-axis starts at 0 and scales to the peak. */
@Composable
fun WattChart(values: List<Float>, modifier: Modifier = Modifier) {
    Canvas(modifier.fillMaxWidth().height(120.dp)) {
        val gridColor = Color.White.copy(alpha = 0.06f)
        for (i in 1..3) {
            val y = size.height * i / 4
            drawLine(gridColor, Offset(0f, y), Offset(size.width, y), 1f)
        }
        if (values.size < 2) return@Canvas
        val maxV = (values.maxOrNull() ?: 0f).coerceAtLeast(5f) * 1.1f
        val step = size.width / (HISTORY_SECONDS - 1).toFloat()
        val x0 = size.width - step * (values.size - 1)
        fun pt(i: Int) = Offset(x0 + i * step, size.height - (values[i].coerceAtLeast(0f) / maxV) * size.height)
        val line = Path().apply {
            moveTo(pt(0).x, pt(0).y)
            for (i in 1 until values.size) lineTo(pt(i).x, pt(i).y)
        }
        val area = Path().apply {
            addPath(line)
            lineTo(size.width, size.height)
            lineTo(x0, size.height)
            close()
        }
        drawPath(area, Brush.verticalGradient(listOf(WattlyColors.lime.copy(alpha = 0.35f), Color.Transparent)))
        drawPath(line, WattlyColors.lime, style = Stroke(width = 2.dp.toPx()))
    }
}
