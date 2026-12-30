package am.sure.mobile.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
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

// The ends dip just below the arc's centre, so the caption fits between them
private const val ARC_START_DEGREES = 175f
private const val ARC_SWEEP_DEGREES = 190f
private const val ARC_STROKE_PER_WIDTH = 0.07f

// The today tick crosses the stroke and sticks out past it on both sides
private const val TICK_THICKNESS_PER_STROKE = 0.45f
private const val TICK_OVERHANG_PER_STROKE = 0.3f
private const val TICK_GAP_PER_STROKE = 0.2f

private const val AMOUNT_SIZE_PER_WIDTH = 0.15f
private const val TEXT_SIZE_PER_WIDTH = 0.072f
private const val DATE_SIZE_PER_WIDTH = 0.062f
private const val MAX_NOTE_SIZE = 12f
private val RowGap = 4.dp
private val MinArcWidth = 48.dp
private val MaxArcWidth = 400.dp

// Holds the caption between the ends of the arc; cut off, its amount would read as a smaller one
private val CaptionArcWidth = 108.dp

// The days left note gives way when it would shrink the arc more than this
private const val MIN_ARC_SHARE_WITH_NOTE = 0.7f

@Composable
private fun ArcContent(model: BudgetWidgetModel) {
    val fontScale = LocalContext.current.resources.configuration.fontScale
    val layout = ArcLayout(LocalSize.current, fontScale, hasNote = model.daysLeftNote != null)
    val arcWidth = layout.arcWidth
    val progressColor = if (model.isOver) GlanceTheme.colors.error else GlanceTheme.colors.primary
    val amountColor = if (model.isOver) GlanceTheme.colors.error else GlanceTheme.colors.onSecondaryContainer

    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Box(contentAlignment = Alignment.BottomCenter) {
            Arc(arcWidth, 0f, 1f, WidgetTrack)
            Arc(arcWidth, 0f, model.spentFraction, progressColor)
            // The gap in the widget's background color sets the tick apart from the fill
            ArcImage(arcWidth, GlanceTheme.colors.widgetBackground) { w, h ->
                tickMask(w, h, model.periodFraction, withGap = true)
            }
            ArcImage(arcWidth, GlanceTheme.colors.tertiary) { w, h ->
                tickMask(w, h, model.periodFraction, withGap = false)
            }
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                modifier = GlanceModifier.width(arcWidth * UnitArc.innerWidth),
            ) {
                WidgetText(model.amount, layout.amountSize, amountColor, bold = true)
                if (layout.showsCaption) WidgetText(model.caption, layout.textSize)
            }
        }
        Row(modifier = GlanceModifier.width(arcWidth)) {
            WidgetText(model.startDate, layout.dateSize, WidgetMutedText)
            Spacer(GlanceModifier.defaultWeight())
            WidgetText(model.endDate, layout.dateSize, WidgetMutedText)
        }
        if (layout.showsNote) {
            WidgetText(
                model.daysLeftNote.orEmpty(),
                layout.noteSize,
                WidgetMutedText,
                align = TextAlign.Center,
                maxLines = layout.noteLines,
                modifier = GlanceModifier.fillMaxWidth().padding(top = RowGap),
            )
        }
        WidgetText(model.name, layout.textSize, bold = true, modifier = GlanceModifier.padding(top = RowGap))
    }
}

/** The widest arc that leaves room for the text below it, and the text sizes that go with it. */
private class ArcLayout(size: DpSize, private val fontScale: Float, hasNote: Boolean) {
    private val innerWidth = size.width - WidgetPadding * 2
    private val innerHeight = size.height - WidgetPadding * 2
    val noteLines = if (innerWidth / fontScale >= OneLineNoteWidth) 1 else 2

    private val arcWidthAlone = widestArc { textHeight(it) }
    private val arcWidthWithNote = widestArc { textHeight(it) + noteHeight(it) }

    val showsNote = hasNote && arcWidthWithNote > 0.dp && arcWidthWithNote >= arcWidthAlone * MIN_ARC_SHARE_WITH_NOTE
    val arcWidth = if (showsNote) arcWidthWithNote else arcWidthAlone.coerceAtLeast(MinArcWidth)
    val showsCaption = arcWidth / fontScale >= CaptionArcWidth

    // Has to stay between the ends of the arc, however large the system text is
    val amountSize = ((arcWidth.value * AMOUNT_SIZE_PER_WIDTH).coerceIn(14f, 34f) / fontScale).sp
    val textSize = textSizeFor(arcWidth).sp
    val dateSize = dateSizeFor(arcWidth).sp
    val noteSize = noteSizeFor(arcWidth).sp

    private fun textSizeFor(arcWidth: Dp) = (arcWidth.value * TEXT_SIZE_PER_WIDTH).coerceIn(10f, 15f)
    private fun dateSizeFor(arcWidth: Dp) = (arcWidth.value * DATE_SIZE_PER_WIDTH).coerceIn(9f, 13f)
    private fun noteSizeFor(arcWidth: Dp) = textSizeFor(arcWidth).coerceAtMost(MAX_NOTE_SIZE)

    /** Of the dates and the name. */
    private fun textHeight(arcWidth: Dp) = lineHeight(dateSizeFor(arcWidth)) + RowGap + lineHeight(textSizeFor(arcWidth))
    private fun noteHeight(arcWidth: Dp) = RowGap + lineHeight(noteSizeFor(arcWidth)) * noteLines
    private fun lineHeight(textSize: Float) = (textSize * fontScale * LINE_HEIGHT_PER_SIZE).dp

    /** Zero when not even the smallest arc leaves room for [heightBelow]. */
    private fun widestArc(heightBelow: (arcWidth: Dp) -> Dp): Dp {
        val widest = innerWidth.coerceIn(MinArcWidth, MaxArcWidth)
        return generateSequence(widest) { it - 1.dp }
            .takeWhile { it >= MinArcWidth }
            .firstOrNull { it * UnitArc.height + heightBelow(it) <= innerHeight }
            ?: 0.dp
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
    val height = width * UnitArc.height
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
    val geometry = ArcGeometry(widthPx.toFloat())
    val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
    val inset = geometry.inset
    val bounds = RectF(inset, inset, widthPx - inset, widthPx - inset)
    val sweep = ARC_SWEEP_DEGREES * length.coerceAtMost(1f - from)
    Canvas(bitmap).drawArc(bounds, degreesAt(from), sweep, false, whiteStroke(geometry.stroke))
    return bitmap
}

/** A tick across the stroke at [at] of the arc; [withGap] draws the wider gap around it. */
private fun tickMask(widthPx: Int, heightPx: Int, at: Float, withGap: Boolean): Bitmap {
    val geometry = ArcGeometry(widthPx.toFloat())
    val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
    val stroke = geometry.stroke
    val gap = if (withGap) stroke * TICK_GAP_PER_STROKE else 0f
    val reach = stroke / 2 + stroke * TICK_OVERHANG_PER_STROKE + gap
    // The round caps add half the thickness at each end
    val thickness = stroke * TICK_THICKNESS_PER_STROKE + gap * 2
    val capLength = thickness / 2
    val angle = Math.toRadians(degreesAt(at).toDouble())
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

private fun degreesAt(fraction: Float) = ARC_START_DEGREES + ARC_SWEEP_DEGREES * fraction

/** Where the arc sits in a bitmap [width] wide, leaving room for the tick to stick out. */
private class ArcGeometry(width: Float) {
    val stroke = width * ARC_STROKE_PER_WIDTH
    val inset = stroke / 2 + stroke * (TICK_OVERHANG_PER_STROKE + TICK_GAP_PER_STROKE)
    val radius = width / 2 - inset

    /** Down to the round caps at the ends. */
    val height = width / 2 + radius * sin(Math.toRadians(degreesAt(0f).toDouble())).toFloat() + stroke / 2

    /** Between the inner edges of the stroke. */
    val innerWidth = (radius - stroke / 2) * 2
}

private val UnitArc = ArcGeometry(1f)

private fun whiteStroke(width: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
    style = Paint.Style.STROKE
    strokeWidth = width
    strokeCap = Paint.Cap.ROUND
    color = Color.WHITE
}
