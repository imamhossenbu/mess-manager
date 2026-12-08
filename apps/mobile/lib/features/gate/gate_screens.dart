import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/bn.dart';
import '../../core/env.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../session/session_controller.dart';
import '../support/support_screens.dart';

class _Centered extends StatelessWidget {
  const _Centered({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(mainAxisSize: MainAxisSize.min, children: children),
              ),
            ),
          ),
        ),
      );
}

Widget _iconTile(IconData icon, Color bg, Color fg) => Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(28)),
      child: Icon(icon, size: 46, color: fg),
    );

class SplashScreen extends ConsumerWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final error = s.membershipError;
    return _Centered(children: [
      const AppLogo(size: 72),
      const SizedBox(height: 20),
      const Text('মেস ম্যানেজার', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
      const SizedBox(height: 24),
      if (error == null)
        const CircularProgressIndicator()
      else ...[
        MessageBox(error),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: s.refreshMembership, child: const Text('আবার চেষ্টা করুন')),
      ],
    ]);
  }
}

class ForceUpdateScreen extends ConsumerWidget {
  const ForceUpdateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    return _Centered(children: [
      _iconTile(Icons.system_update_rounded, AppColors.primarySoft, AppColors.primary),
      const SizedBox(height: 22),
      const Text('নতুন version এসেছে', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      const Text('হিসাব ঠিক রাখতে এই update দরকার। Update না করলে app চালানো যাবে না।',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: Color(0xFF3D4A43), height: 1.6)),
      const SizedBox(height: 18),
      Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            Expanded(child: Text('আপনার version: ${bnDigits(s.appVersion)}', style: const TextStyle(color: AppColors.muted))),
            Text('নতুন: ${bnDigits(s.config?.latestVersion ?? '')}',
                style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
      const SizedBox(height: 22),
      PrimaryButton(
        label: 'Play Store থেকে update করুন',
        onPressed: () => launchUrl(Uri.parse(Env.playStoreUrl), mode: LaunchMode.externalApplication),
      ),
      const SizedBox(height: 10),
      const Text('আপনার সব হিসাব নিরাপদ আছে', style: TextStyle(fontSize: 13, color: AppColors.muted)),
    ]);
  }
}

class MaintenanceScreen extends ConsumerWidget {
  const MaintenanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final until = s.config?.maintenanceUntil;
    return _Centered(children: [
      _iconTile(Icons.build_rounded, AppColors.amberSoft, AppColors.amber),
      const SizedBox(height: 22),
      const Text('একটু কাজ চলছে', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      Text(
        s.config?.maintenanceMessage ?? 'App আরও ভালো করতে server-এ কাজ চলছে। আপনার কোনো হিসাব হারাবে না।',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 16, color: Color(0xFF3D4A43), height: 1.6),
      ),
      if (until != null) ...[
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              const Text('আবার চালু হবে আনুমানিক', style: TextStyle(fontSize: 13, color: AppColors.muted)),
              Text(
                '${bnDigits(until.day)} ${bnMonthYear(until).split(' ').first}, '
                '${bnDigits(until.hour % 12 == 0 ? 12 : until.hour % 12)}:${bnDigits(until.minute.toString().padLeft(2, '0'))} '
                '${until.hour < 12 ? 'AM' : 'PM'}',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.primary),
              ),
            ]),
          ),
        ),
      ],
      const SizedBox(height: 22),
      OutlinedButton(onPressed: s.loadConfig, child: const Text('আবার চেষ্টা করুন')),
    ]);
  }
}

/// The user's mess was blocked by an admin: no data until it is unblocked.
class MessBlockedScreen extends ConsumerWidget {
  const MessBlockedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final email = s.config?.supportEmail;
    return _Centered(children: [
      _iconTile(Icons.block_rounded, AppColors.dueSoft, AppColors.due),
      const SizedBox(height: 22),
      const Text('Mess-টা বন্ধ রাখা হয়েছে', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      Text(
        '"${s.membership?.messName ?? 'আপনার mess'}" admin সাময়িকভাবে block করেছে। '
        'এই সময় কোনো হিসাব দেখা বা লেখা যাবে না। আপনার হিসাব মুছে যায়নি।',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 16, color: Color(0xFF3D4A43), height: 1.6),
      ),
      if (email != null && email.isNotEmpty) ...[
        const SizedBox(height: 18),
        TextButton.icon(
          onPressed: () => launchUrl(Uri(scheme: 'mailto', path: email, query: 'subject=Mess block')),
          icon: const Icon(Icons.mail_outline_rounded),
          label: Text('Support: $email'),
        ),
      ],
      const SizedBox(height: 12),
      TextButton.icon(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SupportScreen())),
        icon: const Icon(Icons.support_agent_rounded),
        label: const Text('App-এর টিমকে লিখুন'),
      ),
      const SizedBox(height: 10),
      OutlinedButton(onPressed: s.refreshMembership, child: const Text('আবার দেখুন')),
      const SizedBox(height: 8),
      TextButton(onPressed: s.signOut, child: const Text('Logout')),
    ]);
  }
}

/// Shown when the app was built without --dart-define-from-file.
class MissingConfigApp extends StatelessWidget {
  const MissingConfigApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Supabase config missing.\nRun: flutter run --dart-define-from-file=env/dev.json',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}
