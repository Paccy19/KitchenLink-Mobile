import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import '../client_theme.dart';
import '../customer_session.dart';

/// The website's PasswordSignIn and NeighbourJoinPage for the customer
/// sign-in popup: a username (or phone) and password, the two ways back in
/// (a code to the phone, or the recovery code when the phone is lost), and a
/// My Neighbour account (name, username, password, services; no phone).
/// The server decides everything; these forms only send what was typed.
///
/// [onDone] gets `true` once signed in, or `'neighbour'` after a new My
/// Neighbour account (it opens My Neighbour next).
class PasswordSignInPanel extends StatefulWidget {
  const PasswordSignInPanel({super.key, required this.initialMode, required this.onDone, required this.onUseCode});

  /// 'password' or 'join'.
  final String initialMode;
  final ValueChanged<Object> onDone;
  final VoidCallback onUseCode;

  @override
  State<PasswordSignInPanel> createState() => _PasswordSignInPanelState();
}

class _PasswordSignInPanelState extends State<PasswordSignInPanel> {
  late String _mode = widget.initialMode; // password | forgot | join
  String _way = 'phone'; // phone | recovery (forgot)
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  final _recovery = TextEditingController();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _services = TextEditingController();
  bool _codeSent = false;
  String _devOtp = '';
  bool _busy = false;
  String _error = '';
  String _recoveryCode = '';
  Object _afterCode = true;

  @override
  void dispose() {
    for (final c in [_identifier, _password, _code, _recovery, _name, _username, _services]) {
      c.dispose();
    }
    super.dispose();
  }

  void _setMode(String mode) => setState(() {
        _mode = mode;
        _error = '';
        _codeSent = false;
        _code.clear();
        _password.clear();
      });

  Future<void> _run(Future<void> Function(CustomerSession session) action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await action(context.read<CustomerSession>());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Something went wrong. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Signed in: show a new recovery code first when the server gave one.
  void _signedIn(String recoveryCode, {Object result = true}) {
    if (!mounted) return;
    if (recoveryCode.isNotEmpty) {
      setState(() {
        _recoveryCode = recoveryCode;
        _afterCode = result;
      });
    } else {
      widget.onDone(result);
    }
  }

  void _submit() {
    switch (_mode) {
      case 'password':
        _run((s) async => _signedIn(await s.passwordLogin(_identifier.text, _password.text)));
      case 'join':
        _run((s) async => _signedIn(
              await s.registerNeighbour(fullName: _name.text, newUsername: _username.text, password: _password.text, services: _services.text),
              result: 'neighbour',
            ));
      default:
        if (_way == 'recovery') {
          _run((s) async => _signedIn(await s.recoverAccount(_identifier.text, _recovery.text, _password.text)));
        } else if (!_codeSent) {
          _run((s) async {
            final sent = await s.sendPasswordResetCode(_identifier.text);
            if (mounted) {
              setState(() {
                _codeSent = true;
                _devOtp = sent.devOtp;
              });
            }
          });
        } else {
          _run((s) async => _signedIn(await s.resetPassword(_identifier.text, _code.text, _password.text)));
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_recoveryCode.isNotEmpty) {
      return RecoveryCodeNotice(
        code: _recoveryCode,
        doneLabel: _afterCode == 'neighbour' ? 'Open My Neighbour' : 'I saved it, continue',
        onDone: () => widget.onDone(_afterCode),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: switch (_mode) {
      'join' => _join(),
      'forgot' => _forgot(),
      _ => _passwordForm(),
    });
  }

  List<Widget> _passwordForm() => [
        _title('Sign in with your password'),
        const SizedBox(height: 20),
        if (_error.isNotEmpty) _errorBox(_error),
        _label('Username or phone number'),
        _field(_identifier, hint: 'e.g. jean_plumber or 078…', maxLength: 40, autofill: const [AutofillHints.username], autofocus: true),
        const SizedBox(height: 14),
        _label('Password'),
        PasswordInput(controller: _password, onSubmit: _submit),
        const SizedBox(height: 16),
        _button(_busy ? 'Please wait…' : 'Sign in'),
        const SizedBox(height: 8),
        _link('Forgot your password or lost your phone?', () => _setMode('forgot')),
        _link('Sign in with a code instead', widget.onUseCode),
      ];

  List<Widget> _forgot() => [
        _title('Get back into your account'),
        const SizedBox(height: 16),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'phone', label: Text('I have my phone')),
            ButtonSegment(value: 'recovery', label: Text('I lost my phone')),
          ],
          selected: {_way},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() {
            _way = v.first;
            _codeSent = false;
            _code.clear();
            _error = '';
          }),
        ),
        const SizedBox(height: 16),
        if (_way == 'phone') ...[
          _label('Phone number or email of your account'),
          _field(_identifier, hint: '078… or you@example.com', maxLength: 80, enabled: !_codeSent, keyboard: TextInputType.emailAddress),
          if (_codeSent) ...[
            const SizedBox(height: 14),
            _label('Code'),
            _field(_code, hint: '••••••', maxLength: 6, keyboard: TextInputType.number, digits: true, autofocus: true, autofill: const [AutofillHints.oneTimeCode]),
            if (_devOtp.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Expanded(child: Text('${tr('Development code:')} $_devOtp', style: kText(12, color: K.amber800))),
                  TextButton(onPressed: () => setState(() => _code.text = _devOtp), child: const Text('Insert code')),
                ]),
              ),
            const SizedBox(height: 14),
            _label('New password'),
            PasswordInput(controller: _password, newPassword: true, onSubmit: _submit),
            _hint('At least 8 characters, with letters and a number.'),
          ],
        ] else ...[
          Text('Use the recovery code you saved when you set your password. You keep all your data, and you can add your new phone in your profile.', style: kText(12, color: K.stone500, height: 1.4)),
          const SizedBox(height: 12),
          _label('Username or old phone number'),
          _field(_identifier, hint: '', maxLength: 40),
          const SizedBox(height: 14),
          _label('Recovery code'),
          _field(_recovery, hint: 'XXXX-XXXX-XXXX-XXXX', maxLength: 19, recovery: true),
          const SizedBox(height: 14),
          _label('New password'),
          PasswordInput(controller: _password, newPassword: true, onSubmit: _submit),
          _hint('At least 8 characters, with letters and a number.'),
        ],
        const SizedBox(height: 16),
        if (_error.isNotEmpty) _errorBox(_error),
        _button(_busy ? 'Please wait…' : _way == 'phone' && !_codeSent ? 'Send me a code' : 'Set the new password'),
        const SizedBox(height: 8),
        _link('Back to sign-in', () => _setMode('password')),
      ];

  List<Widget> _join() => [
        _title('Create a My Neighbour account'),
        const SizedBox(height: 4),
        Text('Talk to people near you, offer your services and find help. You can still order food and use every service.', style: kText(12, color: K.stone500, height: 1.4)),
        const SizedBox(height: 20),
        if (_error.isNotEmpty) _errorBox(_error),
        _label('Your name'),
        _field(_name, hint: 'e.g. Jean Habimana', maxLength: 80, autofill: const [AutofillHints.name], autofocus: true, words: true),
        const SizedBox(height: 14),
        _label('Username'),
        _field(_username, hint: 'jean_plumber', maxLength: 20, username: true, autofill: const [AutofillHints.newUsername]),
        _hint('You sign in with it. 3 to 20 letters, numbers, _ or dots.'),
        const SizedBox(height: 14),
        _label('Password'),
        PasswordInput(controller: _password, newPassword: true),
        _hint('At least 8 characters, with letters and a number.'),
        const SizedBox(height: 14),
        _label('What service can you offer? (optional)'),
        _field(_services, hint: 'e.g. Plumbing, Electrician', maxLength: 220),
        _hint('Anything people may need. Separate several with commas (up to 5).'),
        const SizedBox(height: 16),
        _button(_busy ? 'Please wait…' : 'Create my account'),
        const SizedBox(height: 8),
        _link('Already have an account? Sign in', widget.onUseCode),
      ];

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(right: 32),
        child: Text(text, style: kText(22, weight: FontWeight.w900, color: K.gray900, spacing: -0.5, height: 1.3)),
      );

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(text.toUpperCase(), style: kText(12, weight: FontWeight.w700, color: K.stone500)),
      );

  Widget _hint(String text) => Padding(padding: const EdgeInsets.only(top: 4), child: Text(text, style: kText(11, color: K.stone400, height: 1.4)));

  Widget _errorBox(String text) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: K.red50, borderRadius: BorderRadius.circular(12)),
        child: Text(text, style: kText(12, weight: FontWeight.w600, color: K.rose600)),
      );

  Widget _field(
    TextEditingController controller, {
    required String hint,
    required int maxLength,
    bool autofocus = false,
    bool enabled = true,
    bool digits = false,
    bool username = false,
    bool recovery = false,
    bool words = false,
    TextInputType keyboard = TextInputType.text,
    Iterable<String>? autofill,
  }) =>
      TextField(
        controller: controller,
        autofocus: autofocus,
        enabled: enabled,
        keyboardType: keyboard,
        autofillHints: autofill,
        autocorrect: false,
        textCapitalization: words ? TextCapitalization.words : recovery ? TextCapitalization.characters : TextCapitalization.none,
        inputFormatters: [
          LengthLimitingTextInputFormatter(maxLength),
          if (digits) FilteringTextInputFormatter.digitsOnly,
          if (username)
            TextInputFormatter.withFunction((oldValue, newValue) {
              final text = newValue.text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_.]'), '');
              return text == newValue.text ? newValue : TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
            }),
          if (recovery)
            TextInputFormatter.withFunction((oldValue, newValue) {
              final text = newValue.text.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9-]'), '');
              return text == newValue.text ? newValue : TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
            }),
        ],
        style: kText(14, weight: FontWeight.w600, color: K.gray900),
        decoration: marketInputDecoration(hint, prefix: username ? '@' : null),
      );

  Widget _button(String label) => SizedBox(
        height: 50,
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: K.buttonGradient, borderRadius: BorderRadius.circular(12)),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _busy ? null : _submit,
              child: Center(child: Text(label, style: kText(14, weight: FontWeight.w800, color: Colors.white))),
            ),
          ),
        ),
      );

  Widget _link(String label, VoidCallback onTap) => TextButton(
        onPressed: onTap,
        child: Text(label, textAlign: TextAlign.center, style: kText(12, weight: FontWeight.w700, color: K.brown700).copyWith(decoration: TextDecoration.underline)),
      );
}

/// The sign-in popup's field look.
InputDecoration marketInputDecoration(String hint, {String? prefix, Widget? suffix}) {
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: color, width: width));
  return InputDecoration(
    hintText: hint.isEmpty ? null : trn(hint),
    hintStyle: kText(14, weight: FontWeight.w600, color: K.stone400),
    prefixText: prefix,
    suffixIcon: suffix,
    isDense: true,
    filled: true,
    fillColor: K.surface,
    counterText: '',
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    enabledBorder: border(K.stone200),
    disabledBorder: border(K.stone100),
    focusedBorder: border(K.brown700, 1.5),
  );
}

/// A password field with a show/hide button (the website's PasswordField).
class PasswordInput extends StatefulWidget {
  const PasswordInput({super.key, required this.controller, this.newPassword = false, this.onSubmit});
  final TextEditingController controller;
  final bool newPassword;
  final VoidCallback? onSubmit;

  @override
  State<PasswordInput> createState() => _PasswordInputState();
}

class _PasswordInputState extends State<PasswordInput> {
  bool _show = false;

  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        obscureText: !_show,
        autocorrect: false,
        enableSuggestions: false,
        autofillHints: [widget.newPassword ? AutofillHints.newPassword : AutofillHints.password],
        inputFormatters: [LengthLimitingTextInputFormatter(72)],
        textInputAction: widget.onSubmit == null ? TextInputAction.next : TextInputAction.done,
        onSubmitted: widget.onSubmit == null ? null : (_) => widget.onSubmit!(),
        style: kText(14, weight: FontWeight.w600, color: K.gray900),
        decoration: marketInputDecoration(
          '',
          suffix: IconButton(
            tooltip: tr(_show ? 'Hide password' : 'Show password'),
            icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20, color: K.stone500),
            onPressed: () => setState(() => _show = !_show),
          ),
        ),
      );
}

/// The recovery code, shown once: copy it or write it down.
class RecoveryCodeNotice extends StatefulWidget {
  const RecoveryCodeNotice({super.key, required this.code, required this.onDone, this.doneLabel = 'I saved it, continue'});
  final String code;
  final VoidCallback onDone;
  final String doneLabel;

  @override
  State<RecoveryCodeNotice> createState() => _RecoveryCodeNoticeState();
}

class _RecoveryCodeNoticeState extends State<RecoveryCodeNotice> {
  bool _copied = false;
  bool _saved = false;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(Icons.key_rounded, color: K.brown600),
          const SizedBox(width: 8),
          Expanded(child: Text('Your recovery code', style: kText(18, weight: FontWeight.w900, color: K.gray900))),
        ]),
        const SizedBox(height: 10),
        Text('If you lose your phone and forget your password, this code gets you back into your account with all your data. It is shown only now.',
            style: kText(13, color: K.stone600, height: 1.45)),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(color: K.brown50, border: Border.all(color: K.brown200), borderRadius: BorderRadius.circular(16)),
          child: SelectableText(widget.code, textAlign: TextAlign.center, style: TextStyle(fontFamily: 'monospace', fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 1.5, color: K.gray900)),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: widget.code));
            if (mounted) setState(() => _copied = true);
          },
          icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded, size: 18),
          label: Text(_copied ? 'Copied' : 'Copy the code'),
        ),
        CheckboxListTile(
          value: _saved,
          onChanged: (v) => setState(() => _saved = v ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          title: Text('I wrote it down or saved it somewhere safe. Nobody from KitchenLink will ever ask for it.', style: kText(13, color: K.stone700, height: 1.4)),
        ),
        const SizedBox(height: 6),
        FilledButton(onPressed: _saved ? widget.onDone : null, child: Text(widget.doneLabel)),
      ]);
}

/// Profile: "Username and password" (the website's LoginSettingsCard). Sign
/// in with a username (or the phone) and a password as well as a code; the
/// recovery code gets the account back if the phone is lost.
class LoginSettingsPanel extends StatefulWidget {
  const LoginSettingsPanel({super.key});

  @override
  State<LoginSettingsPanel> createState() => _LoginSettingsPanelState();
}

class _LoginSettingsPanelState extends State<LoginSettingsPanel> {
  String _step = ''; // '' | edit | code
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _current = TextEditingController();
  bool _busy = false;
  bool _saved = false;
  String _error = '';
  String _code = '';

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _current.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(CustomerSession session) action) async {
    setState(() {
      _busy = true;
      _error = '';
      _saved = false;
    });
    try {
      await action(context.read<CustomerSession>());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save(CustomerSession session) => _run((s) async {
        final body = <String, dynamic>{};
        if (_username.text.trim() != s.username) body['username'] = _username.text.trim();
        if (_password.text.isNotEmpty) {
          body['password'] = _password.text;
          if (s.hasPassword) body['current_password'] = _current.text;
        }
        if (body.isEmpty) {
          setState(() => _step = '');
          return;
        }
        final code = await s.updateLogin(body);
        _password.clear();
        _current.clear();
        if (mounted) {
          setState(() {
            _saved = true;
            _step = '';
            _code = code;
          });
        }
      });

  void _newCode() => _run((s) async {
        final code = await s.newRecoveryCode(_current.text);
        _current.clear();
        if (mounted) {
          setState(() {
            _step = '';
            _code = code;
          });
        }
      });

  @override
  Widget build(BuildContext context) {
    final session = context.watch<CustomerSession>();
    Widget box(Widget child) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: K.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: K.stone200.withValues(alpha: 0.6))),
          child: child,
        );
    if (_code.isNotEmpty) {
      return box(RecoveryCodeNotice(code: _code, doneLabel: 'Done', onDone: () => setState(() => _code = '')));
    }
    final error = _error.isEmpty
        ? const SizedBox.shrink()
        : Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: kText(12, weight: FontWeight.w600, color: K.rose600)));
    return box(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(Icons.key_rounded, size: 20, color: K.brown600),
        const SizedBox(width: 8),
        Expanded(child: Text('Username and password', style: kText(15, weight: FontWeight.w900))),
      ]),
      const SizedBox(height: 4),
      Text(
        session.hasPassword
            ? '${tr('You can sign in with')} ${session.username.isNotEmpty ? '@${session.username}' : tr('your phone')} ${tr('and your password, or with a code.')}'
            : 'Add a username and password to sign in without a code, and get a recovery code in case you lose your phone.',
        style: kText(12, color: K.stone600, height: 1.4),
      ),
      if (_saved) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Saved.', style: kText(12, weight: FontWeight.w600, color: K.forest700))),
      if (_step == 'edit') ...[
        const SizedBox(height: 12),
        TextField(
          controller: _username,
          autocorrect: false,
          inputFormatters: [
            LengthLimitingTextInputFormatter(20),
            TextInputFormatter.withFunction((oldValue, newValue) {
              final text = newValue.text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_.]'), '');
              return text == newValue.text ? newValue : TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
            }),
          ],
          decoration: marketInputDecoration('your_name', prefix: '@').copyWith(labelText: tr('Username')),
        ),
        if (session.hasPassword) ...[
          const SizedBox(height: 10),
          Text('Current password', style: kText(12, weight: FontWeight.w700, color: K.stone600)),
          const SizedBox(height: 4),
          PasswordInput(controller: _current),
        ],
        const SizedBox(height: 10),
        Text(session.hasPassword ? 'New password (optional)' : 'Password', style: kText(12, weight: FontWeight.w700, color: K.stone600)),
        const SizedBox(height: 4),
        PasswordInput(controller: _password, newPassword: true),
        Padding(padding: const EdgeInsets.only(top: 4), child: Text('At least 8 characters, with letters and a number.', style: kText(11, color: K.stone500))),
        error,
        const SizedBox(height: 10),
        Row(children: [
          FilledButton(onPressed: _busy ? null : () => _save(session), child: Text(_busy ? 'Saving…' : 'Save')),
          const SizedBox(width: 8),
          TextButton(onPressed: () => setState(() {
            _step = '';
            _error = '';
          }), child: const Text('Cancel')),
        ]),
      ] else if (_step == 'code') ...[
        const SizedBox(height: 12),
        Text('A new recovery code replaces the old one, which stops working.', style: kText(12, color: K.stone600)),
        const SizedBox(height: 8),
        Text('Your password', style: kText(12, weight: FontWeight.w700, color: K.stone600)),
        const SizedBox(height: 4),
        PasswordInput(controller: _current, onSubmit: _newCode),
        error,
        const SizedBox(height: 10),
        Row(children: [
          FilledButton(onPressed: _busy ? null : _newCode, child: Text(_busy ? 'Please wait…' : 'Show a new code')),
          const SizedBox(width: 8),
          TextButton(onPressed: () => setState(() {
            _step = '';
            _error = '';
          }), child: const Text('Cancel')),
        ]),
      ] else ...[
        error,
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(
            onPressed: () => setState(() {
              _step = 'edit';
              _saved = false;
              _username.text = session.username;
            }),
            child: Text(session.hasPassword ? 'Change username or password' : 'Add a username and password'),
          ),
          if (session.hasPassword)
            OutlinedButton(onPressed: () => setState(() {
              _step = 'code';
              _saved = false;
            }), child: const Text('New recovery code')),
        ]),
      ],
    ]));
  }
}
