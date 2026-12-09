package am.sure.mobile.widget

import am.sure.mobile.R
import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.ArrayAdapter
import android.widget.ListView
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.state.updateAppWidgetState
import es.antonborri.home_widget.HomeWidgetGlanceState
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition
import es.antonborri.home_widget.HomeWidgetPlugin
import kotlinx.coroutines.runBlocking

/** Asks which budget a widget shows when it is placed or reconfigured. */
class BudgetWidgetConfigActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val appWidgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        // Backing out cancels placing the widget
        setResult(RESULT_CANCELED, resultIntent(appWidgetId))
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }

        val prefs = HomeWidgetPlugin.getData(this)
        val lines = BudgetWidgetStore.snapshot(prefs)?.lines.orEmpty()
        val choices = lines.ifEmpty {
            listOf(BudgetLine(BudgetWidgetStore.TOTAL_LINE_ID, getString(R.string.budget_widget_total), 0, 0))
        }

        // A full page rather than a dialog over a see-through window: Android
        // waits up to 5 s for whatever a see-through window leaves visible to draw
        title = getString(R.string.budget_widget_choose)
        setContentView(
            ListView(this).apply {
                fitsSystemWindows = true
                adapter = ArrayAdapter(context, android.R.layout.simple_list_item_1, choices.map { it.name })
                setOnItemClickListener { _, _, index, _ ->
                    BudgetWidgetStore.setLineId(prefs, appWidgetId, choices[index].id)
                    refreshWidget(context, appWidgetId)
                    setResult(RESULT_OK, resultIntent(appWidgetId))
                    finish()
                }
            },
        )
    }

    private fun resultIntent(appWidgetId: Int) =
        Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
}

internal fun forgetWidgets(context: Context, appWidgetIds: IntArray) {
    BudgetWidgetStore.forget(HomeWidgetPlugin.getData(context), appWidgetIds)
}

private fun refreshWidget(context: Context, appWidgetId: Int) {
    val provider = AppWidgetManager.getInstance(context).getAppWidgetInfo(appWidgetId)?.provider
    val widget: GlanceAppWidget = when (provider?.className) {
        BudgetBarWidgetReceiver::class.java.name -> BudgetBarWidget()
        else -> BudgetArcWidget()
    }
    runBlocking {
        val glanceId = GlanceAppWidgetManager(context).getGlanceIdBy(appWidgetId)
        // A running session only redraws when its state changes
        updateAppWidgetState<HomeWidgetGlanceState>(context, HomeWidgetGlanceStateDefinition(), glanceId) { it }
        widget.update(context, glanceId)
    }
}
