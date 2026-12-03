import '/design/mtaxi_theme.dart';
import '/design/screen_heading.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:upgrader/upgrader.dart';

import '/backend/app_settings/app_settings.dart';
import '/flutter_flow/flutter_flow_util.dart';

class ForceUpdateGate extends StatefulWidget {
  const ForceUpdateGate({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<ForceUpdateGate> createState() => _ForceUpdateGateState();
}

class _ForceUpdateGateState extends State<ForceUpdateGate>
    with WidgetsBindingObserver {
  bool _checking = false;
  bool _forceRequired = false;
  bool _showSoftPrompt = false;

  final Upgrader _storeChecker =
      Upgrader(debugLogging: false, countryCode: 'KZ', languageCode: 'ru');
  String _resolvedStoreUrl = '';
  DateTime? _storeCheckedAt;
  bool _storeHasUpdate = false;
  String _currentVersion = '';
  int _currentBuild = 0;
  AppVersionPolicy _policy = const AppVersionPolicy();

  int _compareVersions(String a, String b) {
    final aParts = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final bParts = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final maxLen =
        aParts.length > bParts.length ? aParts.length : bParts.length;
    while (aParts.length < maxLen) {
      aParts.add(0);
    }
    while (bParts.length < maxLen) {
      bParts.add(0);
    }
    for (var i = 0; i < maxLen; i++) {
      if (aParts[i] == bParts[i]) {
        continue;
      }
      return aParts[i] < bParts[i] ? -1 : 1;
    }
    return 0;
  }

  Future<void> _openStore() async {
    final uri = Uri.tryParse(_resolvedStoreUrl);
    if (uri == null) return;
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication))
        throw StateError('Store unavailable');
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Не удалось открыть магазин. Проверьте подключение и повторите.')));
    }
  }

  Future<void> _checkVersion() async {
    if (_checking || kIsWeb || !(isAndroid || isiOS)) {
      return;
    }
    _checking = true;
    try {
      await primeAppRuntimeSettings();
      final packageInfo = await PackageInfo.fromPlatform();
      final policy = currentAppVersionPolicy;
      final currentVersion = packageInfo.version.trim();
      final currentBuild = int.tryParse(packageInfo.buildNumber.trim()) ?? 0;
      if (_storeCheckedAt == null ||
          DateTime.now().difference(_storeCheckedAt!) >=
              const Duration(minutes: 15)) {
        try {
          await _storeChecker.initialize().timeout(const Duration(seconds: 8));
          if (_storeCheckedAt != null)
            await _storeChecker
                .updateVersionInfo()
                .timeout(const Duration(seconds: 8));
          _storeHasUpdate = _storeChecker.isUpdateAvailable();
          _storeCheckedAt = DateTime.now();
        } catch (_) {/* Store lookup errors are not evidence of an update. */}
      }
      String validStore(String raw) {
        final u = Uri.tryParse(raw.trim());
        if (u?.scheme != 'https') return '';
        return isAndroid && u!.host == 'play.google.com' ||
                isiOS && u!.host == 'apps.apple.com'
            ? u.toString()
            : '';
      }

      final detectedStore =
          validStore(_storeChecker.versionInfo?.appStoreListingURL ?? '');
      final storeUrl = detectedStore.isNotEmpty
          ? detectedStore
          : validStore(policy.storeUrl);
      final forceRequired = policy.forceUpdateEnabled &&
          ((policy.minSupportedBuildNumber > 0 &&
                  currentBuild < policy.minSupportedBuildNumber) ||
              (policy.minSupportedVersion.isNotEmpty &&
                  _compareVersions(currentVersion, policy.minSupportedVersion) <
                      0));
      final mandatoryUpdate =
          storeUrl.isNotEmpty && (forceRequired || _storeHasUpdate);
      if (!mounted) {
        return;
      }
      setState(() {
        _policy = policy;
        _currentVersion = currentVersion;
        _currentBuild = currentBuild;
        _resolvedStoreUrl = storeUrl;
        _forceRequired = mandatoryUpdate;
        _showSoftPrompt = false;
      });
    } catch (_) {
      // Keep app usable if settings are temporarily unavailable.
    } finally {
      _checking = false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkVersion());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkVersion();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Widget _buildUpdateCard({
    required bool blocking,
    required BuildContext context,
  }) {
    final l10n = FFLocalizations.of(context);
    final updateMessage = _policy.updateMessage.isNotEmpty
        ? _policy.updateMessage
        : blocking
            ? FFLocalizations.of(context).getVariableText(
                ruText:
                    'Вышла новая версия приложения. Для продолжения обновите приложение.',
                kkText:
                    'Қолданбаның жаңа нұсқасы шықты. Жалғастыру үшін қолданбаны жаңартыңыз.',
              )
            : FFLocalizations.of(context).getVariableText(
                ruText:
                    'Доступна новая версия приложения. Рекомендуется обновиться.',
                kkText:
                    'Қолданбаның жаңа нұсқасы қолжетімді. Жаңарту ұсынылады.',
              );
    final targetLabel = _policy.latestVersion.isNotEmpty
        ? '${_policy.latestVersion} (${_policy.latestBuildNumber})'
        : _policy.minSupportedVersion.isNotEmpty
            ? '${_policy.minSupportedVersion} (${_policy.minSupportedBuildNumber})'
            : '';
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: MTaxiCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MTaxiScreenHeading(
                icon: Icons.system_update_alt,
                section: l10n.getVariableText(
                    ruText: 'ПОДКЛЮЧЕНИЕ', kkText: 'ҚОСЫЛУ'),
                title: blocking
                    ? l10n.getVariableText(
                        ruText: 'Требуется обновление', kkText: 'Жаңарту қажет')
                    : l10n.getVariableText(
                        ruText: 'Доступно обновление',
                        kkText: 'Жаңарту қолжетімді'),
                description: updateMessage,
              ),
              const SizedBox(height: 8),
              Text('$_currentVersion ($_currentBuild) → $targetLabel',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _openStore,
                child: Text(l10n.getVariableText(
                    ruText: 'Обновить', kkText: 'Жаңарту')),
              ),
              if (!blocking) ...[
                const SizedBox(height: 6),
                OutlinedButton(
                  onPressed: () => setState(() => _showSoftPrompt = false),
                  child: Text(
                      l10n.getVariableText(ruText: 'Позже', kkText: 'Кейін')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || !(isAndroid || isiOS)) {
      return widget.child;
    }

    if (_forceRequired) {
      return PopScope(
          canPop: false,
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.child,
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.72),
                child: Center(
                  child: _buildUpdateCard(
                    blocking: true,
                    context: context,
                  ),
                ),
              ),
            ],
          ));
    }

    if (_showSoftPrompt) {
      return Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          IgnorePointer(
            ignoring: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: SafeArea(
                child: _buildUpdateCard(
                  blocking: false,
                  context: context,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return widget.child;
  }
}
