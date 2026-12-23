package am.sure.mobile.widget

import am.sure.mobile.R
import android.content.Context
import android.content.SharedPreferences
import org.json.JSONException
import org.json.JSONObject
import java.util.Calendar
import java.util.TimeZone

/** One budget the app published: the whole budget or one category's. */
internal data class BudgetLine(
    val id: String,
    private val categoryName: String,
    val spentMinor: Long,
    val availableMinor: Long,
) {
    val budgetMinor: Long get() = spentMinor + availableMinor
    val isOver: Boolean get() = availableMinor < 0

    fun name(context: Context): String =
        if (id == BudgetWidgetStore.TOTAL_LINE_ID) context.getString(R.string.budget_widget_total) else categoryName

    /** Share of the budget spent: 1 at the budget, more once over it. */
    val spentShare: Float
        get() = when {
            budgetMinor <= 0 -> if (spentMinor > 0) 1f else 0f
            else -> (spentMinor.toFloat() / budgetMinor).coerceAtLeast(0f)
        }

    /** [spentShare] as far as a bar or arc can fill, 0..1. */
    val spentFraction: Float get() = spentShare.coerceAtMost(1f)
}

/** The budget period the app last published, as BudgetWidgetSnapshot in Dart writes it. */
internal data class BudgetSnapshot(
    val currency: String,
    val startDay: Long,
    val endDay: Long,
    val lines: List<BudgetLine>,
) {
    fun line(id: String): BudgetLine? = lines.firstOrNull { it.id == id } ?: lines.firstOrNull()
}

internal object BudgetWidgetStore {
    private const val SNAPSHOT_KEY = "budget_widget_snapshot"
    private const val LOGGED_OUT_KEY = "budget_widget_logged_out"
    const val TOTAL_LINE_ID = "total"

    private fun lineKey(appWidgetId: Int) = "budget_widget_line_$appWidgetId"

    fun snapshot(prefs: SharedPreferences): BudgetSnapshot? =
        prefs.getString(SNAPSHOT_KEY, null)?.let(::parse)

    fun isLoggedOut(prefs: SharedPreferences): Boolean = prefs.getBoolean(LOGGED_OUT_KEY, false)

    fun lineId(prefs: SharedPreferences, appWidgetId: Int): String =
        prefs.getString(lineKey(appWidgetId), null) ?: TOTAL_LINE_ID

    fun setLineId(prefs: SharedPreferences, appWidgetId: Int, lineId: String) {
        prefs.edit().putString(lineKey(appWidgetId), lineId).apply()
    }

    fun forget(prefs: SharedPreferences, appWidgetIds: IntArray) {
        val editor = prefs.edit()
        appWidgetIds.forEach { editor.remove(lineKey(it)) }
        editor.apply()
    }

    private fun parse(json: String): BudgetSnapshot? = try {
        val root = JSONObject(json)
        val lines = root.getJSONArray("lines")
        BudgetSnapshot(
            currency = root.getString("currency"),
            startDay = epochDay(root.getString("startDate")),
            endDay = epochDay(root.getString("endDate")),
            lines = List(lines.length()) { index ->
                val line = lines.getJSONObject(index)
                BudgetLine(
                    id = line.getString("id"),
                    categoryName = line.optString("name"),
                    spentMinor = line.getLong("spentCents"),
                    availableMinor = line.getLong("availableCents"),
                )
            },
        )
    } catch (e: JSONException) {
        null
    } catch (e: NumberFormatException) {
        null
    }
}

/** Days since 1970-01-01 of an ISO date; java.time needs API 26. */
internal fun epochDay(isoDate: String): Long {
    val (year, month, day) = isoDate.split("-").map(String::toInt)
    return epochDay(year, month, day)
}

internal fun today(): Long {
    val now = Calendar.getInstance()
    return epochDay(now.get(Calendar.YEAR), now.get(Calendar.MONTH) + 1, now.get(Calendar.DAY_OF_MONTH))
}

internal fun epochDayToMillis(epochDay: Long): Long = epochDay * MILLIS_PER_DAY

private const val MILLIS_PER_DAY = 86_400_000L

private fun epochDay(year: Int, month: Int, day: Int): Long {
    val utc = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
        clear()
        set(year, month - 1, day)
    }
    return utc.timeInMillis / MILLIS_PER_DAY
}
