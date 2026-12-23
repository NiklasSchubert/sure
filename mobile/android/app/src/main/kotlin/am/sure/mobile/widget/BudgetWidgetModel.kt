package am.sure.mobile.widget

import am.sure.mobile.R
import android.content.Context
import android.text.format.DateFormat
import java.text.NumberFormat
import java.util.Currency
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.abs
import kotlin.math.pow

/** What a budget widget shows, worked out for today in the phone's locale. */
internal data class BudgetWidgetModel(
    val name: String,
    /** What is left, or by how much the budget is over. */
    val amount: String,
    /** "left of 3,130 €" or "over 3,130 €". */
    val caption: String,
    val startDate: String,
    val endDate: String,
    val spentFraction: Float,
    /** Can go past 100% once the budget is overspent. */
    val spentPercent: String,
    /** How far through the period today is, 0..1. */
    val periodFraction: Float,
    val isOver: Boolean,
    /**
     * "You can spend 132.21 €/day for 23 more days", or once over "3,847.82 € / 3,125 €
     * for 16 more days"; null after the period and while exactly on budget.
     */
    val daysLeftNote: String?,
) {
    companion object {
        fun from(context: Context, snapshot: BudgetSnapshot, line: BudgetLine): BudgetWidgetModel {
            val locale = Locale.getDefault()
            val money = MoneyFormat(snapshot.currency, locale)
            val dates = DateFormat.getBestDateTimePattern(locale, "MMMd")
                .let { java.text.SimpleDateFormat(it, locale) }
                .apply { timeZone = TimeZone.getTimeZone("UTC") }
            val today = today()
            val periodDays = snapshot.endDay - snapshot.startDay + 1
            val daysLeft = (snapshot.endDay - today + 1).coerceIn(0, periodDays)

            val caption = context.getString(
                if (line.isOver) R.string.budget_widget_over else R.string.budget_widget_left_of,
                money.whole(line.budgetMinor),
            )
            val days = daysLeft.toInt()
            val daysLeftNote = when {
                days <= 0 -> null
                line.isOver -> context.resources.getQuantityString(
                    R.plurals.budget_widget_spent_of,
                    days,
                    money.exact(line.spentMinor),
                    money.whole(line.budgetMinor),
                    days,
                )
                line.availableMinor > 0 -> context.resources.getQuantityString(
                    R.plurals.budget_widget_daily_allowance,
                    days,
                    money.exact(line.availableMinor / daysLeft),
                    days,
                )
                else -> null
            }

            return BudgetWidgetModel(
                name = line.name(context),
                amount = money.exact(abs(line.availableMinor)),
                caption = caption,
                startDate = dates.format(Date(epochDayToMillis(snapshot.startDay))),
                endDate = dates.format(Date(epochDayToMillis(snapshot.endDay))),
                spentFraction = line.spentFraction,
                spentPercent = NumberFormat.getPercentInstance(locale).format(line.spentShare),
                periodFraction = ((today - snapshot.startDay).toFloat() / periodDays).coerceIn(0f, 1f),
                isOver = line.isOver,
                daysLeftNote = daysLeftNote,
            )
        }
    }
}

private class MoneyFormat(currencyCode: String, private val locale: Locale) {
    private val budgetCurrency = runCatching { Currency.getInstance(currencyCode) }.getOrNull()
    private val minorDigits = budgetCurrency?.defaultFractionDigits?.coerceAtLeast(0) ?: 2

    private fun formatter(fractionDigits: Int) = NumberFormat.getCurrencyInstance(locale).apply {
        budgetCurrency?.let { currency = it }
        minimumFractionDigits = fractionDigits
        maximumFractionDigits = fractionDigits
    }

    private val exactFormat = formatter(minorDigits)
    private val wholeFormat = formatter(0)

    private fun major(minor: Long) = minor / 10.0.pow(minorDigits)

    fun exact(minor: Long): String = exactFormat.format(major(minor))

    /** Without cents when there are none, as budgets usually are. */
    fun whole(minor: Long): String {
        val isWhole = minor % 10.0.pow(minorDigits).toLong() == 0L
        return if (isWhole) wholeFormat.format(major(minor)) else exact(minor)
    }
}
