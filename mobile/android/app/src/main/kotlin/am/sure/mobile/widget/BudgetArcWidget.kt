package am.sure.mobile.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.provideContent
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.TextAlign
import androidx.glance.unit.ColorProvider
import kotlin.math.cos
import kotlin.math.sin
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

class BudgetArcWidgetReceiver : HomeWidgetGlanceWidgetReceiver<BudgetArcWidget>() {
    override val glanceAppWidget = BudgetArcWidget()

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        forgetWidgets(context, appWidgetIds)
    }
}

/** What is left of a budget in an arc, as the Cashew budget widget shows it. */
class BudgetArcWidget : GlanceAppWidget() {
    override val stateDefinition = HomeWidgetGlanceStateDefinition()
    override val sizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        provideContent {
            GlanceTheme {
                WidgetSurface(context) {
                    BudgetWidgetBody { model -> ArcContent(model) }
                }
            }
        }
    }
}

// The arc leaves a 120° gap at the bottom
private const val ARC_START_DEGREES = 150f
private const val ARC_SWEEP_DEGREES = 240f
private const val ARC_HEIGHT_PER_WIDTH = 0.8f
private const val ARC_STROKE_PER_WIDTH = 0.075f

// The today tick crosses the stroke and sticks out past it on both sides
private const val TICK_THICKNESS_PER_STROKE = 0.45f
private const val TICK_OVERHANG_PER_STROKE = 0.3f
private const val TICK_GAP_PER_STROKE = 0.2f

@Composable
private fun ArcContent(model: BudgetWidgetModel) {
    val size = LocalSize.current
    val showsAllowance = model.dailyAllowance != null && size.height >= 190.dp
    val belowArc = if (showsAllowance) 64.dp else 28.dp
    val innerWidth = size.width - WidgetPadding * 2
    val innerHeight = size.height - WidgetPadding * 2
    val arcWidth = min(innerWidth, (innerHeight - belowArc) / ARC_HEIGHT_PER_WIDTH).coerceIn(48.dp, 400.dp)
    val amountSize = (arcWidth.value * 0.15f).coerceIn(14f, 34f).sp
    val smallSize = (arcWidth.value * 0.075f).coerceIn(10f, 15f).sp
    val progressColor = if (model.isOver) GlanceTheme.colors.error else GlanceTheme.colors.primary

    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Box(contentAlignment = Alignment.Center) {
            Arc(arcWidth, 0f, 1f, GlanceTheme.colors.secondaryContainer)
            Arc(arcWidth, 0f, model.spentFraction, progressColor)
            // The gap in the widget's background color sets the tick apart from the fill
            ArcImage(arcWidth, GlanceTheme.colors.widgetBackground) { w, h -> tickMask(w, h, model.periodFraction, withGap = true) }
            ArcImage(arcWidth, GlanceTheme.colors.tertiary) { w, h -> tickMask(w, h, model.periodFraction, withGap = false) }
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                modifier = GlanceModifier.padding(top = arcWidth * 0.08f),
            ) {
                WidgetText(model.amount, amountSize, progressColor, bold = true)
                WidgetText(model.caption, smallSize, GlanceTheme.colors.onSurface)
            }
        }
        Row(modifier = GlanceModifier.width(arcWidth)) {
            WidgetText(model.startDate, smallSize, GlanceTheme.colors.onSurfaceVariant)
            Spacer(GlanceModifier.defaultWeight())
            WidgetText(model.endDate, smallSize, GlanceTheme.colors.onSurfaceVariant)
        }
        if (showsAllowance) {
            WidgetText(
                model.dailyAllowance.orEmpty(),
                smallSize,
                GlanceTheme.colors.onSurfaceVariant,
                align = TextAlign.Center,
                maxLines = 2,
                modifier = GlanceModifier.fillMaxWidth().padding(top = 4.dp),
            )
        }
        WidgetText(model.name, smallSize, bold = true, modifier = GlanceModifier.padding(top = 4.dp))
    }
}

/** A stretch of the arc, from [from] for [length] of it, in [color]. */
@Composable
private fun Arc(width: Dp, from: Float, length: Float, color: ColorProvider) {
    if (length <= 0f) return
    ArcImage(width, color) { w, h -> arcMask(w, h, from, length) }
}

/** A white [mask] of the arc's size, tinted [color]. */
@Composable
private fun ArcImage(width: Dp, color: ColorProvider, mask: (widthPx: Int, heightPx: Int) -> Bitmap) {
    val density = LocalContext.current.resources.displayMetrics.density
    val height = width * ARC_HEIGHT_PER_WIDTH
    // Drawn white and tinted, so the colors follow the system's light and dark theme
    val bitmap = mask((width.value * density).toInt().coerceAtLeast(1), (height.value * density).toInt().coerceAtLeast(1))
    Image(
        provider = ImageProvider(bitmap),
        contentDescription = null,
        colorFilter = ColorFilter.tint(color),
        modifier = GlanceModifier.size(width, height),
    )
}

private fun arcMask(widthPx: Int, heightPx: Int, from: Float, length: Float): Bitmap {
    val geometry = ArcGeometry(widthPx)
    val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
    val inset = geometry.inset
    val bounds = RectF(inset, inset, widthPx - inset, widthPx - inset)
    val sweep = ARC_SWEEP_DEGREES * length.coerceAtMost(1f - from)
    Canvas(bitmap).drawArc(bounds, geometry.degreesAt(from), sweep, false, whiteStroke(geometry.stroke))
    return bitmap
}

/** A tick across the stroke at [at] of the arc; [withGap] draws the wider gap around it. */
private fun tickMask(widthPx: Int, heightPx: Int, at: Float, withGap: Boolean): Bitmap {
    val geometry = ArcGeometry(widthPx)
    val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
    val stroke = geometry.stroke
    val gap = if (withGap) stroke * TICK_GAP_PER_STROKE else 0f
    val reach = stroke / 2 + stroke * TICK_OVERHANG_PER_STROKE + gap
    // The round caps add half the thickness at each end
    val thickness = stroke * TICK_THICKNESS_PER_STROKE + gap * 2
    val capLength = thickness / 2
    val angle = Math.toRadians(geometry.degreesAt(at).toDouble())
    val dx = cos(angle).toFloat()
    val dy = sin(angle).toFloat()
    val center = widthPx / 2f
    val inner = geometry.radius - reach + capLength
    val outer = geometry.radius + reach - capLength
    Canvas(bitmap).drawLine(
        center + dx * inner,
        center + dy * inner,
        center + dx * outer,
        center + dy * outer,
        whiteStroke(thickness),
    )
    return bitmap
}

/** Where the arc sits in a bitmap [widthPx] wide, leaving room for the tick to stick out. */
private class ArcGeometry(widthPx: Int) {
    val stroke = widthPx * ARC_STROKE_PER_WIDTH
    val inset = stroke / 2 + stroke * (TICK_OVERHANG_PER_STROKE + TICK_GAP_PER_STROKE)
    val radius = widthPx / 2f - inset

    fun degreesAt(fraction: Float) = ARC_START_DEGREES + ARC_SWEEP_DEGREES * fraction
}

private fun whiteStroke(width: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
    style = Paint.Style.STROKE
    strokeWidth = width
    strokeCap = Paint.Cap.ROUND
    color = Color.WHITE
}
