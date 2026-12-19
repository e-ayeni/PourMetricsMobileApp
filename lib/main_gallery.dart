// Development-only entry point: the design system gallery and the stocktake
// screens on demo data, with no sign-in and no network.
//
//   flutter run -t lib/main_gallery.dart
//
// Not part of the shipped app (lib/main.dart never imports it).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme/app_theme.dart';
import 'dev/gallery.dart';

void main() => runApp(const ProviderScope(child: GalleryApp()));

class GalleryApp extends StatefulWidget {
  const GalleryApp({super.key});
  @override
  State<GalleryApp> createState() => _GalleryAppState();
}

class _GalleryAppState extends State<GalleryApp> {
  // --dart-define=GALLERY_DARK=true starts in the dark theme;
  // --dart-define=GALLERY_START=components|shifts|count opens that screen.
  ThemeMode _mode = const bool.fromEnvironment('GALLERY_DARK')
      ? ThemeMode.dark
      : ThemeMode.light;
  static const _start = String.fromEnvironment('GALLERY_START');

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'PourMetrics gallery',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: _mode,
        home: _start.isEmpty
            ? GalleryHome(
                dark: _mode == ThemeMode.dark,
                onToggleDark: () => setState(() => _mode =
                    _mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark),
              )
            : galleryScreen(_start),
      );
}
