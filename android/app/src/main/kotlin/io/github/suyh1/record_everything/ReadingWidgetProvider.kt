package io.github.suyh1.record_everything

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

class ReadingWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val data = snapshot(context)
        ids.forEach { update(context, manager, it, data) }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle
    ) {
        update(context, manager, id, snapshot(context))
    }

    companion object {
        const val OPEN_WIDGET = "io.github.suyh1.record_everything.OPEN_READING_WIDGET"
        const val TARGET = "reading_destination"
        private const val PREFS = "reading_home_widget"
        private const val SNAPSHOT = "snapshot"

        fun storeSnapshot(context: Context, json: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putString(SNAPSHOT, json).apply()
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, ReadingWidgetProvider::class.java))
            val data = parse(json)
            ids.forEach { update(context, manager, it, data) }
        }

        private fun parse(json: String): JSONObject =
            try { JSONObject(json) } catch (_: org.json.JSONException) { JSONObject() }

        private fun snapshot(context: Context): JSONObject = parse(
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(SNAPSHOT, null) ?: "{}"
        )

        private fun open(context: Context, target: String): PendingIntent {
            val intent = Intent(context, MainActivity::class.java)
                .setAction(OPEN_WIDGET)
                .putExtra(TARGET, target)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            return PendingIntent.getActivity(
                context, if (target == "stats") 2 else 1, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        private fun update(context: Context, manager: AppWidgetManager, id: Int, data: JSONObject) {
            val views = RemoteViews(context.packageName, R.layout.reading_widget)
            val calendar = Calendar.getInstance()
            val date = SimpleDateFormat("yyyy-MM-dd", Locale.ROOT)
            val today = date.format(calendar.time)
            val daily = data.optJSONObject("daily") ?: JSONObject()
            val seconds = daily.optInt(today)
            val goal = data.optInt("goal")
            val month = today.substring(0, 7)
            val monthCount = daily.keys().asSequence().count { it.startsWith(month) && it <= today }
            val options = manager.getAppWidgetOptions(id)
            val compact = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 130) < 110
            val wide = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250) >= 240
            views.setTextViewText(R.id.widget_today, if (seconds in 1..59) "$seconds 秒" else "${seconds / 60} 分钟")
            views.setTextViewText(R.id.widget_month, "本月已读 ${monthCount} 天" + if (wide && goal > 0) "   ·   每日目标 ${goal} 分钟" else "")
            val rawTitle = if (data.isNull("title")) "" else data.optString("title", "")
            val title = rawTitle.ifEmpty { null }
            val rawPercent = if (data.isNull("percent")) -1 else data.optInt("percent", -1)
            val percent = if (rawPercent in 0..100) "   ${rawPercent}%" else ""
            views.setTextViewText(R.id.widget_book, if (title == null) "打开阅读书架  ›" else "在读   ${title}${percent}")
            views.setViewVisibility(R.id.widget_book, if (compact) View.GONE else View.VISIBLE)
            val showWeek = wide && options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 130) >= 150
            views.setViewVisibility(R.id.widget_week, if (showWeek) View.VISIBLE else View.GONE)
            if (showWeek) {
                calendar.add(Calendar.DAY_OF_YEAR, -6)
                val marks = ArrayList<String>(7)
                repeat(7) {
                    marks.add(if (daily.has(date.format(calendar.time))) "●" else "○")
                    calendar.add(Calendar.DAY_OF_YEAR, 1)
                }
                views.setTextViewText(R.id.widget_week, "近七天   " + marks.joinToString("  "))
                views.setContentDescription(R.id.widget_week, "近七天打卡 ${marks.count { it == "●" }} 天")
            }
            views.setOnClickPendingIntent(R.id.widget_root, open(context, "shelf"))
            views.setOnClickPendingIntent(R.id.widget_stats, open(context, "stats"))
            manager.updateAppWidget(id, views)
        }
    }
}
