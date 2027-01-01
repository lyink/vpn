import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config.dart';
import '../core/format.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../data/google_auth.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/settings.dart';
import '../widgets/beads.dart';
import '../widgets/common.dart';

enum _Mode { login, register, code, forgot }

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});
  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  _Mode _mode = _Mode.login, _before = _Mode.login;
  bool _byPhone = true, _agreed = false, _busy = false;

  /// Field errors appear only after a failed attempt.
  bool _checked = false;
  String _sentTo = '';
  Timer? _timer;
  int _wait = 0;

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in [_name, _phone, _email, _password, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  void _go(_Mode mode) => setState(() {
        _mode = mode;
        _checked = false;
      });

  Future<void> _run(Future<void> Function(Repository api) work) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      await work(ref.read(repositoryProvider));
    } on ApiException catch (e) {
      if (mounted) say(context, e.message ?? context.s.genericError);
    } catch (_) {
      if (mounted) say(context, context.s.noInternet);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _enter(Account account) {
    if (mounted) ref.read(accountProvider.notifier).set(account);
  }

  void _startWait() {
    _timer?.cancel();
    setState(() => _wait = 45);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_wait <= 1) t.cancel();
      if (mounted) setState(() => _wait--);
    });
  }

  Future<void> _sendCode() => _run((api) async {
        final register = _mode == _Mode.register || _before == _Mode.register;
        await api.requestOtp(_sentTo,
            name: register ? _name.text.trim() : null, email: register ? _email.text.trim() : null);
        if (!mounted) return;
        _startWait();
        _code.clear();
        if (_mode != _Mode.code) _before = _mode;
        _go(_Mode.code);
      });

  Future<void> _google() => _run((api) async {
        final String? token;
        try {
          token = await ref.read(googleAuthProvider).idToken();
        } on GoogleAuthError {
          if (mounted) say(context, context.s.googleFailed);
          return;
        }
        if (token == null) return; // The picker was closed
        _enter(await api.loginGoogle(token));
      });

  void _submit() {
    setState(() => _checked = true);
    final phone = normalisePhone(_phone.text);
    switch (_mode) {
      case _Mode.login when _byPhone:
        if (phone == null) return;
        _sentTo = phone;
        _before = _Mode.login;
        _sendCode();
      case _Mode.login:
        if (!validEmail(_email.text) || _password.text.isEmpty) return;
        _run((api) async => _enter(await api.loginEmail(_email.text.trim(), _password.text)));
      case _Mode.register:
        if (_name.text.trim().isEmpty || phone == null || !validEmail(_email.text) || !_agreed) return;
        _sentTo = phone;
        _sendCode();
      case _Mode.code:
        if (_code.text.length != 6) return;
        _run((api) async => _enter(await api.verifyOtp(_sentTo, _code.text)));
      case _Mode.forgot:
        if (!validEmail(_email.text)) return;
        _run((api) async {
          await api.requestReset(_email.text.trim());
          if (!mounted) return;
          say(context, context.s.resetSent);
          _go(_Mode.login);
        });
    }
  }

  void _back() => _go(_mode == _Mode.code ? _before : _Mode.login);

  @override
  Widget build(BuildContext context) {
    final s = context.s, c = context.c;
    final login = _mode == _Mode.login, register = _mode == _Mode.register;
    final (title, sub, action) = switch (_mode) {
      _Mode.login => (s.welcomeBack, s.welcomeSub, s.continueText),
      _Mode.register => (s.createTitle, s.createSub, s.createAccount),
      _Mode.code => (s.codeTitle, s.codeSub(_sentTo), s.verify),
      _Mode.forgot => (s.resetTitle, s.resetSub, s.sendLink),
    };
    return PopScope(
      canPop: login,
      onPopInvokedWithResult: (did, _) {
        if (!did) _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SizedBox(
                      height: 48,
                      child: login
                          ? const ShieldMark(width: 33)
                          : IconButton(
                              onPressed: _back, tooltip: s.back, icon: const Icon(Icons.arrow_back_rounded)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(title, style: T.title()),
                  const SizedBox(height: 8),
                  Text(sub, style: T.body(c.soft)),
                  const SizedBox(height: 24),
                  if (login) ...[
                    Segmented<bool>(
                      items: {true: s.phone, false: s.email},
                      value: _byPhone,
                      onChanged: (v) => setState(() {
                        _byPhone = v;
                        _checked = false;
                      }),
                    ),
                    const SizedBox(height: 18),
                  ],
                  if (register)
                    _field(s.fullName, _name,
                        hint: 'Asha Mushi',
                        hints: const [AutofillHints.name],
                        error: _name.text.trim().isEmpty ? s.badName : null),
                  if (register || (login && _byPhone))
                    _field(
                      s.phoneNumber,
                      _phone,
                      hint: '712 345 678',
                      type: TextInputType.phone,
                      hints: const [AutofillHints.telephoneNumber],
                      error: normalisePhone(_phone.text) == null ? s.badPhone : null,
                      prefix: const Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 10, 0),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Flag('tz', size: 24),
                          SizedBox(width: 10),
                          Text('+255', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        ]),
                      ),
                    ),
                  if (register || _mode == _Mode.forgot || (login && !_byPhone))
                    _field(s.emailAddress, _email,
                        hint: 'asha@example.com',
                        type: TextInputType.emailAddress,
                        hints: const [AutofillHints.email],
                        error: validEmail(_email.text) ? null : s.badEmail),
                  if (login && !_byPhone) ...[
                    _field(s.password, _password,
                        secret: true,
                        hints: const [AutofillHints.password],
                        error: _password.text.isEmpty ? s.badPassword : null),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: NgaoTextButton(s.forgot, onTap: () => _go(_Mode.forgot)),
                    ),
                  ],
                  if (register) ...[
                    CheckboxListTile(
                      value: _agreed,
                      onChanged: (v) => setState(() => _agreed = v ?? false),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      activeColor: NgaoColors.emerald,
                      checkColor: NgaoColors.navy,
                      title: Text(s.agree, style: T.small(c.soft)),
                    ),
                    if (_checked && !_agreed) Text(s.mustAgree, style: T.small(c.errorText)),
                  ],
                  if (_mode == _Mode.code) ...[
                    _CodeField(controller: _code, onChanged: () => setState(() {}), onDone: _submit),
                    if (_checked && _code.text.length != 6)
                      Padding(
                          padding: const EdgeInsets.only(top: 8), child: Text(s.badCode, style: T.small(c.errorText))),
                    if (AppConfig.demo)
                      Padding(padding: const EdgeInsets.only(top: 12), child: Text(s.demoCode, style: T.small(c.soft))),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _wait > 0
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Text(s.resendIn('0:${two(_wait)}'), style: T.small(c.soft)))
                          : NgaoTextButton(s.resend, onTap: _sendCode),
                    ),
                  ],
                  const SizedBox(height: 10),
                  NgaoButton(action, onTap: _submit, busy: _busy),
                  if (login) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Row(children: [
                        Expanded(child: Divider(color: c.line)),
                        Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Text(s.or, style: T.small(c.soft))),
                        Expanded(child: Divider(color: c.line)),
                      ]),
                    ),
                    // Google is live when the build has a web client ID. Apple needs
                    // its own SDK, so it shows in the demo only.
                    if (AppConfig.demo || AppConfig.googleSignIn) ...[
                      NgaoOutlineButton(s.google, onTap: AppConfig.demo ? _demoSignIn : _google),
                      const SizedBox(height: 10),
                    ],
                    if (AppConfig.demo) ...[
                      NgaoOutlineButton(s.apple, onTap: _demoSignIn),
                      const SizedBox(height: 10),
                    ],
                    NgaoTextButton(s.guest, onTap: () => _run((api) async => _enter(await api.guest()))),
                  ],
                  if (login || register)
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(login ? s.newHere : s.haveAccount, style: T.small(c.soft)),
                        NgaoTextButton(login ? s.createAccount : s.signIn,
                            onTap: () => _go(login ? _Mode.register : _Mode.login)),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _demoSignIn() => _run((api) async => _enter(await api.me()));

  Widget _field(
    String label,
    TextEditingController controller, {
    String? hint,
    String? error,
    TextInputType? type,
    List<String>? hints,
    Widget? prefix,
    bool secret = false,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ExcludeSemantics(child: Text(label, style: T.small().copyWith(fontWeight: FontWeight.w600))),
          const SizedBox(height: 7),
          Semantics(
            label: label,
            child: TextField(
              controller: controller,
              keyboardType: type,
              autofillHints: hints,
              obscureText: secret,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              onChanged: (_) {
                if (_checked) setState(() {});
              },
              decoration: InputDecoration(
                hintText: hint,
                errorText: _checked ? error : null,
                prefixIcon: prefix,
                prefixIconConstraints: const BoxConstraints(minHeight: 48),
              ),
            ),
          ),
        ]),
      );
}

/// Six boxes drawn under one real text field, so SMS autofill and screen
/// readers work.
class _CodeField extends StatelessWidget {
  const _CodeField({required this.controller, required this.onChanged, required this.onDone});
  final TextEditingController controller;
  final VoidCallback onChanged, onDone;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final text = controller.text;
    return Stack(children: [
      ExcludeSemantics(
        child: Row(children: [
          for (var i = 0; i < 6; i++)
            Expanded(
              child: Container(
                height: 62,
                margin: EdgeInsets.only(left: i == 0 ? 0 : 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: i == text.length ? NgaoColors.emerald : c.line, width: 2),
                ),
                child: Text(i < text.length ? text[i] : '', style: T.number(25)),
              ),
            ),
        ]),
      ),
      Positioned.fill(
        child: Semantics(
          label: context.s.codeLabel,
          child: TextField(
            controller: controller,
            autofocus: true,
            showCursor: false,
            enableInteractiveSelection: false,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            style: const TextStyle(color: Colors.transparent),
            decoration: const InputDecoration(
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
            onChanged: (v) {
              onChanged();
              if (v.length == 6) onDone();
            },
          ),
        ),
      ),
    ]);
  }
}
