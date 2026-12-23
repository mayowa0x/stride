package com.mayowa0x.stride

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

class StrideWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.stride_widget).apply {
                val launchIntent =
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.stride_widget_container, launchIntent)
                setTextViewText(
                    R.id.stride_steps,
                    widgetData.getString("stride_steps", "0") ?: "0",
                )
                setTextViewText(
                    R.id.stride_goal,
                    "of ${widgetData.getString("stride_goal", "8000")} steps",
                )
                setTextViewText(
                    R.id.stride_progress,
                    widgetData.getString("stride_progress", "0%"),
                )
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
