import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/env.dart';
import 'core/theme.dart';
import 'features/gate/gate_screens.dart';
import 'features/notifications/push_service.dart';
import 'features/session/session_controller.dart';
import 'router.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!Env.isConfigured) {
    runApp(const MissingConfigApp());
    return;
  }
  await Supabase.initialize(
    url: Env.supabaseUrl,
    publishableKey: Env.supabaseKey,
  );
  await PushService.instance.init(Supabase.instance.client);
  final session = SessionController(Supabase.instance.client);
  runApp(
    ProviderScope(
      overrides: [sessionProvider.overrideWithValue(session)],
      child: MessManagerApp(session: session),
    ),
  );
}

class MessManagerApp extends StatefulWidget {
  const MessManagerApp({super.key, required this.session});
  final SessionController session;

  @override
  State<MessManagerApp> createState() => _MessManagerAppState();
}

class _MessManagerAppState extends State<MessManagerApp> {
  late final _router = buildRouter(widget.session);

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'মেস ম্যানেজার',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    routerConfig: _router,
    locale: const Locale('bn'),
    supportedLocales: const [Locale('bn'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
  );
}
