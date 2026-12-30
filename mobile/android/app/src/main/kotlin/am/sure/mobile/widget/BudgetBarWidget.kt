package am.sure.mobile.widget

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.text.TextAlign
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

class BudgetBarWidgetReceiver : HomeWidgetGlanceWidgetReceiver<BudgetBarWidget>() {
    override val glanceAppWidget = BudgetBarWidget()

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        forgetWidgets(context, appWidgetIds)
    }
}

/** What is left of a budget beside a progress bar, as the Cashew budget widget shows it. */
class BudgetBarWidget : GlanceAppWidget() {
    override val stateDefinition = HomeWidgetGlanceStateDefinition()
    override val sizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        provideContent {
            GlanceTheme {
                val layout = BarLayout(LocalSize.current, LocalContext.current.resources.configuration.fontScale)
                WidgetSurface(context, layout.verticalPadding) {
                    BudgetWidgetBody { model -> BarContent(model, layout) }
                }
            }
        }
    }
}

// Room for a short date like "Dec 30" beside the bar
private val DateSlotWidth = 56.dp
private val TodayMarkWidth = 4.dp
private val TodayMarkGap = 1.5.dp
private val DetailTextSize = 14.sp

/** What fits: the lower the widget, the smaller its text; a tall one gives the name a line of its own. */
private class BarLayout(size: DpSize, fontScale: Float) {
    // Larger system text needs as much more room as it is scaled up
    private val textHeight = size.height / fontScale
    private val textWidth = size.width / fontScale
    private val isLow = textHeight < 100.dp

    val isStacked = textHeight >= 140.dp
    val isWide = textWidth >= 250.dp
    val noteLines = if (textHeight >= 92.dp) 2 else 1
    private val holdsOneLineNote = textHeight >= 74.dp && (size.width - WidgetPadding * 2) / fontScale >= OneLineNoteWidth
    val showsNote = noteLines == 2 || holdsOneLineNote

    val verticalPadding = if (isLow) 6.dp else 8.dp
    val nameSize = when {
        isLow -> 16.sp
        isStacked -> 22.sp
        else -> 20.sp
    }
    val amountSize = if (isLow) 16.sp else 20.sp
    val noteSize = if (isStacked) 13.sp else 12.sp
    val barHeight = if (isStacked) 22.dp else 18.dp
    val markOverhang = if (isStacked) 3.dp else 2.dp
    val dateSlotWidth = DateSlotWidth * fontScale
    val barWidth = size.width - WidgetPadding * 2 - if (isWide) dateSlotWidth * 2 else 0.dp
}

@Composable
private fun BarContent(model: BudgetWidgetModel, layout: BarLayout) {
    // The spacers share out the height the lines leave free
    Column(modifier = GlanceModifier.fillMaxSize()) {
        Spacer(GlanceModifier.defaultWeight())
        if (layout.isStacked) {
            WidgetText(model.name, layout.nameSize, bold = true)
            Row(verticalAlignment = Alignment.Bottom) { Amount(model, layout) }
        } else {
            Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
                WidgetText(model.name, layout.nameSize, bold = true, modifier = GlanceModifier.defaultWeight().padding(end = 8.dp))
                Amount(model, layout)
            }
        }
        Spacer(GlanceModifier.defaultWeight())
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            if (layout.isWide) {
                WidgetText(model.startDate, DetailTextSize, modifier = GlanceModifier.width(layout.dateSlotWidth))
            }
            Bar(model, layout)
            if (layout.isWide) {
                WidgetText(model.endDate, DetailTextSize, align = TextAlign.End, modifier = GlanceModifier.width(layout.dateSlotWidth))
            }
        }
        Spacer(GlanceModifier.defaultWeight())
        if (layout.showsNote && model.daysLeftNote != null) {
            WidgetText(
                model.daysLeftNote,
                layout.noteSize,
                WidgetMutedText,
                align = TextAlign.Center,
                maxLines = layout.noteLines,
                modifier = GlanceModifier.fillMaxWidth(),
            )
            Spacer(GlanceModifier.defaultWeight())
        }
    }
}

@Composable
private fun Amount(model: BudgetWidgetModel, layout: BarLayout) {
    val color = if (model.isOver) GlanceTheme.colors.error else GlanceTheme.colors.onSecondaryContainer
    WidgetText(model.amount, layout.amountSize, color, bold = true)
    if (layout.isWide) {
        WidgetText(model.caption, DetailTextSize, modifier = GlanceModifier.padding(start = 6.dp))
    }
}

@Composable
private fun Bar(model: BudgetWidgetModel, layout: BarLayout) {
    val width = layout.barWidth
    val spentColor = if (model.isOver) GlanceTheme.colors.error else GlanceTheme.colors.primary
    val spentWidth = width * model.spentFraction
    val markWithGap = TodayMarkWidth + TodayMarkGap * 2
    val todayOffset = (width * model.periodFraction - markWithGap / 2).coerceIn(0.dp, width - markWithGap)
    // The label sits in the middle of the half the today mark leaves free
    val isLabelOnRight = model.periodFraction < 0.5f
    val labelCenter = if (isLabelOnRight) 0.75f else 0.25f
    val isLabelOnFill = model.spentFraction >= labelCenter
    val percentColor = when {
        !isLabelOnFill -> GlanceTheme.colors.onSecondaryContainer
        model.isOver -> GlanceTheme.colors.onError
        else -> GlanceTheme.colors.onPrimary
    }

    // The bar clips to its rounded shape, so the today mark, which sticks out
    // above and below it, sits beside it in an outer box
    Box(
        modifier = GlanceModifier.width(width).height(layout.barHeight + layout.markOverhang * 2),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = GlanceModifier
                .width(width)
                .height(layout.barHeight)
                .cornerRadius(layout.barHeight / 2)
                .background(WidgetTrack),
        ) {
            if (spentWidth > 0.dp) {
                Box(GlanceModifier.width(spentWidth).fillMaxHeight().background(spentColor)) {}
            }
        }
        Row(modifier = GlanceModifier.fillMaxSize()) {
            Spacer(GlanceModifier.width(todayOffset))
            // The gap in the widget's background color sets the mark apart from the fill
            Box(
                modifier = GlanceModifier
                    .width(markWithGap)
                    .fillMaxHeight()
                    .cornerRadius(markWithGap / 2)
                    .background(GlanceTheme.colors.widgetBackground)
                    .padding(TodayMarkGap),
            ) {
                Box(
                    GlanceModifier
                        .fillMaxSize()
                        .cornerRadius(TodayMarkWidth / 2)
                        .background(GlanceTheme.colors.tertiary),
                ) {}
            }
        }
        Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
            if (isLabelOnRight) Spacer(GlanceModifier.width(width / 2))
            Box(modifier = GlanceModifier.width(width / 2), contentAlignment = Alignment.Center) {
                WidgetText(model.spentPercent, 12.sp, percentColor, bold = true)
            }
        }
    }
}
