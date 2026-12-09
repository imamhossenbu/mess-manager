import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/env.dart';
import 'core/language.dart';
import 'core/theme.dart';
import 'core/theme_mode.dart';
import 'features/gate/gate_screens.dart';
import 'features/lock/app_lock.dart';
import 'features/lock/lock_screens.dart';
import 'features/notifications/push_service.dart';
import 'features/session/session_controller.dart';
import 'router.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();
  if (!Env.isConfigured) {
    runApp(const MissingConfigApp());
    return;
  }
  await Supabase.initialize(
    url: Env.supabaseUrl,
    publishableKey: Env.supabaseKey,
  );
  await PushService.instance.init(Supabase.instance.client);
  await AppLock.instance.init();
  await loadThemeChoice();
  final session = SessionController(Supabase.instance.client);
  runApp(
    EasyLocalization(
      supportedLocales: [for (final l in AppLanguage.values) l.locale],
      path: 'assets/translations',
      startLocale: AppLanguage.bn.locale,
      fallbackLocale: AppLanguage.bn.locale,
      saveLocale: true,
      useOnlyLangCode: true,
      child: ProviderScope(
        overrides: [sessionProvider.overrideWithValue(session)],
        child: MessManagerApp(session: session),
      ),
    ),
  );
}

class MessManagerApp extends StatefulWidget {
  const MessManagerApp({super.key, required this.session});
  final SessionController session;

  @override
  State<MessManagerApp> createState() => _MessManagerAppState();
}

class _MessManagerAppState extends State<MessManagerApp> with WidgetsBindingObserver {
  late final _router = buildRouter(widget.session);
  late Palette _palette = _pick();

  /// Light / dark from the Settings choice, the phone, and the admin's dark_mode switch.
  Palette _pick() => paletteFor(
    themeChoice.value,
    WidgetsBinding.instance.platformDispatcher.platformBrightness,
    allowed: widget.session.config?.feature('dark_mode') ?? true,
  );

  void _refresh() {
    final p = _pick();
    if (identical(p, _palette)) return;
    setState(() => _palette = p);
    AppColors.current = p;
    rebuildAllWidgets();
  }

  @override
  void initState() {
    super.initState();
    AppColors.current = _palette;
    WidgetsBinding.instance.addObserver(this);
    themeChoice.addListener(_refresh);
    widget.session.addListener(_refresh);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    themeChoice.removeListener(_refresh);
    widget.session.removeListener(_refresh);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => _refresh();

  @override
  Widget build(BuildContext context) {
    bindLanguage(context);
    return MaterialApp.router(
      onGenerateTitle: (_) => 'widgets.appTitle'.tr(),
      debugShowCheckedModeBanner: false,
      theme: buildTheme(_palette),
      routerConfig: _router,
      builder: (context, child) => AppLockGate(session: widget.session, child: child ?? const SizedBox.shrink()),
      locale: context.locale,
      supportedLocales: context.supportedLocales,
      localizationsDelegates: [...context.localizationDelegates, ...GlobalMaterialLocalizations.delegates],
    );
  }
}
