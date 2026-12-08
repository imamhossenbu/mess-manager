import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/errors.dart';
import '../core/theme.dart';
import 'common.dart';

/// (code stored in reports.reason, label shown)
const reportReasons = [
  ('abuse', 'গালিগালাজ বা হয়রানি'),
  ('wrong_entry', 'ভুল বা ভুয়া হিসাব'),
  ('spam', 'Spam বা বিজ্ঞাপন'),
  ('other', 'অন্য কিছু'),
];

/// What can be reported; matches reports.target_type in the database.
enum ReportTarget { message, meal, bazar, deposit, sharedExpense }

extension ReportTargetCode on ReportTarget {
  String get code => this == ReportTarget.sharedExpense ? 'shared_expense' : name;
}

Future<void> sendReport(SupabaseClient db, ReportTarget type, String id, String reason, String? details) => db.rpc(
  'report_content',
  params: {'p_target_type': type.code, 'p_target_id': id, 'p_reason': reason, 'p_details': details},
);

/// Opens the report sheet for one item and shows a toast when it is sent.
/// Entries default to "ভুল বা ভুয়া হিসাব", messages to "গালিগালাজ".
Future<void> showReportSheet(
  BuildContext context, {
  required ReportTarget type,
  required String id,
  required String label,
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => ReportSheet(
      target: label,
      initialReason: type == ReportTarget.message ? 0 : 1,
      onSend: (reason, details) => sendReport(Supabase.instance.client, type, id, reason, details),
    ),
  );
  if (sent == true && context.mounted) showSnack(context, 'Report পাঠানো হয়েছে, admin দেখবে');
}

/// "⋯" button for an entry's detail sheet; its menu has "Report করুন".
class EntryMoreButton extends StatelessWidget {
  const EntryMoreButton({super.key, required this.type, required this.id, required this.label});
  final ReportTarget type;
  final String id;
  final String label;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: 'আরও',
    icon: const Icon(Icons.more_horiz_rounded, color: AppColors.muted),
    onSelected: (_) => showReportSheet(context, type: type, id: id, label: label),
    itemBuilder: (_) => const [
      PopupMenuItem(
        value: 'report',
        child: Row(
          children: [
            Icon(Icons.flag_outlined, size: 20, color: AppColors.due),
            SizedBox(width: 10),
            Text('Report করুন'),
          ],
        ),
      ),
    ],
  );
}

/// Report something to the app admins (anonymous to the mess). Pops true when sent.
class ReportSheet extends StatefulWidget {
  const ReportSheet({super.key, required this.target, required this.onSend, this.initialReason = 0});
  final String target;
  final Future<void> Function(String reason, String? details) onSend;
  final int initialReason;

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  late int _reason = widget.initialReason;
  final _details = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final d = _details.text.trim();
      await widget.onSend(reportReasons[_reason].$1, d.isEmpty ? null : d);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, friendlyError(e), kind: ToastKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(18, 0, 18, 20 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Report করুন', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        Text(widget.target, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
        const SizedBox(height: 12),
        for (var i = 0; i < reportReasons.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _reason = i),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: _reason == i ? AppColors.dueSoft : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _reason == i ? AppColors.due : AppColors.field, width: 1.5),
                ),
                child: Row(
                  children: [
                    Icon(
                      _reason == i ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                      size: 20,
                      color: _reason == i ? AppColors.due : AppColors.field,
                    ),
                    const SizedBox(width: 10),
                    Text(reportReasons[i].$2, style: const TextStyle(fontSize: 15)),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        TextField(
          controller: _details,
          minLines: 2,
          maxLines: 3,
          maxLength: 500,
          decoration: const InputDecoration(hintText: 'আর কিছু বলতে চাইলে লিখুন (ঐচ্ছিক)', counterText: ''),
        ),
        const SizedBox(height: 10),
        const Text(
          'Report যাবে app-এর admin-এর কাছে। কে report করেছে, তা mess-এর কেউ জানবে না।',
          style: TextStyle(fontSize: 13, color: AppColors.muted),
        ),
        const SizedBox(height: 14),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.due),
          onPressed: _busy ? null : _send,
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                )
              : const Text('Report পাঠান'),
        ),
      ],
    ),
  );
}
