import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'arc/bridge.dart';
import 'arc/desktop.dart';
import 'features/settings/app_settings.dart';
import 'features/settings/settings_providers.dart';
import 'l10n/l10n.dart';

/// Flutter owns the native window, services, and pre-WebView recovery screen.
/// The packaged React document owns the entire interactive application.
class UesshApp extends ConsumerWidget {
  const UesshApp({super.key, required this.bridge});
  final ArcBridge bridge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return DynamicColorBuilder(
      builder: (light, dark) => MaterialApp(
        title: 'uessh',
        debugShowCheckedModeBanner: false,
        themeMode: settings.themeMode,
        darkTheme: ThemeData.dark(),
        locale: switch (settings.language) {
          AppLanguage.zh => const Locale('zh'),
          AppLanguage.en => const Locale('en'),
          AppLanguage.system => null,
        },
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        localeResolutionCallback: (locale, _) => resolveAppLocale(locale),
        home: Builder(
          builder: (context) {
            currentL10n = AppLocalizations.of(context);
            final night = Theme.of(context).brightness == Brightness.dark;
            final accent = settings.followSystemAccent
                ? (night ? dark : light)?.primary
                : null;
            bridge.appearance(
              currentL10n.localeName,
              night,
              accent?.toARGB32(),
            );
            return Material(child: ArcDesktop(bridge: bridge));
          },
        ),
      ),
    );
  }
}
