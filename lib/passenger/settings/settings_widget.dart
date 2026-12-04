import '/design/confirmation_dialog.dart';
import '/design/screen_heading.dart';
import '/design/mtaxi_theme.dart';
import '/auth/backend_auth/auth_util.dart';
import '/backend/app_city_tariffs/app_city_tariffs.dart';
import '/backend/backend_user_adapter.dart';
import '/backend/backend_calls/backend_calls.dart';
import '/backend/push_notifications/push_notifications_util.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/index.dart';
import 'package:flutter/material.dart';

import 'package:provider/provider.dart';
import 'settings_model.dart';
export 'settings_model.dart';

const _mtaxiText = Color(0xFF1B242B);
const _mtaxiMuted = Color(0xFF5C6862);
const _mtaxiMint = Color(0xFF104D38);
const _mtaxiOrange = Color(0xFFD5A039);

class SettingsWidget extends StatefulWidget {
  const SettingsWidget({super.key});

  static String routeName = 'settings';
  static String routePath = '/settings';

  @override
  State<SettingsWidget> createState() => _SettingsWidgetState();
}

class _SettingsWidgetState extends State<SettingsWidget> {
  late SettingsModel _model;

  final scaffoldKey = GlobalKey<ScaffoldState>();
  bool _isPersistingCitySelection = false;

  Future<List<String>> _loadCityTitles() async {
    return loadAppCityTitles();
  }

  Future<bool> _persistCitySelection({
    required String nextCity,
  }) async {
    final city = nextCity.trim();
    if (city.isEmpty || currentUserUid.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось сохранить поселок'),
            duration: Duration(seconds: 2),
          ),
        );
      }
      return false;
    }

    try {
      final response = await makeCloudCall(
        'updateUserPreferences',
        {'city': city},
      );
      if (response['success'] != true) {
        throw Exception(
          (response['error'] ?? 'Не удалось сохранить поселок').toString(),
        );
      }
      currentUserDocument =
          await applyBackendUserResponse(response) ?? currentUserDocument;
      FFAppState().CityCountry = city;
      FFAppState().update(() {});
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.toString().replaceFirst('Exception: ', '').trim().isNotEmpty
                  ? e.toString().replaceFirst('Exception: ', '').trim()
                  : 'Не удалось сохранить поселок',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return false;
    }
  }

  Future<void> _selectCity(String city, BuildContext sheetContext) async {
    if (_isPersistingCitySelection) {
      return;
    }
    safeSetState(() {
      _isPersistingCitySelection = true;
    });
    final saved = await _persistCitySelection(nextCity: city);
    if (mounted) {
      safeSetState(() {
        _isPersistingCitySelection = false;
      });
    } else {
      _isPersistingCitySelection = false;
    }
    if (!saved || !sheetContext.mounted ||
        ModalRoute.of(sheetContext)?.isCurrent == false) {
      return;
    }
    Navigator.pop(sheetContext);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          FFLocalizations.of(context).getVariableText(
            ruText: 'Поселок сохранен: $city',
            kkText: 'Елді мекен сақталды: $city',
          ),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openCityPicker(String selectedCity) async {
    final cities = await _loadCityTitles();
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    var query = '';
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (routeContext) => StatefulBuilder(
        builder: (context, updatePicker) {
          final l10n = FFLocalizations.of(context);
          final matches = cities.where(
            (city) => city.isNotEmpty && city.toLowerCase().contains(query),
          );
          return Scaffold(
            appBar: AppBar(title: const MTaxiBrand(compact: true)),
            body: SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  MTaxiScreenHeading(
                    icon: Icons.location_on_outlined,
                    section: l10n.getVariableText(
                      ruText: 'ПРОФИЛЬ И ПОМОЩЬ',
                      kkText: 'ПРОФИЛЬ ЖӘНЕ КӨМЕК',
                    ),
                    title: l10n.getVariableText(
                      ruText: 'Населённый пункт',
                      kkText: 'Елді мекен',
                    ),
                    description: l10n.getVariableText(
                      ruText: 'Выберите из доступного списка.',
                      kkText: 'Қолжетімді тізімнен таңдаңыз.',
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (cities.isNotEmpty)
                    TextField(
                      onChanged: (text) => updatePicker(
                        () => query = text.trim().toLowerCase(),
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.getVariableText(
                          ruText: 'Поиск',
                          kkText: 'Іздеу',
                        ),
                        prefixIcon: const Icon(Icons.search),
                      ),
                    ),
                  const SizedBox(height: 8),
                  if (matches.isEmpty)
                    Text(l10n.getVariableText(
                      ruText: 'Населённые пункты не найдены',
                      kkText: 'Елді мекендер табылмады',
                    )),
                  for (final city in matches)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: MTaxiCard(
                        padding: EdgeInsets.zero,
                        color: city == selectedCity
                            ? MTaxiDesign.selected(context)
                            : null,
                        child: ListTile(
                          dense: true,
                          selected: city == selectedCity,
                          title: Text(city),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _selectCity(city, routeContext),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ));
  }

  Future<void> _deleteAccount() async {
    final l10n = FFLocalizations.of(context);
    final confirmed = await showMTaxiConfirmation(
      context,
      icon: Icons.delete_outline,
      section: l10n.getVariableText(
        ruText: 'ПРОФИЛЬ И ПОМОЩЬ',
        kkText: 'ПРОФИЛЬ ЖӘНЕ КӨМЕК',
      ),
      title: l10n.getVariableText(
        ruText: 'Удалить аккаунт?',
        kkText: 'Есептік жазбаны жою керек пе?',
      ),
      description: l10n.getVariableText(
        ruText:
            'Аккаунт будет удалён. Если вход был давно, приложение попросит войти заново.',
        kkText:
            'Есептік жазба жойылады. Соңғы кіргеніңізге көп уақыт өтсе, қайта кіру қажет болады.',
      ),
      action: l10n.getVariableText(ruText: 'Удалить', kkText: 'Жою'),
      destructive: true,
    );
    if (!mounted || !confirmed) {
      return;
    }

    try {
      GoRouter.of(context).prepareAuthEvent(true);
      await authManager.deleteUser(context);
      GoRouter.of(context).clearRedirectLocation();
      if (!mounted) return;
      context.go(LoginWidget.routePath);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceFirst('Exception: ', '').trim().isNotEmpty
                ? e.toString().replaceFirst('Exception: ', '').trim()
                : FFLocalizations.of(context).getVariableText(
                    ruText:
                        'Не удалось удалить аккаунт. Выйдите и войдите заново, затем повторите удаление.',
                    kkText:
                        'Есептік жазбаны жою мүмкін болмады. Шығып, қайта кіріп, қайталап көріңіз.',
                  ),
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _model = createModel(context, () => SettingsModel());

    WidgetsBinding.instance.addPostFrameCallback((_) => safeSetState(() {}));
  }

  @override
  void dispose() {
    _model.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<FFAppState>();
    final effectiveCity = FFAppState().CityCountry.trim().isNotEmpty
        ? FFAppState().CityCountry.trim()
        : valueOrDefault(currentUserDocument?.city, '').trim();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pageBg = isDark ? const Color(0xFF14261F) : const Color(0xFFF3F3E9);
    final darkSurface =
        isDark ? const Color(0xFF20362E) : const Color(0xFFFFFFFF);
    final textColor = isDark ? Colors.white : _mtaxiText;
    final mutedColor = isDark ? const Color(0xFFB5CBBF) : _mtaxiMuted;

    return GestureDetector(
      onTap: () {
        FocusScope.of(context).unfocus();
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        key: scaffoldKey,
        backgroundColor: pageBg,
        appBar: AppBar(
          backgroundColor: darkSurface,
          iconTheme: IconThemeData(color: textColor),
          automaticallyImplyLeading: true,
          title: const MTaxiBrand(compact: true),
          centerTitle: false,
          elevation: 0.0,
        ),
        body: SafeArea(
          top: true,
          child: SingleChildScrollView(
            primary: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.zero,
                decoration: const BoxDecoration(
                  color: Colors.transparent,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.max,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MTaxiScreenHeading(
                      icon: Icons.settings_outlined,
                      section: FFLocalizations.of(context).getVariableText(
                        ruText: 'ПРОФИЛЬ И ПОМОЩЬ', kkText: 'ПРОФИЛЬ ЖӘНЕ КӨМЕК'),
                      title: FFLocalizations.of(context).getVariableText(
                        ruText: 'Настройки', kkText: 'Параметрлер'),
                    ),
                    const SizedBox(height: 8),

                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                          0.0, 0.0, 0.0, 8.0),
                      child: InkWell(
                        splashColor: Colors.transparent,
                        focusColor: Colors.transparent,
                        hoverColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                        onTap: () async {
                          await showModalBottomSheet(
                            context: context,
                            backgroundColor: darkSurface,
                            builder: (context) => SafeArea(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ListTile(
                                    leading: Icon(
                                      Icons.wb_sunny,
                                      color: FlutterFlowTheme.of(context)
                                          .secondaryText,
                                    ),
                                    title: Text(
                                      FFLocalizations.of(context)
                                          .getVariableText(
                                        ruText: 'Светлая тема',
                                        kkText: 'Жеңіл тақырып',
                                      ),
                                      style: FlutterFlowTheme.of(context)
                                          .bodyMedium
                                          .override(
                                            font: TextStyle(
                                              fontFamily: 'Noto Sans',
                                              fontWeight:
                                                  FlutterFlowTheme.of(context)
                                                      .bodyMedium
                                                      .fontWeight,
                                              fontStyle:
                                                  FlutterFlowTheme.of(context)
                                                      .bodyMedium
                                                      .fontStyle,
                                            ),
                                            color: FlutterFlowTheme.of(context)
                                                .primaryText,
                                            fontWeight:
                                                FlutterFlowTheme.of(context)
                                                    .bodyMedium
                                                    .fontWeight,
                                            fontStyle:
                                                FlutterFlowTheme.of(context)
                                                    .bodyMedium
                                                    .fontStyle,
                                          ),
                                    ),
                                    onTap: () {
                                      setDarkModeSetting(
                                          context, ThemeMode.light);
                                      Navigator.pop(context);
                                    },
                                  ),
                                  ListTile(
                                    leading: Icon(
                                      Icons.nights_stay,
                                      color: FlutterFlowTheme.of(context)
                                          .secondaryText,
                                    ),
                                    title: Text(
                                      FFLocalizations.of(context)
                                          .getVariableText(
                                        ruText: 'Тёмная тема',
                                        kkText: 'Қараңғы тақырып',
                                      ),
                                      style: FlutterFlowTheme.of(context)
                                          .bodyMedium
                                          .override(
                                            font: TextStyle(
                                              fontFamily: 'Noto Sans',
                                              fontWeight:
                                                  FlutterFlowTheme.of(context)
                                                      .bodyMedium
                                                      .fontWeight,
                                              fontStyle:
                                                  FlutterFlowTheme.of(context)
                                                      .bodyMedium
                                                      .fontStyle,
                                            ),
                                            color: FlutterFlowTheme.of(context)
                                                .primaryText,
                                            fontWeight:
                                                FlutterFlowTheme.of(context)
                                                    .bodyMedium
                                                    .fontWeight,
                                            fontStyle:
                                                FlutterFlowTheme.of(context)
                                                    .bodyMedium
                                                    .fontStyle,
                                          ),
                                    ),
                                    onTap: () {
                                      setDarkModeSetting(
                                          context, ThemeMode.dark);
                                      Navigator.pop(context);
                                    },
                                  ),
                                  ListTile(
                                    leading: Icon(
                                      Icons.settings,
                                      color: FlutterFlowTheme.of(context)
                                          .secondaryText,
                                    ),
                                    title: Text(
                                      FFLocalizations.of(context)
                                          .getVariableText(
                                        ruText: 'Системная',
                                        kkText: 'Жүйелік',
                                      ),
                                      style: FlutterFlowTheme.of(context)
                                          .bodyMedium
                                          .override(
                                            font: TextStyle(
                                              fontFamily: 'Noto Sans',
                                              fontWeight:
                                                  FlutterFlowTheme.of(context)
                                                      .bodyMedium
                                                      .fontWeight,
                                              fontStyle:
                                                  FlutterFlowTheme.of(context)
                                                      .bodyMedium
                                                      .fontStyle,
                                            ),
                                            color: FlutterFlowTheme.of(context)
                                                .primaryText,
                                            fontWeight:
                                                FlutterFlowTheme.of(context)
                                                    .bodyMedium
                                                    .fontWeight,
                                            fontStyle:
                                                FlutterFlowTheme.of(context)
                                                    .bodyMedium
                                                    .fontStyle,
                                          ),
                                    ),
                                    onTap: () {
                                      setDarkModeSetting(
                                          context, ThemeMode.system);
                                      Navigator.pop(context);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                        child: MTaxiCard(padding: EdgeInsets.zero, child: Row(
                          mainAxisSize: MainAxisSize.max,
                          children: [
                            Padding(
                              padding: const EdgeInsetsDirectional.fromSTEB(
                                  10, 12, 12, 12),
                              child: Icon(
                                Icons.palette_outlined,
                                color: mutedColor,
                                size: 24.0,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                FFLocalizations.of(context).getVariableText(
                                  ruText: 'Выбор темы',
                                  kkText: 'Тақырыпты таңдау',
                                ),
                                style: FlutterFlowTheme.of(context)
                                    .bodyMedium
                                    .override(color: textColor),
                              ),
                            ),
                          ],
                        )),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                          0.0, 0.0, 0.0, 8.0),
                      child: InkWell(
                        splashColor: Colors.transparent,
                        focusColor: Colors.transparent,
                        hoverColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                        onTap: () async {
                          await showModalBottomSheet(
                            context: context,
                            backgroundColor: darkSurface,
                            builder: (context) => SafeArea(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ListTile(
                                    leading: Icon(
                                      Icons.language,
                                      color: FlutterFlowTheme.of(context)
                                          .secondaryText,
                                    ),
                                    title: Text(
                                      FFLocalizations.of(context)
                                          .getVariableText(
                                        ruText: 'Русский',
                                        kkText: 'Орыс тілі',
                                      ),
                                      style: FlutterFlowTheme.of(context)
                                          .bodyMedium
                                          .override(
                                            font: TextStyle(
                                              fontFamily: 'Noto Sans',
                                              fontWeight:
                                                  FlutterFlowTheme.of(context)
                                                      .bodyMedium
                                                      .fontWeight,
                                              fontStyle:
                                                  FlutterFlowTheme.of(context)
                                                      .bodyMedium
                                                      .fontStyle,
                                            ),
                                            color: FlutterFlowTheme.of(context)
                                                .primaryText,
                                            fontWeight:
                                                FlutterFlowTheme.of(context)
                                                    .bodyMedium
                                                    .fontWeight,
                                            fontStyle:
                                                FlutterFlowTheme.of(context)
                                                    .bodyMedium
                                                    .fontStyle,
                                          ),
                                    ),
                                    onTap: () {
                                      setAppLanguage(context, 'ru');
                                      Navigator.pop(context);
                                    },
                                  ),
                                  ListTile(
                                    leading: Icon(
                                      Icons.language,
                                      color: FlutterFlowTheme.of(context)
                                          .secondaryText,
                                    ),
                                    title: Text(
                                      FFLocalizations.of(context)
                                          .getVariableText(
                                        ruText: 'Казахский',
                                        kkText: 'Қазақ тілі',
                                      ),
                                      style: FlutterFlowTheme.of(context)
                                          .bodyMedium
                                          .override(
                                            font: TextStyle(
                                              fontFamily: 'Noto Sans',
                                              fontWeight:
                                                  FlutterFlowTheme.of(context)
                                                      .bodyMedium
                                                      .fontWeight,
                                              fontStyle:
                                                  FlutterFlowTheme.of(context)
                                                      .bodyMedium
                                                      .fontStyle,
                                            ),
                                            color: FlutterFlowTheme.of(context)
                                                .primaryText,
                                            fontWeight:
                                                FlutterFlowTheme.of(context)
                                                    .bodyMedium
                                                    .fontWeight,
                                            fontStyle:
                                                FlutterFlowTheme.of(context)
                                                    .bodyMedium
                                                    .fontStyle,
                                          ),
                                    ),
                                    onTap: () {
                                      setAppLanguage(context, 'kk');
                                      Navigator.pop(context);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                        child: MTaxiCard(padding: EdgeInsets.zero, child: Row(
                          mainAxisSize: MainAxisSize.max,
                          children: [
                            Padding(
                              padding: const EdgeInsetsDirectional.fromSTEB(
                                  10, 12, 12, 12),
                              child: Icon(
                                Icons.language,
                                color: mutedColor,
                                size: 24.0,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                FFLocalizations.of(context).getVariableText(
                                  ruText: 'Выбор языка',
                                  kkText: 'Тілді таңдау',
                                ),
                                style: FlutterFlowTheme.of(context)
                                    .bodyMedium
                                    .override(color: textColor),
                              ),
                            ),
                          ],
                        )),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                          0.0, 0.0, 0.0, 8.0),
                      child: InkWell(
                        splashColor: Colors.transparent,
                        focusColor: Colors.transparent,
                        hoverColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                        onTap: () => _openCityPicker(effectiveCity),
                        child: MTaxiCard(padding: EdgeInsets.zero, child: Row(
                          mainAxisSize: MainAxisSize.max,
                          children: [
                            Padding(
                              padding: const EdgeInsetsDirectional.fromSTEB(
                                  10, 12, 12, 12),
                              child: Icon(
                                Icons.location_on_outlined,
                                color: mutedColor,
                                size: 24.0,
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    FFLocalizations.of(context).getVariableText(
                                      ruText: 'Населённый пункт',
                                      kkText: 'Елді мекен',
                                    ),
                                    style: FlutterFlowTheme.of(context)
                                        .bodyMedium
                                        .override(color: textColor),
                                  ),
                                  Text(
                                    effectiveCity.isNotEmpty
                                        ? effectiveCity
                                        : FFLocalizations.of(context)
                                            .getVariableText(
                                            ruText: 'Не выбран',
                                            kkText: 'Таңдалмаған',
                                          ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: FlutterFlowTheme.of(context)
                                        .bodySmall
                                        .override(
                                          color: mutedColor,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right,
                              color: mutedColor,
                            ),
                          ],
                        )),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                          0.0, 0.0, 0.0, 8.0),
                      child: Row(
                        mainAxisSize: MainAxisSize.max,
                        children: [
                          Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                                10, 12, 12, 12),
                            child: Icon(
                              Icons.volume_up_outlined,
                              color: mutedColor,
                              size: 24.0,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              FFLocalizations.of(context).getVariableText(
                                ruText: 'Звук',
                                kkText: 'Дыбыс',
                              ),
                              style: FlutterFlowTheme.of(context)
                                  .bodyMedium
                                  .override(color: textColor),
                            ),
                          ),
                          Switch(
                            value: FFAppState().soundEnabled,
                            activeThumbColor: _mtaxiOrange,
                            activeTrackColor: _mtaxiMint,
                            inactiveThumbColor: mutedColor,
                            onChanged: (value) async {
                              setState(() {
                                FFAppState().soundEnabled = value;
                              });
                              FFAppState().update(() {});
                              await syncCurrentFcmTokenState(
                                orderAlertsEnabled: value,
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                          0.0, 0.0, 0.0, 8.0),
                      child: InkWell(
                        splashColor: Colors.transparent,
                        focusColor: Colors.transparent,
                        hoverColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                        onTap: _deleteAccount,
                        child: Row(
                          mainAxisSize: MainAxisSize.max,
                          children: [
                            Padding(
                              padding: const EdgeInsetsDirectional.fromSTEB(
                                  10, 12, 12, 12),
                              child: Icon(
                                Icons.delete_outline,
                                color: mutedColor,
                                size: 24.0,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                FFLocalizations.of(context).getVariableText(
                                  ruText: 'Удалить аккаунт',
                                  kkText: 'Есептік жазбаны жою',
                                ),
                                style: FlutterFlowTheme.of(context)
                                    .bodyMedium
                                    .override(color: textColor),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24.0),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
