# PourMetrics SDK patches

Upstream is https://github.com/LefuHengqi/pp_bluetooth_kit_flutter at commit
78caaea8da3400a19da47913b0f864ab6a122ba1. The upstream MIT license is retained.
The copy includes the upstream Dart, Android, iOS and Harmony implementation and
native frameworks. Upstream examples and tests are excluded.

The Flutter app consumes this directory as a path dependency so security changes
are reproducible on developer machines and CI builds.

## Credential logging

- Android initialization and configuration updates disable SDK console logging
  and install a callback that discards raw SDK messages before processing input.
- The Android wrapper no longer prints AppKey, AppSecret or configuration chunks.
- iOS disables SDK console logging, log files and message accumulation, and drops
  the native log callback instead of printing or forwarding its contents.
- Dart initialization logs an operation name without credential values.
- Configuration parse failures report a fixed message without exception contents.

When updating upstream, preserve these changes and check initialization and
configuration replacement paths on both platforms. SDK credentials still reach
the native SDK in application memory. This patch addresses log exposure.

## Android initialisation completion (2 December 2026)

The native `initSDK` handler now completes its method-channel result on success, invalid input, permission failure and SDK exceptions. Previously, success never replied, leaving Flutter awaiting initialisation rather than starting discovery. Failure replies use fixed error codes/messages and never forward vendor exception details.

Flutter requests Android scan/connect/advertise (or legacy location) permissions before initialising the SDK, which registers Bluetooth state listeners. Preserve this order when updating the integration. iOS already replies to successful initialisation.

## Release configuration parsing and SDK stdout (2 December 2026)

LeFu 4.6.13 bundles a relocated Gson (`com.lefu.gson`) and reflective device models, but its AARs do not supply consumer rules. In the previous release APK, the configuration TypeToken subclass had no Dalvik Signature annotation. Its parser reads the generic superclass at runtime. The library now exports scoped keep rules for LeFu/parser/model classes and Signature/inner-class metadata. Verify the actual release APK with `scripts/verify_lefu_release.py`; Flutter mocks alone cannot verify R8 output.

The native SDK key-derivation helper also calls System.out.println with credentials, bypassing its debug-log switch/callback. Initialisation now decodes the existing vendor configuration format privately and calls `setDeviceConfigJsonStr`, avoiding that helper. `LefuConfigurationDecoder` matches the existing MD5-derived AES/ECB/PKCS5Padding format; this is vendor compatibility, not a new cryptographic storage design. No plaintext configuration or credentials are persisted by this helper or passed to its log messages. A standalone JVM fixture check covers a known configuration, wrong key and malformed input.
