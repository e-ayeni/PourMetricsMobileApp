# LeFu uses a relocated Gson parser and reflective device configuration models.
# Its AARs do not bundle consumer keep rules. Preserve generic TypeToken
# signatures and SDK model names/fields in consuming release applications.
-keepattributes Signature,InnerClasses,EnclosingMethod,*Annotation*
-keep class com.lefu.gson.** { *; }
-keep class com.lefu.ppbase.** { *; }
-keep class com.lefu.ppbluetoothkit.** { *; }
-keep class com.lefu.bluetooth.** { *; }
-keep class com.peng.ppscale.** { *; }
