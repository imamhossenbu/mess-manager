import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../core/fmt.dart';
import '../core/theme.dart';
import '../features/meals/meal_data.dart' show MemberLite;
import '../features/mess/home_data.dart' show todayBd;
import 'feedback.dart' show showBnDatePicker;

/// Person + date filter for a month's list (bazar, deposits). Null means "everyone" / "every day".
class ListFilterBar extends StatelessWidget {
  const ListFilterBar({
    super.key,
    required this.members,
    required this.month,
    required this.personId,
    required this.date,
    required this.onPerson,
    required this.onDate,
    this.color,
  });

  final List<MemberLite> members;
  final DateTime month;
  final String? personId;
  final DateTime? date;
  final ValueChanged<String?> onPerson;
  final ValueChanged<DateTime?> onDate;
  final Color? color;

  Future<void> _pickPerson(BuildContext context) async {
    final c = color ?? AppColors.primary;
    // the sheet returns '' for "everyone" so a dismissed sheet (null) changes nothing
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 12),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('filter.personTitle'.tr(), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
              for (final (id, name) in [
                ('', 'filter.everyone'.tr()),
                for (final m in members) (m.userId, m.name),
              ])
                ListTile(
                  title: Text(name),
                  trailing: (personId ?? '') == id ? Icon(Icons.check_rounded, color: c) : null,
                  onTap: () => Navigator.of(ctx).pop(id),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) onPerson(picked.isEmpty ? null : picked);
  }

  Future<void> _pickDate(BuildContext context) async {
    final today = todayBd();
    final first = DateTime(month.year, month.month);
    final end = DateTime(month.year, month.month + 1, 0);
    final last = end.isAfter(today) ? today : end;
    final d = await showBnDatePicker(
      context,
      initial: date ?? last,
      first: first,
      last: last,
      title: 'filter.dateTitle'.tr(),
      color: color,
    );
    if (d != null) onDate(d);
  }

  @override
  Widget build(BuildContext context) {
    final person = personId == null ? null : members.where((m) => m.userId == personId).firstOrNull;
    return Row(
      children: [
        Expanded(
          child: _FilterChip(
            icon: Icons.person_outline_rounded,
            label: person?.name ?? 'filter.everyone'.tr(),
            active: personId != null,
            color: color,
            onTap: () => _pickPerson(context),
            onClear: () => onPerson(null),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _FilterChip(
            icon: Icons.calendar_today_outlined,
            label: date == null ? 'filter.allDays'.tr() : bnDayMonth(date!),
            active: date != null,
            color: color,
            onTap: () => _pickDate(context),
            onClear: () => onDate(null),
          ),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    required this.onClear,
    this.color,
  });
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap, onClear;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.primary;
    final fg = active ? c : AppColors.ink;
    return Material(
      color: active ? c.withValues(alpha: 0.10) : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: active ? c : AppColors.line, width: active ? 1.4 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Row(
            children: [
              const SizedBox(width: 12),
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: fg),
                ),
              ),
              if (active)
                IconButton(
                  tooltip: 'filter.clear'.tr(),
                  visualDensity: VisualDensity.compact,
                  onPressed: onClear,
                  icon: Icon(Icons.close_rounded, size: 18, color: c),
                )
              else ...[
                Icon(Icons.expand_more_rounded, size: 20, color: AppColors.muted),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// "৩টি · মোট ৳১,২০০" under a filtered list.
class FilterSummary extends StatelessWidget {
  const FilterSummary({super.key, required this.count, required this.total});
  final int count;
  final num total;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      'filter.summary'.tr(namedArgs: {'count': bnDigits(count), 'total': bnMoney(total)}),
      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.muted),
    ),
  );
}
