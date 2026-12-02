package com.example.pp_bluetooth_kit_flutter

import android.content.Context
import android.util.Base64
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
    // setNetConfig's internal helper prints raw credentials to System.out.
    // Preserve its format without invoking that logging path.
    val configJson = LefuConfigurationDecoder.decode(appKey, appSecret, encryptStr) {
        Base64.decode(it, Base64.DEFAULT)
    }
    PPBluetoothKit.setDeviceConfigJsonStr(context, configJson)
}

fun PpBluetoothKitFlutterPlugin.setDeviceSetting(context: Context, encryptStr: String) {
    disableSensitiveSdkLogging()
    PPBluetoothKit.setDeviceConfigJsonStr(context, encryptStr)
}
