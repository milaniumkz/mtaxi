import 'package:flutter/material.dart';
import 'mtaxi_theme.dart';
import 'mtaxi_icon.dart';

class ServiceTypeCards extends StatelessWidget {
  const ServiceTypeCards(
      {super.key,
      required this.value,
      required this.onChanged,
      required this.taxiLabel,
      required this.deliveryLabel,
      required this.taxiDescription,
      required this.deliveryDescription});
  final String value;
  final ValueChanged<String> onChanged;
  final String taxiLabel, deliveryLabel, taxiDescription, deliveryDescription;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, constraints) {
      final stacked = constraints.maxWidth < 340 &&
          MediaQuery.textScalerOf(context).scale(16) > 24;
      final width =
          stacked ? constraints.maxWidth : (constraints.maxWidth - 8) / 2;
      Widget card(String type, String title, String description, String icon) {
        final selected = value == type;
        return SizedBox(
          width: width,
          child: Semantics(
            button: true,
            selected: selected,
            child: Material(
              color: selected ? MTaxiDesign.selected(context) : scheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
                side: BorderSide(
                    color: selected ? scheme.primary : scheme.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('service-card-$type'),
                onTap: () => onChanged(type),
                child: Tooltip(
                  message: description,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          MTaxiIcon(icon, size: 17, color: scheme.primary),
                          const SizedBox(width: 7),
                          Flexible(
                              child: Text(title,
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onSurface))),
                        ]),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      return Wrap(spacing: 8, runSpacing: 8, children: [
        card('taxi', taxiLabel, taxiDescription, 'car'),
        card('delivery', deliveryLabel, deliveryDescription, 'parcel'),
      ]);
    });
  }
}
