package am.sure.mobile.widget

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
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
                val layout = BarLayout(LocalSize.current)
                WidgetSurface(context, layout.padding) {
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
private val NoteTextSize = 13.sp

/** What fits: one home screen row leaves room for the name, amount and bar only. */
private class BarLayout(size: DpSize) {
    val isOneRow = size.height < 100.dp
    val isWide = size.width >= 250.dp
    val showsNote = size.height >= 110.dp
    val padding = if (isOneRow) 10.dp else WidgetPadding
    val textSize = if (isOneRow) 16.sp else 20.sp
    val barHeight = if (isOneRow) 18.dp else 22.dp
    val markOverhang = if (isOneRow) 2.dp else 3.dp
    val barWidth = size.width - padding * 2 - if (isWide) DateSlotWidth * 2 else 0.dp
}

@Composable
private fun BarContent(model: BudgetWidgetModel, layout: BarLayout) {
    val amountColor = if (model.isOver) GlanceTheme.colors.error else GlanceTheme.colors.onSecondaryContainer

    Column(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
            WidgetText(model.name, layout.textSize, bold = true, modifier = GlanceModifier.defaultWeight().padding(end = 8.dp))
            WidgetText(model.amount, layout.textSize, amountColor, bold = true)
            if (layout.isWide) {
                WidgetText(model.caption, DetailTextSize, modifier = GlanceModifier.padding(start = 6.dp))
            }
        }
        Row(
            modifier = GlanceModifier.fillMaxWidth().padding(top = if (layout.isOneRow) 6.dp else 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (layout.isWide) WidgetText(model.startDate, DetailTextSize, modifier = GlanceModifier.width(DateSlotWidth))
            Bar(model, layout)
            if (layout.isWide) {
                WidgetText(model.endDate, DetailTextSize, align = TextAlign.End, modifier = GlanceModifier.width(DateSlotWidth))
            }
        }
        if (layout.showsNote && model.daysLeftNote != null) {
            WidgetText(
                model.daysLeftNote,
                NoteTextSize,
                WidgetMutedText,
                align = TextAlign.Center,
                modifier = GlanceModifier.fillMaxWidth().padding(top = 8.dp),
            )
        }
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
