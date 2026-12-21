package com.periodcare.period_care

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.BitmapFactory
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import java.io.File

/** Shows the latest drawing your partner sent. The app renders it to a PNG and stores the path. */
class DoodleWidget : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        appWidgetIds.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.widget_doodle)
            val path = widgetData.getString("doodle_path", null)
            val bmp = if (path != null && File(path).exists()) BitmapFactory.decodeFile(path) else null
            if (bmp != null) {
                views.setImageViewBitmap(R.id.doodle_image, bmp)
                views.setViewVisibility(R.id.doodle_empty, View.GONE)
            } else {
                views.setViewVisibility(R.id.doodle_empty, View.VISIBLE)
            }
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            if (launch != null) {
                val pi = PendingIntent.getActivity(context, 1, launch, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                views.setOnClickPendingIntent(R.id.doodle_root, pi)
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
