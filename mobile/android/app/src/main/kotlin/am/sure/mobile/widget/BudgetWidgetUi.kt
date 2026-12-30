package am.sure.mobile.widget

import am.sure.mobile.MainActivity
import am.sure.mobile.R
import android.content.Context
import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.LocalContext
import androidx.glance.LocalGlanceId
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.background
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.padding
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import es.antonborri.home_widget.HomeWidgetGlanceState
import es.antonborri.home_widget.actionStartActivity

internal val WidgetPadding = 14.dp
internal val WidgetCornerRadius = 24.dp

/** Of Google Sans, as TextView lays it out; Roboto needs a little less. */
internal const val LINE_HEIGHT_PER_SIZE = 1.44f

/** Holds the days left note on one line in the languages the app speaks. */
internal val OneLineNoteWidth = 300.dp

internal val WidgetMutedText = ColorProvider(R.color.budget_widget_text_muted)
internal val WidgetTrack = ColorProvider(R.color.budget_widget_track)

/** The app opens on its budgets when a widget is tapped. */
private val OpenBudgetsUri: Uri = Uri.parse("sureapp://widget/budgets")

/**
 * Shows the line this widget instance was set up to show with [content], or a
 * notice while signed out or before the app published any.
 */
@Composable
internal fun BudgetWidgetBody(content: @Composable (BudgetWidgetModel) -> Unit) {
    val context = LocalContext.current
    val prefs = currentState<HomeWidgetGlanceState>().preferences
    if (BudgetWidgetStore.isLoggedOut(prefs)) {
        Notice(R.string.budget_widget_logged_out)
        return
    }

    val appWidgetId = GlanceAppWidgetManager(context).getAppWidgetId(LocalGlanceId.current)
    val snapshot = BudgetWidgetStore.snapshot(prefs)
    val line = snapshot?.line(BudgetWidgetStore.lineId(prefs, appWidgetId))
    if (snapshot == null || line == null) {
        Notice(R.string.budget_widget_no_data)
        return
    }
    content(BudgetWidgetModel.from(context, snapshot, line))
}

/** The rounded, wallpaper-tinted surface every budget widget sits on. */
@Composable
internal fun WidgetSurface(context: Context, verticalPadding: Dp = WidgetPadding, content: @Composable () -> Unit) {
    Box(
        modifier = GlanceModifier
            .fillMaxSize()
            .appWidgetBackground()
            .cornerRadius(WidgetCornerRadius)
            .background(GlanceTheme.colors.widgetBackground)
            .clickable(actionStartActivity<MainActivity>(context, OpenBudgetsUri))
            .padding(horizontal = WidgetPadding, vertical = verticalPadding),
        contentAlignment = Alignment.Center,
    ) {
        content()
    }
}

@Composable
private fun Notice(textRes: Int) {
    Text(
        text = LocalContext.current.getString(textRes),
        style = TextStyle(color = WidgetMutedText, textAlign = TextAlign.Center),
    )
}

@Composable
internal fun WidgetText(
    text: String,
    size: TextUnit,
    color: ColorProvider = GlanceTheme.colors.onSecondaryContainer,
    bold: Boolean = false,
    align: TextAlign = TextAlign.Start,
    maxLines: Int = 1,
    modifier: GlanceModifier = GlanceModifier,
) {
    Text(
        text = text,
        modifier = modifier,
        maxLines = maxLines,
        style = TextStyle(
            color = color,
            fontSize = size,
            fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal,
            textAlign = align,
        ),
    )
}

internal fun Dp.coerceIn(min: Dp, max: Dp): Dp = when {
    this < min -> min
    this > max -> max
    else -> this
}
