import 'package:flutter/material.dart';
import '/flutter_flow/internationalization.dart';
import 'mtaxi_theme.dart';
import 'screen_heading.dart';

class DriverApproval extends StatelessWidget {
  const DriverApproval(
      {super.key, required this.onProfile, required this.onSupport});
  final VoidCallback onProfile, onSupport;
  @override
  Widget build(BuildContext context) {
    String tr(String ru, String kk) =>
        FFLocalizations.of(context).getVariableText(ruText: ru, kkText: kk);
    return Scaffold(
        appBar: AppBar(title: const MTaxiBrand(compact: true)),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(14), children: [
          MTaxiScreenHeading(
            icon: Icons.schedule,
            section: tr('ПОДКЛЮЧЕНИЕ', 'ҚОСЫЛУ'),
            title: tr('Анкета на проверке', 'Сауалнама тексерілуде'),
            description: tr(
                'Администратор проверит анкету и документы. Принимать заказы можно после подтверждения.',
                'Әкімші сауалнама мен құжаттарды тексереді. Растаудан кейін тапсырыстарды қабылдай аласыз.'),
          ),
          const SizedBox(height: 10),
          MTaxiCard(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF403424)
                  : const Color(0xFFFFF0D3),
              padding: const EdgeInsets.all(9),
              child: Text(tr(
                  '1 000 бонусных ₸ — один раз после первого подтверждения. Бонусами можно оплачивать комиссию сервиса, вывести их нельзя.',
                  '1 000 бонус ₸ — алғаш расталғаннан кейін бір рет. Бонустармен сервис комиссиясын төлеуге болады, шығаруға болмайды.'))),
          const SizedBox(height: 8),
          FilledButton(
              onPressed: onProfile,
              child: Text(tr('Вернуться в профиль', 'Профильге оралу'))),
          OutlinedButton(
              onPressed: onSupport,
              child: Text(tr('Написать в поддержку', 'Қолдауға жазу'))),
        ])));
  }
}
