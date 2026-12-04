import '/flutter_flow/internationalization.dart';
import 'package:flutter/material.dart';

/// Approved MTaxi light palette. Dark mode keeps semantic, readable surfaces.
abstract final class MTaxiDesign {
  static const ink = Color(0xFF153228);
  static const canvas = Color(0xFFF3F3E9);
  static const gold = Color(0xFFD5A039);
  static const teal = Color(0xFF287657);
  static const surface = Color(0xFFE5EEE2);
  static const border = Color(0xFFD3DFD2);
  static const muted = Color(0xFF425B50);
  static const font = 'Liberation Sans';
  static const paper = Color(0xFFFFFEF9);
  static const forest = Color(0xFF104D38);
  static const night = Color(0xFF14261F);
  static const nightCard = Color(0xFF20362E);
  static const nightSelected = Color(0xFF2B493D);
  static const pale = Color(0xFFBEE4CE);

  static Color page(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? night : canvas;
  static Color card(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? nightCard : paper;
  static Color selected(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? nightSelected : surface;

  static Color mapBackground(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF253E34)
          : const Color(0xFFE4EADF);

  static ColorFilter mapTone(BuildContext context) => ColorFilter.mode(
        Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF476352)
            : const Color(0xFFDDE8DB),
        BlendMode.multiply,
      );

  static ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: gold,
      brightness: brightness,
      primary: dark ? pale : forest,
      onPrimary: dark ? ink : paper,
      secondary: dark ? const Color(0xFFBEE4CE) : const Color(0xFF104D38),
      surface: dark ? nightCard : paper,
      outline: dark ? const Color(0xFF466054) : const Color(0xFFBCCDBF),
      outlineVariant: dark ? const Color(0xFF365449) : border,
      onSurface: dark ? Colors.white : ink,
      error: dark ? const Color(0xFFFFB4AB) : const Color(0xFF993F32),
    );
    final base = ThemeData(
      useMaterial3: false,
      brightness: brightness,
      fontFamily: font,
      fontFamilyFallback: const ['Noto Sans'],
      colorScheme: scheme,
      scaffoldBackgroundColor: dark ? night : canvas,
      disabledColor: dark ? Colors.white38 : const Color(0xFF617068),
      visualDensity: VisualDensity.standard,
    );
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    return base.copyWith(
      textTheme: base.textTheme
          .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
            fontFamily: font,
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        border: outline,
        enabledBorder: outline,
        focusedBorder: outline.copyWith(
            borderSide: const BorderSide(color: teal, width: 2)),
        errorBorder:
            outline.copyWith(borderSide: BorderSide(color: scheme.error)),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        labelStyle:
            TextStyle(color: dark ? Colors.white70 : muted, fontSize: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        textStyle: const TextStyle(
            fontFamily: font, fontWeight: FontWeight.w700, fontSize: 14),
      )),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              foregroundColor: scheme.onSurface,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9)))),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
        foregroundColor: scheme.onSurface,
        minimumSize: const Size(48, 48),
      )),
      iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(minimumSize: const Size(48, 48))),
      checkboxTheme: CheckboxThemeData(
          fillColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected) ? teal : null)),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: teal),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: ink,
        actionTextColor: gold,
        disabledActionTextColor: Colors.white70,
        contentTextStyle:
            TextStyle(fontFamily: font, fontSize: 14, color: Colors.white),
      ),
      dividerTheme: DividerThemeData(color: dark ? Colors.white12 : border),
      bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: scheme.surface,
          shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)))),
    );
  }
}

class MTaxiBrand extends StatelessWidget {
  const MTaxiBrand({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) {
    if (compact) {
      return const Text('MTaxi',
          style: TextStyle(
              fontFamily: MTaxiDesign.font,
              fontSize: 23,
              fontWeight: FontWeight.w700,
              letterSpacing: -1.2));
    }
    return Row(children: [
      Image.asset('assets/design/logo.png',
          width: 48, height: 48, semanticLabel: 'MTaxi'),
      const SizedBox(width: 12),
      const Text('MTaxi',
          style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700)),
    ]);
  }
}

class MTaxiCard extends StatelessWidget {
  const MTaxiCard(
      {super.key,
      required this.child,
      this.color,
      this.padding = const EdgeInsets.all(17)});
  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: color ?? MTaxiDesign.card(context),
          border: Border.all(color: Theme.of(context).dividerColor),
          borderRadius: BorderRadius.circular(10),
        ),
        child: child,
      );
}

class MTaxiFeedback extends StatelessWidget {
  const MTaxiFeedback(
      {super.key,
      required this.title,
      required this.message,
      this.onRetry,
      this.loading = false,
      this.icon = Icons.info_outline});
  final String title, message;
  final VoidCallback? onRetry;
  final bool loading;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Center(
          child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (loading)
            const CircularProgressIndicator()
          else
            Icon(icon,
                size: 40, color: Theme.of(context).colorScheme.secondary),
          const SizedBox(height: 20),
          Semantics(
              liveRegion: true,
              child: Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w700))),
          const SizedBox(height: 10),
          Text(message, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: 20),
            FilledButton(
                onPressed: onRetry,
                child: Text(FFLocalizations.of(context)
                    .getVariableText(ruText: 'Повторить', kkText: 'Қайталау')))
          ],
        ]),
      ));
}

class MTaxiUploadError extends StatelessWidget {
  const MTaxiUploadError(
      {super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final l10n = FFLocalizations.of(context);
    return Semantics(
        liveRegion: true,
        child: MTaxiCard(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              Icon(Icons.file_upload_outlined,
                  color: Theme.of(context).colorScheme.error, size: 32),
              const SizedBox(height: 12),
              Text(
                  l10n.getVariableText(
                      ruText: 'Проверьте фото', kkText: 'Фотоны тексеріңіз'),
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Text(message),
              const SizedBox(height: 16),
              FilledButton(
                  onPressed: onRetry,
                  child: Text(l10n.getVariableText(
                      ruText: 'Повторить загрузку', kkText: 'Қайта жүктеу'))),
            ])));
  }
}
