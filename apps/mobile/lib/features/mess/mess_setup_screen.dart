import 'package:easy_localization/easy_localization.dart' show StringTranslateExtension;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../session/session_controller.dart';

/// After signup: create a new mess (becomes manager) or join with an invite code.
class MessSetupScreen extends ConsumerStatefulWidget {
  const MessSetupScreen({super.key});
  @override
  ConsumerState<MessSetupScreen> createState() => _MessSetupScreenState();
}

class _MessSetupScreenState extends ConsumerState<MessSetupScreen> {
  int _tab = 0; // 0 = join, 1 = create
  final _joinForm = GlobalKey<FormState>();
  final _createForm = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _room = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_code, _name, _address, _room]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function(SessionController s) action) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final s = ref.read(sessionProvider);
    try {
      await action(s);
      await s.refreshMembership(); // router goes to home
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _join() {
    if (!_joinForm.currentState!.validate()) return;
    _run((s) => s.client.rpc('join_mess', params: {
          'p_code': _code.text.trim().toUpperCase(),
          'p_room': _room.text.trim().isEmpty ? null : _room.text.trim(),
        }));
  }

  void _create() {
    if (!_createForm.currentState!.validate()) return;
    _run((s) => s.client.rpc('create_mess', params: {
          'p_name': _name.text.trim(),
          'p_address': _address.text.trim().isEmpty ? null : _address.text.trim(),
          'p_room': _room.text.trim().isEmpty ? null : _room.text.trim(),
        }));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final name = (s.user?.userMetadata?['full_name'] as String?) ?? '';
    return Scaffold(
      appBar: AppBar(
        actions: [TextButton(onPressed: s.signOut, child: Text('Logout', style: TextStyle(color: AppColors.muted)))],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(name.isEmpty ? 'setup.welcome'.tr() : 'setup.welcomeName'.tr(namedArgs: {'name': name}),
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text('setup.subtitle'.tr(),
                    style: TextStyle(fontSize: 16, color: AppColors.muted)),
                const SizedBox(height: 22),
                _Tabs(
                  index: _tab,
                  onChanged: (i) => setState(() {
                    _tab = i;
                    _error = null;
                  }),
                ),
                const SizedBox(height: 22),
                if (_tab == 0)
                  Form(
                    key: _joinForm,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const FieldLabel('Invite code'),
                      TextFormField(
                        controller: _code,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                          LengthLimitingTextInputFormatter(6),
                          _UpperCase(),
                        ],
                        validator: (v) => (v ?? '').trim().length != 6 ? 'setup.codeInvalid'.tr() : null,
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 6),
                        decoration: const InputDecoration(hintText: 'ABC123'),
                      ),
                      const SizedBox(height: 6),
                      Text('setup.codeHint'.tr(),
                          style: TextStyle(fontSize: 13, color: AppColors.muted)),
                      const SizedBox(height: 16),
                      FieldLabel('setup.roomLabel'.tr()),
                      TextFormField(controller: _room, decoration: InputDecoration(hintText: 'setup.roomHintJoin'.tr())),
                    ]),
                  )
                else
                  Form(
                    key: _createForm,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      FieldLabel('setup.messName'.tr()),
                      TextFormField(
                        controller: _name,
                        validator: (v) => (v ?? '').trim().isEmpty ? 'setup.nameRequired'.tr() : null,
                        decoration: InputDecoration(hintText: 'setup.nameHint'.tr()),
                      ),
                      const SizedBox(height: 16),
                      FieldLabel('setup.address'.tr()),
                      TextFormField(controller: _address, decoration: InputDecoration(hintText: 'setup.addressHint'.tr())),
                      const SizedBox(height: 16),
                      FieldLabel('setup.roomLabel'.tr()),
                      TextFormField(controller: _room, decoration: InputDecoration(hintText: 'setup.roomHintCreate'.tr())),
                      const SizedBox(height: 12),
                      MessageBox('setup.managerNote'.tr(),
                          error: false),
                    ]),
                  ),
                const SizedBox(height: 22),
                if (_error != null) ...[MessageBox(_error!), const SizedBox(height: 12)],
                PrimaryButton(
                  label: (_tab == 0 ? 'setup.join' : 'setup.create').tr(),
                  loading: _loading,
                  onPressed: _tab == 0 ? _join : _create,
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.index, required this.onChanged});
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: AppColors.track, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: List.generate(2, (i) {
            final on = i == index;
            return Expanded(
              child: Semantics(
                selected: on,
                button: true,
                child: GestureDetector(
                  onTap: () => onChanged(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: on ? AppColors.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text((i == 0 ? 'setup.tabJoin' : 'setup.tabCreate').tr(),
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: on ? AppColors.primary : AppColors.muted)),
                  ),
                ),
              ),
            );
          }),
        ),
      );
}

class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}
