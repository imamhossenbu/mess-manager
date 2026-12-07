import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bn.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../session/session_controller.dart';
import 'polls_data.dart';

/// Ending choices offered when a poll is made: (label, closing time; null = until someone ends it).
List<(String, DateTime?)> pollEndChoices(DateTime now) {
  DateTime at10(DateTime d) => DateTime(d.year, d.month, d.day, 22);
  final today = DateTime(now.year, now.month, now.day);
  return [
    ('নিজে শেষ না করা পর্যন্ত', null),
    if (now.isBefore(at10(today).subtract(const Duration(minutes: 30)))) ('আজ রাত ১০টা', at10(today)),
    ('কাল রাত ১০টা', at10(today.add(const Duration(days: 1)))),
    ('৩ দিন পর', at10(today.add(const Duration(days: 3)))),
  ];
}

/// Any member starts a poll. Pops true when made.
class PollCreateSheet extends ConsumerStatefulWidget {
  const PollCreateSheet({super.key});

  @override
  ConsumerState<PollCreateSheet> createState() => _PollCreateSheetState();
}

class _PollCreateSheetState extends ConsumerState<PollCreateSheet> {
  final _question = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()];
  final _noFocus = FocusNode(skipTraversal: true);
  bool _multiple = false;
  bool _memberOptions = true;
  late DateTime? _closes = pollEndChoices(DateTime.now())[1].$2;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _question.dispose();
    for (final c in _options) {
      c.dispose();
    }
    _noFocus.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    FocusScope.of(context).requestFocus(_noFocus);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = await showBnDatePicker(
      context,
      initial: _closes ?? today.add(const Duration(days: 1)),
      first: today,
      last: today.add(const Duration(days: 30)),
      title: 'কোন দিন রাত ১০টায় শেষ হবে',
    );
    if (d != null) setState(() => _closes = DateTime(d.year, d.month, d.day, 22));
  }

  Future<void> _save() async {
    final opts = [for (final c in _options) c.text.trim()].where((o) => o.isNotEmpty).toList();
    if (_question.text.trim().isEmpty) return setState(() => _error = 'প্রশ্নটা লিখুন');
    if ({for (final o in opts) o.toLowerCase()}.length < 2) {
      return setState(() => _error = 'অন্তত ২টা আলাদা option দিন');
    }
    if (_closes != null && !_closes!.isAfter(DateTime.now())) {
      return setState(() => _error = 'শেষ হওয়ার সময় পার হয়ে গেছে, অন্যটা বাছুন');
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final s = ref.read(sessionProvider);
    try {
      await createPoll(
        s.client,
        mess: s.membership!.messId,
        question: _question.text,
        options: opts,
        multiple: _multiple,
        memberOptions: _memberOptions,
        closesAt: _closes,
      );
      if (mounted) {
        showSnack(context, 'Poll শুরু হয়েছে, সবাইকে জানানো হয়েছে');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final choices = pollEndChoices(now);
    final custom = _closes != null && !choices.any((c) => c.$2 == _closes);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('নতুন Poll', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              const FieldLabel('প্রশ্ন'),
              TextField(
                controller: _question,
                maxLength: 200,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(hintText: 'যেমন: শুক্রবার দুপুরে বিশেষ কী হবে?', counterText: ''),
              ),
              const SizedBox(height: 14),
              const FieldLabel('Option'),
              for (var i = 0; i < _options.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    controller: _options[i],
                    maxLength: 100,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      hintText: 'Option ${bnDigits(i + 1)}',
                      counterText: '',
                      suffixIcon: _options.length > 2
                          ? IconButton(
                              tooltip: 'বাদ দিন',
                              icon: const Icon(Icons.close_rounded, size: 20),
                              onPressed: () => setState(() => _options.removeAt(i).dispose()),
                            )
                          : null,
                    ),
                  ),
                ),
              if (_options.length < 10)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _options.add(TextEditingController())),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('আরো option'),
                  ),
                ),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _multiple,
                onChanged: (v) => setState(() => _multiple = v),
                title: const Text('একজন একাধিক option-এ ভোট দিতে পারবে'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _memberOptions,
                onChanged: (v) => setState(() => _memberOptions = v),
                title: const Text('অন্যরাও নতুন option যোগ করতে পারবে'),
              ),
              const SizedBox(height: 6),
              const FieldLabel('কখন শেষ হবে'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, at) in choices)
                    ChoiceChip(
                      label: Text(label),
                      selected: _closes == at,
                      onSelected: (_) => setState(() => _closes = at),
                    ),
                  ChoiceChip(
                    label: Text(custom ? '${bnDayWord(_closes!, now)} রাত ১০টা' : 'তারিখ বাছুন'),
                    selected: custom,
                    onSelected: (_) => _pickDay(),
                  ),
                ],
              ),
              if (_error != null) ...[const SizedBox(height: 12), MessageBox(_error!)],
              const SizedBox(height: 16),
              PrimaryButton(label: 'Poll শুরু করুন', loading: _saving, onPressed: _save),
              const SizedBox(height: 6),
              const Text(
                'Poll শুরু হলে mess-এর সবাই notification পাবে।',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
