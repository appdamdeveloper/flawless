package com.appdam.flawless

import android.app.Activity
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.UpdateAvailability

private const val UPDATE = 1004

/**
 * Google Play downloads and installs the update, with the user's consent.
 * Does nothing when the app was not installed from Play.
 * [resumeOnly] continues an update that was already started.
 */
fun updateFromPlay(activity: Activity, resumeOnly: Boolean) {
    val manager = AppUpdateManagerFactory.create(activity)
    manager.appUpdateInfo.addOnSuccessListener { info ->
        val state = info.updateAvailability()
        val wanted = state == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS ||
            (!resumeOnly && state == UpdateAvailability.UPDATE_AVAILABLE)
        if (wanted && info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE)) {
            manager.startUpdateFlowForResult(
                info,
                activity,
                AppUpdateOptions.newBuilder(AppUpdateType.IMMEDIATE).build(),
                UPDATE,
            )
        }
    }
}
