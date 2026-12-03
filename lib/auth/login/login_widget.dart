import 'guest_support_widget.dart';
import 'whatsapp_code_dialog.dart';
import '/utils/kazakhstan_phone_formatter.dart';
import '/design/mtaxi_theme.dart';
import '/auth/backend_auth/auth_util.dart';
import '/auth/backend_auth/backend_user_provider.dart';
import '/backend/backend.dart';
import '/backend/backend_session.dart';
import '/backend/backend_user_adapter.dart';
import '/component/set_role/set_role_widget.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/index.dart';
import '/web_host_mode.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webviewx_plus/webviewx_plus.dart';

class LoginWidget extends StatefulWidget {
  const LoginWidget({super.key});
  static String routeName = 'login';
  static String routePath = '/login';
  @override
  State<LoginWidget> createState() => _LoginWidgetState();
}

class _LoginWidgetState extends State<LoginWidget> {
  final _formKey = GlobalKey<FormState>();
  final _phone = TextEditingController(text: '+7');
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _register = false;
  String? _registrationRole;
  bool _busy = false;
  bool _obscure = true;
  bool _accepted = false;
  String _error = '';
  static const _preferWhatsApp = bool.fromEnvironment(
    'MTAXI_PREFER_WHATSAPP',
    defaultValue: bool.fromEnvironment('MTAXI_REQUIRE_REMOTE_BACKEND'),
  );
  bool _passwordSelected = false;
  bool get _useWhatsApp => _preferWhatsApp && !_adminHost && !_passwordSelected;
  bool get _adminHost => kIsWeb && isWebAdminHost();
  String _tr(String ru, String kk) =>
      FFLocalizations.of(context).getVariableText(ruText: ru, kkText: kk);
  String? _normalizedPhone() {
    var digits = _phone.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 10) digits = '7$digits';
    if (digits.length == 11 && digits.startsWith('8')) {
      digits = '7${digits.substring(1)}';
    }
    return RegExp(r'^7\d{10}$').hasMatch(digits) ? '+$digits' : null;
  }

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>?> _signInWithWhatsApp(String phone) async {
    final sent = await backendRequestSmsCode(phone: phone);
    if (!mounted) return null;
    if (sent['success'] != true) {
      final ticket = sent['supportTicket'];
      if (ticket is String && ticket.isNotEmpty) {
        final open = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            content: Text((sent['error'] ?? 'Код не отправлен').toString()),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Закрыть'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Написать в техподдержку'),
              ),
            ],
          ),
        );
        if (open == true && mounted) await showGuestSupport(context, ticket);
        return null;
      }
      return sent;
    }
    while (mounted) {
      final code = await showDialog<String>(
        context: context,
        builder: (_) => const WhatsAppCodeDialog(),
      );
      if (code == null || !mounted) return null;
      final verified = await backendVerifySmsCode(phone: phone, smsCode: code);
      if (!mounted) return null;
      if (verified['success'] == true) {
        final result = await mtaxiBackendCall('createSmsSession', {
          'phone': phone,
          'sessionProof': verified['sessionProof'],
          if (_register && _accepted) 'legalAccepted': true,
          if (_register && _accepted) 'legalVersion': '2026-11-02',
        });
        final token = result['token'];
        final user = result['user'];
        if (result['success'] == true && token is String && user is Map) {
          await saveBackendSession(
            token: token,
            user: Map<String, dynamic>.from(user),
          );
        }
        return result;
      }
      if (verified['code'] != 'SMS_CODE_INVALID') return verified;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Неверный код WhatsApp')));
    }
    return null;
  }

  Future<void> _submit({bool whatsapp = false}) async {
    if (_busy || (!whatsapp && !_formKey.currentState!.validate())) return;
    final phone = _normalizedPhone();
    if (phone == null) {
      setState(() => _error = 'Введите номер телефона в формате +7 и 10 цифр');
      return;
    }
    if (_register && _registrationRole == null) {
      setState(
        () => _error = _tr(
          'Выберите: пассажир или водитель',
          'Жолаушы немесе жүргізуші рөлін таңдаңыз',
        ),
      );
      return;
    }
    if (_register && !_accepted) {
      setState(
        () => _error = _tr(
          'Примите пользовательское соглашение',
          'Пайдаланушы келісімін қабылдаңыз',
        ),
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await authManager.prepareForFreshSignIn();
      final result = whatsapp
          ? await _signInWithWhatsApp(phone)
          : _register
              ? await backendRegisterWithPassword(
                  phone: phone,
                  password: _password.text,
                )
              : await backendPasswordLogin(
                  phone: phone, password: _password.text);
      if (!mounted || result == null) return;
      if (result['success'] != true || result['user'] is! Map) {
        setState(
          () => _error = result['error']?.toString() ??
              _tr('Не удалось войти', 'Кіру мүмкін болмады'),
        );
        return;
      }
      final user = await resetDriverAvailabilityOnEntry(Map<String, dynamic>.from(result['user'] as Map));
      if (!mounted) return;
      final admin = user['role'] == 'admin';
      if (_adminHost && !admin) {
        await authManager.prepareForFreshSignIn();
        if (mounted)
          setState(() => _error = 'Веб-версия доступна только администратору.');
        return;
      }
      final activeUser = activateBackendUser(user);
      AppStateNotifier.instance.updateNotifyOnAuthChange(false);
      AppStateNotifier.instance.update(activeUser);
      FFAppState().phone = phone;
      FFAppState().pendingRegistrationRole =
          _register ? _registrationRole! : '';
      FFAppState().smsKod = 0;
      FFAppState().update(() {});
      TextInput.finishAutofillContext();
      await _routeSignedInUser(
        user: usersRecordFromBackendUser(user),
        signedInAsAdmin: admin,
      );
    } catch (_) {
      if (mounted)
        setState(
          () => _error = _tr(
            'Не удалось связаться с сервером. Попробуйте ещё раз.',
            'Серверге қосылу мүмкін болмады. Қайталап көріңіз.',
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recovery() => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_tr('Восстановление доступа', 'Кіруді қалпына келтіру')),
          content: Text(
            _tr(
              'Обратитесь к администратору MTaxi. После проверки личности он установит новый пароль. Если у вашего старого аккаунта ещё нет пароля, также обратитесь к администратору.',
              'MTaxi әкімшісіне хабарласыңыз. Жеке басыңызды тексергеннен кейін ол жаңа құпиясөз орнатады. Ескі аккаунтыңызда құпиясөз болмаса да, әкімшіге хабарласыңыз.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );

  Future<void> _openRoleOnboardingSheet() async {
    FocusScope.of(context).unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!mounted) {
      return;
    }
    final router = GoRouter.of(context);
    router.clearRedirectLocation();
    router.prepareAuthEvent(true);
    final selectedRole = await showModalBottomSheet<String>(
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      context: context,
      builder: (context) {
        return WebViewAware(
          child: GestureDetector(
            onTap: () {
              FocusScope.of(context).unfocus();
              FocusManager.instance.primaryFocus?.unfocus();
            },
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height,
              child: SetRoleWidget(),
            ),
          ),
        );
      },
    );

    if (!mounted || selectedRole == null) {
      return;
    }
    FFAppState().pendingRegistrationRole = selectedRole;
    FFAppState().update(() {});
    final targetRoute = selectedRole == 'driver'
        ? SetProfileDriverWidget.routeName
        : SetProfileWidget.routeName;
    context.goNamedAuth(
      targetRoute,
      context.mounted,
      ignoreRedirect: true,
      extra: <String, dynamic>{
        kTransitionInfoKey: TransitionInfo(
          hasTransition: true,
          transitionType: PageTransitionType.scale,
          alignment: Alignment.bottomCenter,
        ),
      },
    );
  }

  Future<void> _routeSignedInUser({
    required UsersRecord? user,
    required bool signedInAsAdmin,
  }) async {
    final router = GoRouter.of(context);
    router.clearRedirectLocation();
    router.prepareAuthEvent(true);
    if (signedInAsAdmin) {
      await FFAppState().clearTransientAuthFlowState(notify: false);
      context.goNamedAuth(
        AdminHomeWidget.routeName,
        context.mounted,
        ignoreRedirect: true,
        extra: <String, dynamic>{
          kTransitionInfoKey: TransitionInfo(
            hasTransition: true,
            transitionType: PageTransitionType.scale,
            alignment: Alignment.bottomCenter,
          ),
        },
      );
      return;
    }

    final resolvedUser = user;
    if (resolvedUser != null) {
      currentUserDocument = resolvedUser;
    }
    final hasProfile = hasCompletedPassengerProfile(resolvedUser);
    final needsDriverFlow = needsDriverRegistration(resolvedUser);
    final driverPendingReview = isDriverRegistrationPendingReview(resolvedUser);
    final pendingRole =
        FFAppState().pendingRegistrationRole.trim().toLowerCase();
    if (hasProfile && !needsDriverFlow && pendingRole.isNotEmpty) {
      FFAppState().pendingRegistrationRole = '';
      FFAppState().update(() {});
    }
    if (driverPendingReview) {
      await FFAppState().clearTransientAuthFlowState(notify: false);
      context.goNamedAuth(
        ProfileWidget.routeName,
        context.mounted,
        ignoreRedirect: true,
        extra: <String, dynamic>{
          kTransitionInfoKey: TransitionInfo(
            hasTransition: true,
            transitionType: PageTransitionType.scale,
            alignment: Alignment.bottomCenter,
          ),
        },
      );
      return;
    }

    if (hasProfile && !needsDriverFlow) {
      await FFAppState().clearTransientAuthFlowState(notify: false);
      if (UserModeResolver.canOpenDriverScreens(resolvedUser)) {
        context.goNamedAuth(
          HomeDriverWidget.routeName,
          context.mounted,
          ignoreRedirect: true,
          extra: <String, dynamic>{
            kTransitionInfoKey: TransitionInfo(
              hasTransition: true,
              transitionType: PageTransitionType.scale,
              alignment: Alignment.bottomCenter,
            ),
          },
        );
      } else {
        context.goNamedAuth(
          HomePageWidget.routeName,
          context.mounted,
          ignoreRedirect: true,
          extra: <String, dynamic>{
            kTransitionInfoKey: TransitionInfo(
              hasTransition: true,
              transitionType: PageTransitionType.scale,
              alignment: Alignment.bottomCenter,
            ),
          },
        );
      }
      return;
    }

    if (pendingRole.isEmpty) {
      await _openRoleOnboardingSheet();
      return;
    }

    if (pendingRole == 'driver' || needsDriverFlow) {
      context.goNamedAuth(
        SetProfileDriverWidget.routeName,
        context.mounted,
        ignoreRedirect: true,
        extra: <String, dynamic>{
          kTransitionInfoKey: TransitionInfo(
            hasTransition: true,
            transitionType: PageTransitionType.scale,
            alignment: Alignment.bottomCenter,
          ),
        },
      );
      return;
    }

    if (pendingRole == 'passenger' ||
        needsPassengerRegistration(resolvedUser)) {
      context.goNamedAuth(
        SetProfileWidget.routeName,
        context.mounted,
        ignoreRedirect: true,
        extra: <String, dynamic>{
          kTransitionInfoKey: TransitionInfo(
            hasTransition: true,
            transitionType: PageTransitionType.scale,
            alignment: Alignment.bottomCenter,
          ),
        },
      );
      return;
    }

    if (isDriverRegistrationPendingReview(resolvedUser)) {
      context.goNamedAuth(
        ProfileWidget.routeName,
        context.mounted,
        ignoreRedirect: true,
        extra: <String, dynamic>{
          kTransitionInfoKey: TransitionInfo(
            hasTransition: true,
            transitionType: PageTransitionType.scale,
            alignment: Alignment.bottomCenter,
          ),
        },
      );
      return;
    }

    if (needsRoleSelection(resolvedUser)) {
      await _openRoleOnboardingSheet();
      return;
    }

    await _openRoleOnboardingSheet();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: MTaxiDesign.page(context),
      appBar: AppBar(
        leading: Navigator.of(context).canPop() ? const BackButton() : null,
        title: const MTaxiBrand(compact: true),
        shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: MTaxiCard(
                          color: MTaxiDesign.selected(context),
                          padding: const EdgeInsets.all(8),
                          child: Icon(_useWhatsApp ? Icons.phone_outlined : Icons.lock_outline,
                            size: 22, color: scheme.primary),
                        ),
                      ),
                      const SizedBox(height: 7),
                      if (!_adminHost) ...[
                        Text(
                          _useWhatsApp && !_register
                              ? _tr('ВХОД И ВОССТАНОВЛЕНИЕ', 'КІРУ ЖӘНЕ ҚАЛПЫНА КЕЛТІРУ')
                              : _tr('ПОДКЛЮЧЕНИЕ', 'ҚОСЫЛУ'),
                          style: TextStyle(
                            color: scheme.primary,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: 2),
                      ],
                      Text(
                        _adminHost
                            ? _tr('Вход в админку', 'Әкімшіге кіру')
                            : _register
                                ? _tr('Создать аккаунт', 'Аккаунт құру')
                                : _useWhatsApp
                                    ? _tr('Вход по коду WhatsApp', 'WhatsApp коды арқылы кіру')
                                    : _tr('С возвращением!', 'Қайта қош келдіңіз!'),
                        style: const TextStyle(
                          fontSize: 29,
                          fontWeight: FontWeight.w700,
                          height: 1.18,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _adminHost
                            ? _tr(
                                'Управляйте заказами, водителями и платежами.',
                                'Тапсырыстарды, жүргізушілерді және төлемдерді басқарыңыз.',
                              )
                            : _useWhatsApp
                                ? _tr(
                                    'Введите номер, чтобы получить код в WhatsApp.',
                                    'WhatsApp арқылы код алу үшін нөмірді енгізіңіз.')
                                : _register
                                    ? _tr(
                                        'Укажите номер телефона и придумайте пароль.',
                                        'Телефон нөмірін көрсетіп, құпиясөз жасаңыз.',
                                      )
                                    : _tr(
                                        'Такси рядом. Войдите, чтобы заказать поездку.',
                                        'Такси жақын жерде. Сапарға тапсырыс беру үшін кіріңіз.',
                                      ),
                      ),
                      const SizedBox(height: 14),
                      if (_register) ...[
                        Text(
                          _tr(
                            'Как будете пользоваться?',
                            'Қалай пайдаланасыз?',
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              key: const ValueKey(
                                'registration-role-passenger',
                              ),
                              avatar: const Icon(
                                Icons.person_outline,
                                size: 20,
                              ),
                              label: Text(_tr('Пассажир', 'Жолаушы')),
                              selected: _registrationRole == 'passenger',
                              selectedColor: MTaxiDesign.gold,
                              onSelected: _busy
                                  ? null
                                  : (_) => setState(() {
                                        _registrationRole = 'passenger';
                                        _error = '';
                                      }),
                            ),
                            ChoiceChip(
                              key: const ValueKey('registration-role-driver'),
                              avatar: const Icon(
                                Icons.local_taxi_outlined,
                                size: 20,
                              ),
                              label: Text(_tr('Водитель', 'Жүргізуші')),
                              selected: _registrationRole == 'driver',
                              selectedColor: MTaxiDesign.gold,
                              onSelected: _busy
                                  ? null
                                  : (_) => setState(() {
                                        _registrationRole = 'driver';
                                        _error = '';
                                      }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                      ],
                      TextFormField(
                        key: const ValueKey('login-phone'),
                        controller: _phone,
                        inputFormatters: const [KazakhstanPhoneFormatter()],
                        enabled: !_busy,
                        keyboardType: TextInputType.phone,
                        autofillHints: const [AutofillHints.telephoneNumber],
                        decoration: InputDecoration(
                          labelText: _tr('Номер телефона', 'Телефон нөмірі'),
                          hintText: '+7 7XX XXX XX XX',
                          border: null,
                        ),
                        validator: (_) => _normalizedPhone() == null
                            ? _tr(
                                'Введите номер +7 и 10 цифр',
                                '+7 және 10 цифрды енгізіңіз',
                              )
                            : null,
                      ),
                      const SizedBox(height: 16),
                      if (!_useWhatsApp)
                        TextFormField(
                          key: const ValueKey('login-password'),
                          controller: _password,
                          enabled: !_busy,
                          obscureText: _obscure,
                          autocorrect: false,
                          enableSuggestions: false,
                          maxLength: 128,
                          autofillHints: [
                            _register
                                ? AutofillHints.newPassword
                                : AutofillHints.password,
                          ],
                          textInputAction: _register
                              ? TextInputAction.next
                              : TextInputAction.done,
                          onFieldSubmitted: (_) {
                            if (!_register) _submit();
                          },
                          decoration: InputDecoration(
                            labelText: _tr('Пароль', 'Құпиясөз'),
                            counterText: '',
                            helperText: _register
                                ? _tr('От 8 до 128 символов', '8–128 таңба')
                                : null,
                            border: null,
                            suffixIcon: IconButton(
                              tooltip: _tr(
                                'Показать или скрыть пароль',
                                'Құпиясөзді көрсету немесе жасыру',
                              ),
                              onPressed: () =>
                                  setState(() => _obscure = !_obscure),
                              icon: Icon(
                                _obscure
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty)
                              return _tr(
                                'Введите пароль',
                                'Құпиясөзді енгізіңіз',
                              );
                            if (_register && value.trim().length < 8)
                              return _tr(
                                  'Минимум 8 символов', 'Кемінде 8 таңба');
                            return null;
                          },
                        ),
                      if (_register) ...[
                        const SizedBox(height: 12),
                        if (!_useWhatsApp)
                          TextFormField(
                            key: const ValueKey('login-repeat-password'),
                            controller: _repeat,
                            enabled: !_busy,
                            obscureText: _obscure,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: InputDecoration(
                              labelText: _tr(
                                'Повторите пароль',
                                'Құпиясөзді қайталаңыз',
                              ),
                              border: null,
                            ),
                            validator: (value) => value != _password.text
                                ? _tr(
                                    'Пароли не совпадают',
                                    'Құпиясөздер сәйкес емес',
                                  )
                                : null,
                          ),
                        CheckboxListTile(
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                          value: _accepted,
                          onChanged: _busy
                              ? null
                              : (value) =>
                                  setState(() => _accepted = value ?? false),
                          title: Text(
                            _tr(
                              'Принимаю соглашение и оферту, даю согласие на обработку данных и ознакомлен с политикой конфиденциальности',
                              'Келісім мен офертаны қабылдаймын, деректерді өңдеуге келісемін және құпиялық саясатымен таныстым',
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              context.pushNamed(PolitikaWidget.routeName),
                          child: Text(
                            _tr(
                              'Документы и условия MTaxi',
                              'MTaxi құжаттары мен шарттары',
                            ),
                          ),
                        ),
                      ],
                      if (_error.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              _error,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        ),
                      if (!_adminHost && !_preferWhatsApp)
                        OutlinedButton(
                          onPressed:
                              _busy ? null : () => _submit(whatsapp: true),
                          child: const Text('Получить код в WhatsApp'),
                        ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                        ),
                        onPressed: _busy
                            ? null
                            : () => _submit(whatsapp: _useWhatsApp),
                        child: _busy
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                _useWhatsApp
                                    ? _tr('Получить код в WhatsApp',
                                        'WhatsApp арқылы код алу')
                                    : _register
                                        ? _tr('Зарегистрироваться', 'Тіркелу')
                                        : _tr('Войти', 'Кіру'),
                              ),
                      ),
                      if (_preferWhatsApp && !_adminHost) ...[
                        const SizedBox(height: 6),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: scheme.surface,
                          ),
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                    _passwordSelected = !_passwordSelected;
                                    _error = '';
                                  }),
                          child: Text(_useWhatsApp
                              ? _tr('Войти с паролем', 'Құпиясөзбен кіру')
                              : _tr('Войти по коду WhatsApp',
                                  'WhatsApp коды арқылы кіру')),
                        ),
                      ],
                      if (!_register && !_useWhatsApp)
                        TextButton(
                          onPressed: _busy ? null : _recovery,
                          child: Text(
                            _tr('Забыли пароль?', 'Құпиясөзді ұмыттыңыз ба?'),
                          ),
                        ),
                      if (!_adminHost)
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                    _register = !_register;
                                    _registrationRole = null;
                                    _error = '';
                                    _password.clear();
                                    _repeat.clear();
                                    final phone = _phone.value;
                                    _formKey.currentState?.reset();
                                    _phone.value = phone;
                                  }),
                          child: Text(
                            _register
                                ? _tr(
                                    'Уже есть аккаунт? Войти',
                                    'Аккаунтыңыз бар ма? Кіру',
                                  )
                                : _tr('Создать аккаунт', 'Аккаунт құру'),
                          ),
                        ),
                      const SizedBox(height: 16),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => setAppLanguage(context, 'ru'),
                            child: const Text('RU'),
                          ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => setAppLanguage(context, 'kk'),
                            child: const Text('ҚАЗ'),
                          ),
                          TextButton(
                            onPressed: _busy ? null : _recovery,
                            child: Text(
                              _tr('Нужна помощь?', 'Көмек керек пе?'),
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
      ),
    );
  }
}
