import 'mtaxi_icon.dart';
import 'package:flutter/material.dart';
import '/flutter_flow/internationalization.dart';
import 'mtaxi_theme.dart';

class MTaxiBottomNavigation extends StatelessWidget {
  const MTaxiBottomNavigation(
      {super.key,
      required this.index,
      required this.driver,
      required this.onTap});
  final int index;
  final bool driver;
  final ValueChanged<int> onTap;
  @override
  Widget build(BuildContext context) {
    String tr(String ru, String kk) =>
        FFLocalizations.of(context).getVariableText(ruText: ru, kkText: kk);
    final labels = [
      driver ? tr('Заказы', 'Тапсырыстар') : tr('Поездка', 'Сапар'),
      driver ? tr('Счёт', 'Шот') : tr('Кошелёк', 'Әмиян'),
      tr('История', 'Тарих'),
      tr('Профиль', 'Профиль')
    ];
    final icons = [driver ? 'file' : 'car', 'wallet', 'clock', 'user'];
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: MTaxiDesign.card(context),
      child: SafeArea(
        top: false,
        child: Row(children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
                child: Semantics(
              selected: index == i,
              button: true,
              child: InkWell(
                onTap: () => onTap(i),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 52),
                  padding:
                      const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
                  decoration: BoxDecoration(
                    color: index == i ? MTaxiDesign.selected(context) : null,
                    border: Border(
                        top: BorderSide(
                      color:
                          index == i ? MTaxiDesign.gold : scheme.outlineVariant,
                      width: 2,
                    )),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    MTaxiIcon(icons[i], size: 18, color: scheme.primary),
                    const SizedBox(height: 3),
                    Text(labels[i],
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurface,
                            fontWeight: index == i
                                ? FontWeight.w700
                                : FontWeight.w500)),
                  ]),
                ),
              ),
            )),
        ]),
      ),
    );
  }
}

/// Offstage tabs retain state but do not run active-screen GPS/navigation work.
class MTaxiTabActivity extends InheritedWidget {
  const MTaxiTabActivity(
      {super.key, required this.active, required super.child});
  final bool active;
  static bool isActive(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MTaxiTabActivity>()?.active ??
      true;
  @override
  bool updateShouldNotify(MTaxiTabActivity oldWidget) =>
      oldWidget.active != active;
}
