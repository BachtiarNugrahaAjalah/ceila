import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/entry_entity.dart';

/// Row of buttons to pick what kind of entry to add.
class EntryTypeSelector extends StatelessWidget {
  final EntryKind selected;
  final bool enabled;
  final ValueChanged<EntryKind> onSelected;

  const EntryTypeSelector({
    super.key,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final options = [
      (EntryKind.task, 'Tugas', Icons.check_circle_outline, colors.task),
      (EntryKind.expense, 'Keluar', Icons.arrow_upward_rounded, colors.expense),
      (EntryKind.income, 'Masuk', Icons.arrow_downward_rounded, colors.income),
      (
        EntryKind.maintenance,
        'Servis',
        Icons.build_outlined,
        colors.maintenance,
      ),
    ];

    return Row(
      children: [
        for (final (index, (kind, label, icon, tone)) in options.indexed) ...[
          if (index > 0) const SizedBox(width: 8),
          Expanded(
            child: _TypeOptionButton(
              label: label,
              icon: icon,
              tone: tone,
              selected: selected == kind,
              enabled: enabled,
              onTap: () => onSelected(kind),
            ),
          ),
        ],
      ],
    );
  }
}

class _TypeOptionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final CeilaTone tone;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _TypeOptionButton({
    required this.label,
    required this.icon,
    required this.tone,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final bg = selected ? tone.bg : colors.surfaceSubtle;
    final fg = selected ? tone.fg : colors.textSecondary;

    return Opacity(
      opacity: enabled || selected ? 1.0 : 0.45,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? tone.fg : colors.border,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 19, color: fg),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
