import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../core/fmt.dart';
import '../core/theme.dart';

// App-styled toast, confirm dialog and date picker (from the design canvas),
// used everywhere instead of Material's SnackBar / AlertDialog / showDatePicker.

enum ToastKind { success, error, info }

OverlayEntry? _toastEntry;
Timer? _toastTimer;

void _removeToast() {
  _toastTimer?.cancel();
  _toastTimer = null;
  _toastEntry?.remove();
  _toastEntry = null;
}

/// Dark rounded toast near the bottom (design: EntryDetail "status"), with an icon
/// and an optional mint action. One at a time; tap or wait to dismiss.
void showSnack(
  BuildContext context,
  String text, {
  ToastKind kind = ToastKind.success,
  String? action,
  VoidCallback? onAction,
  Duration duration = const Duration(milliseconds: 2800),
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _removeToast();
  final key = GlobalKey<_ToastState>();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Toast(
      key: key,
      text: text,
      kind: kind,
      action: action,
      onAction: onAction,
      onGone: () {
        if (_toastEntry == entry) _removeToast();
      },
    ),
  );
  _toastEntry = entry;
  overlay.insert(entry);
  SemanticsService.sendAnnouncement(View.of(context), text, Directionality.of(context));
  _toastTimer = Timer(duration, () => key.currentState?.dismiss());
}

class _Toast extends StatefulWidget {
  const _Toast({super.key, required this.text, required this.kind, required this.onGone, this.action, this.onAction});
  final String text;
  final ToastKind kind;
  final String? action;
  final VoidCallback? onAction;
  final VoidCallback onGone;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 180),
  )..forward();

  Future<void> dismiss() async {
    if (!mounted) return;
    await _c.reverse();
    widget.onGone();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottom = (mq.viewInsets.bottom > 0 ? mq.viewInsets.bottom + 16 : mq.viewPadding.bottom + 96);
    final (IconData icon, Color iconBg, Color iconFg) = switch (widget.kind) {
      ToastKind.success => (Icons.check_rounded, AppColors.mint, AppColors.primaryDark),
      ToastKind.error => (Icons.priority_high_rounded, const Color(0xFFF59E8B), const Color(0xFF5C1408)),
      ToastKind.info => (Icons.info_outline_rounded, const Color(0xFF3A4741), Colors.white),
    };
    final curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic, reverseCurve: Curves.easeIn);
    return Positioned(
      left: 18,
      right: 18,
      bottom: bottom,
      child: FadeTransition(
        opacity: curve,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, .35), end: Offset.zero).animate(curve),
          child: Semantics(
            liveRegion: true,
            container: true,
            child: Material(
              // toasts stay dark in both themes; in dark mode lift them off the page
              color: AppColors.isDark ? const Color(0xFF2A352F) : AppColors.ink,
              elevation: 6,
              shadowColor: Colors.black38,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: dismiss,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
                        child: Icon(icon, size: 18, color: iconFg),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.text,
                          style: const TextStyle(fontSize: 14, color: Colors.white, height: 1.4),
                        ),
                      ),
                      if (widget.action != null) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.mint,
                            minimumSize: const Size(44, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () {
                            widget.onAction?.call();
                            dismiss();
                          },
                          child: Text(
                            widget.action!,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Confirm dialog from the design (Months "edit?"): white card, title, muted text,
/// two equal buttons. Returns true only when confirmed.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? cancelLabel,
  bool danger = false,
}) async {
  final cancel = cancelLabel ?? 'common.cancel'.tr();
  final ok = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: cancel,
    barrierColor: AppColors.scrim,
    transitionDuration: const Duration(milliseconds: 200),
    transitionBuilder: (_, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(
        scale: Tween(begin: .96, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)),
        child: child,
      ),
    ),
    pageBuilder: (c, _, _) => SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(height: 10),
                  Text(message, style: TextStyle(fontSize: 14, color: AppColors.muted, height: 1.6)),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                          onPressed: () => Navigator.pop(c, false),
                          child: Text(cancel),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            backgroundColor: danger ? AppColors.danger : AppColors.primary,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                          ),
                          onPressed: () => Navigator.pop(c, true),
                          child: Text(confirmLabel),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return ok == true;
}

/// Month calendar in a bottom sheet (Saturday first; Bangla digits in Bangla).
/// Tapping a day picks it. Days outside [first]..[last] can't be picked.
Future<DateTime?> showBnDatePicker(
  BuildContext context, {
  required DateTime initial,
  required DateTime first,
  required DateTime last,
  String? title,
  Color? color,
}) => showModalBottomSheet<DateTime>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _BnCalendar(initial: initial, first: first, last: last, title: title ?? 'common.pickDate'.tr(), color: color ?? AppColors.primary),
);

class _BnCalendar extends StatefulWidget {
  const _BnCalendar({
    required this.initial,
    required this.first,
    required this.last,
    required this.title,
    required this.color,
  });
  final DateTime initial, first, last;
  final String title;
  final Color color;

  @override
  State<_BnCalendar> createState() => _BnCalendarState();
}

class _BnCalendarState extends State<_BnCalendar> {
  late DateTime _month = DateTime(widget.initial.year, widget.initial.month);

  DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  Widget build(BuildContext context) {
    final first = _day(widget.first), last = _day(widget.last), picked = _day(widget.initial);
    final canBack = DateTime(_month.year, _month.month).isAfter(DateTime(first.year, first.month));
    final canNext = DateTime(_month.year, _month.month).isBefore(DateTime(last.year, last.month));
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final lead = (DateTime(_month.year, _month.month).weekday + 1) % 7; // Saturday = 0
    final today = DateTime.now();
    final todayD = DateTime(today.year, today.month, today.day);
    final soft = Color.lerp(widget.color, AppColors.surface, .88)!;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                  tooltip: 'common.prevMonth'.tr(),
                  onPressed: canBack ? () => setState(() => _month = DateTime(_month.year, _month.month - 1)) : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Text(
                    bnMonthYear(_month),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: 'common.nextMonth'.tr(),
                  onPressed: canNext ? () => setState(() => _month = DateTime(_month.year, _month.month + 1)) : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                for (final w in [for (var i = 0; i < 7; i++) weekdayShort(i)])
                  Expanded(
                    child: Text(
                      w,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              children: [
                for (var i = 0; i < lead; i++) const SizedBox.shrink(),
                for (var d = 1; d <= days; d++)
                  Builder(
                    builder: (_) {
                      final date = DateTime(_month.year, _month.month, d);
                      final enabled = !date.isBefore(first) && !date.isAfter(last);
                      final selected = date == picked;
                      final isToday = date == todayD;
                      return Semantics(
                        button: true,
                        enabled: enabled,
                        selected: selected,
                        label: isToday ? 'common.dateToday'.tr(namedArgs: {'date': bnDayMonth(date)}) : bnDayMonth(date),
                        excludeSemantics: true,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: enabled ? () => Navigator.pop(context, date) : null,
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: selected ? widget.color : (isToday ? soft : null),
                              border: isToday && !selected ? Border.all(color: widget.color, width: 1.2) : null,
                            ),
                            child: Text(
                              bnDigits(d),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: selected || isToday ? FontWeight.w700 : FontWeight.w500,
                                color: selected
                                    ? Colors.white
                                    : enabled
                                    ? AppColors.ink
                                    : AppColors.outline,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(onPressed: () => Navigator.pop(context), child: Text('common.cancel'.tr())),
                ),
                if (!todayD.isBefore(first) && !todayD.isAfter(last)) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: widget.color,
                        side: BorderSide(color: widget.color),
                      ),
                      onPressed: () => Navigator.pop(context, todayD),
                      child: Text('common.today'.tr()),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
