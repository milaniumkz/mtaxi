import 'package:flutter/material.dart';

class AdminPeriod {
  const AdminPeriod(this.from, this.to, this.label);

  final DateTime from;
  final DateTime to;
  final String label;

  factory AdminPeriod.days(int days, String label, {int endOffset = 0}) {
    final now = DateTime.now().toUtc().add(const Duration(hours: 5));
    final end = DateTime(now.year, now.month, now.day - endOffset);
    return AdminPeriod(
      DateTime(end.year, end.month, end.day - days + 1),
      end,
      label,
    );
  }

  Map<String, String> get query => {
        'from': _midnight(from).toIso8601String(),
        'to': _midnight(DateTime(to.year, to.month, to.day + 1))
            .subtract(const Duration(milliseconds: 1))
            .toIso8601String(),
      };

  static DateTime _midnight(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day)
          .subtract(const Duration(hours: 5));
}

class AdminPeriodPicker extends StatelessWidget {
  const AdminPeriodPicker({
    super.key,
    required this.period,
    required this.onChanged,
  });

  final AdminPeriod period;
  final ValueChanged<AdminPeriod> onChanged;

  @override
  Widget build(BuildContext context) {
    final periods = [
      AdminPeriod.days(1, 'Сегодня'),
      AdminPeriod.days(1, 'Вчера', endOffset: 1),
      AdminPeriod.days(7, 'Неделя'),
      AdminPeriod.days(30, '30 дней'),
    ];
    final localizations = MaterialLocalizations.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final option in periods)
          ChoiceChip(
            label: Text(option.label),
            selected: period.label == option.label,
            onSelected: (_) => onChanged(option),
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.date_range_outlined),
          label: Text(
            '${localizations.formatCompactDate(period.from)} – '
            '${localizations.formatCompactDate(period.to)}',
          ),
          onPressed: () async {
            final range = await showDateRangePicker(
              context: context,
              locale: const Locale('ru'),
              firstDate: DateTime(2020),
              lastDate: DateTime.now().add(const Duration(days: 1)),
              initialDateRange: DateTimeRange(
                start: period.from,
                end: period.to,
              ),
            );
            if (context.mounted && range != null) {
              onChanged(AdminPeriod(range.start, range.end, 'Свой период'));
            }
          },
        ),
        Text('Время Казахстана', style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
