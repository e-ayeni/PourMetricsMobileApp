package com.example.pp_bluetooth_kit_flutter

import android.content.Context
import com.lefu.ppbase.PPSDKKit
import com.lefu.ppbase.util.OnLogCallBack
import com.peng.ppscale.PPBluetoothKit

// The binary SDK invokes its callback even when console logging is disabled.
// Drop raw SDK messages before they can reach Flutter or application log files.
private fun disableSensitiveSdkLogging() {
    PPSDKKit.setDebugLogCallBack(object : OnLogCallBack() {
        override fun logd(tag: String?, message: String?) = Unit
        override fun logi(tag: String?, message: String?) = Unit
        override fun logv(tag: String?, message: String?) = Unit
        override fun logw(tag: String?, message: String?) = Unit
        override fun loge(tag: String?, message: String?) = Unit
    })
    PPBluetoothKit.setDebug(false)
}

fun PpBluetoothKitFlutterPlugin.initSDK(
    context: Context,
    appKey: String,
    appSecret: String,
    encryptStr: String
) {
    disableSensitiveSdkLogging()
    PPBluetoothKit.setNetConfig(context, appKey, appSecret, encryptStr)
}

fun PpBluetoothKitFlutterPlugin.setDeviceSetting(context: Context, encryptStr: String) {
    disableSensitiveSdkLogging()
    PPBluetoothKit.setDeviceConfigJsonStr(context, encryptStr)
}
