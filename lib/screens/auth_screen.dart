import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../api.dart';
import '../settings.dart';

class AuthScreen extends StatefulWidget {
  final VoidCallback onLoggedIn;
  const AuthScreen({super.key, required this.onLoggedIn});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _registerMode = false;
  bool _remember = true;
  bool _busy = false;
  String? _error;
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _showPassword = false;

  @override
  void dispose() {
    _username.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final user = _username.text.trim();
    final password = _password.text;
    setState(() => _error = null);
    if (user.isEmpty) {
      setState(() => _error = 'Kullanıcı adı gerekli.');
      return;
    }
    if (_registerMode && _email.text.trim().isEmpty) {
      setState(() => _error = 'E-posta gerekli.');
      return;
    }
    if (password.length < 8) {
      setState(() => _error = 'Parola en az 8 karakter olmalı.');
      return;
    }
    setState(() => _busy = true);
    try {
      if (_registerMode) {
        await Api.register(user, _email.text.trim(), password);
      } else {
        await Api.login(user, password, _remember);
      }
      widget.onLoggedIn();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _social(String provider) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.oauthLogin(provider, _remember);
      widget.onLoggedIn();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final seed = AppSettings.instance.seedColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isDark
                ? [seed.withValues(alpha: 0.35), const Color(0xFF0B141A)]
                : [seed.withValues(alpha: 0.22), const Color(0xFFF7F8F7)],
          ),
        ),
        child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            seed,
                            Color.lerp(seed, Colors.black, 0.25)!,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: [
                          BoxShadow(
                            color: seed.withValues(alpha: 0.45),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: const Icon(Icons.chat_bubble,
                          size: 44, color: Colors.white),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('TChat',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(
                    _registerMode
                        ? 'Turbolu hesabı oluştur; arkadaşlarınla sohbet et.'
                        : 'Turbolu hesabınla giriş yap.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Giriş Yap')),
                      ButtonSegment(value: true, label: Text('Kaydol')),
                    ],
                    selected: {_registerMode},
                    onSelectionChanged: (s) =>
                        setState(() => _registerMode = s.first),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _username,
                    decoration: const InputDecoration(
                      labelText: 'Kullanıcı adı',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                    autocorrect: false,
                    textInputAction: TextInputAction.next,
                  ),
                  if (_registerMode) ...[
                    const SizedBox(height: 14),
                    TextField(
                      controller: _email,
                      decoration: const InputDecoration(
                        labelText: 'E-posta',
                        prefixIcon: Icon(Icons.mail_outline),
                      ),
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextField(
                    controller: _password,
                    decoration: InputDecoration(
                      labelText: 'Parola',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(_showPassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined),
                        tooltip: _showPassword ? 'Parolayı gizle' : 'Parolayı göster',
                        onPressed: () =>
                            setState(() => _showPassword = !_showPassword),
                      ),
                    ),
                    obscureText: !_showPassword,
                    onSubmitted: (_) => _busy ? null : _submit(),
                  ),
                  if (!_registerMode)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Beni hatırla'),
                      subtitle: const Text('30 gün açık kalsın'),
                      value: _remember,
                      onChanged: (v) => setState(() => _remember = v),
                    ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .errorContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onErrorContainer),
                          const SizedBox(width: 10),
                          Expanded(child: Text(_error!)),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: seed,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: Text(_busy
                        ? 'Bekleyin...'
                        : (_registerMode ? 'Hesabı Oluştur' : 'Giriş Yap')),
                  ),

                  const SizedBox(height: 20),
                  const Row(children: [
                    Expanded(child: Divider()),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text('veya şununla giriş yap'),
                    ),
                    Expanded(child: Divider()),
                  ]),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final (id, label, icon) in const [
                        ('google', 'Google', FontAwesomeIcons.google),
                        ('microsoft', 'Microsoft', FontAwesomeIcons.microsoft),
                        ('xbox', 'Xbox', FontAwesomeIcons.xbox),
                        ('github', 'GitHub', FontAwesomeIcons.github),
                      ])
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _social(id),
                          icon: FaIcon(icon, size: 18),
                          label: Text(label),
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
    );
  }
}