import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../api.dart';
import '../call_history.dart';
import '../chat_prefs.dart';
import '../e2ee.dart';

void _showError(BuildContext context, Object e) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(e.toString())));
}

/// Parolası olmayan (yalnızca sosyal girişle açılmış) hesaplar için
/// onay: kullanıcı kendi kullanıcı adını yazar, sunucuya `confirm`
/// olarak gider. Eşleşmezse null döner.
Future<String?> _confirmUsernameDialog(BuildContext context) async {
  final controller = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Kullanıcı adınla onayla'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Hesabında parola yoksa (sosyal girişle açıldıysa) onay '
              'için kullanıcı adını aynen yaz:'),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            autofocus: true,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Kullanıcı adın',
              prefixIcon: Icon(Icons.person_outline),
            ),
            onSubmitted: (v) => Navigator.pop(dialogContext, v.trim()),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Vazgeç')),
        FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Onayla')),
      ],
    ),
  );
  controller.dispose();
  if (result == null || result.isEmpty) return null;
  if (result.toLowerCase() != (Api.username ?? '').toLowerCase()) {
    if (context.mounted) {
      _showError(context, 'Yazdığın kullanıcı adı hesabınla eşleşmiyor.');
    }
    return null;
  }
  return result;
}

/// Kullanıcı adı değiştirme. Parola onayı ister; sunucu yeni oturum
/// tokenı döner ve oturum kesintisiz devam eder.
class ChangeUsernameScreen extends StatefulWidget {
  const ChangeUsernameScreen({super.key});

  @override
  State<ChangeUsernameScreen> createState() => _ChangeUsernameScreenState();
}

class _ChangeUsernameScreenState extends State<ChangeUsernameScreen> {
  final _newName = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _newName.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _newName.text.trim();
    setState(() => _error = null);
    if (name.isEmpty) {
      setState(() => _error = 'Yeni kullanıcı adını yaz.');
      return;
    }
    if (name.contains(RegExp(r'\s'))) {
      setState(() => _error = 'Kullanıcı adında boşluk olamaz.');
      return;
    }
    if (name == Api.username) {
      setState(() => _error = 'Bu zaten şu anki kullanıcı adın.');
      return;
    }
    String? confirm;
    if (_password.text.isEmpty) {
      confirm = await _confirmUsernameDialog(context);
      if (confirm == null || !mounted) return;
    }
    final oldName = Api.username ?? '';
    setState(() => _busy = true);
    try {
      String changed;
      try {
        changed =
            await Api.changeUsername(name, _password.text, confirm: confirm);
      } on ApiException catch (e) {
        // Parolasız hesapta sunucu 403 döner; kullanıcı adıyla onay iste.
        if (e.status != 403 || confirm != null || !mounted) rethrow;
        confirm = await _confirmUsernameDialog(context);
        if (confirm == null) rethrow;
        changed =
            await Api.changeUsername(name, _password.text, confirm: confirm);
      }
      // Arama geçmişi eski adın altında kalmasın.
      await CallHistory.renameUser(oldName, changed);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kullanıcı adın "$changed" olarak değişti.')));
      Navigator.of(context).pop(changed);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Kullanıcı adını değiştir')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text('Şu anki kullanıcı adın: ${Api.username ?? ''}'),
              const SizedBox(height: 8),
              const Text(
                'Kullanıcı adın Turbolu hesabınla ortaktır; turboluweb ve '
                'TFORUM\'da da yeni adın geçerli olur. Arkadaşların seni '
                'yeni adınla görür.',
                style: TextStyle(fontSize: 13.5),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _newName,
                autofocus: true,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Yeni kullanıcı adı',
                  prefixIcon: Icon(Icons.person_outline),
                ),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Parolan',
                  helperText:
                      'Parolan yoksa (sosyal giriş) boş bırak; kullanıcı '
                      'adınla onay istenir.',
                  prefixIcon: Icon(Icons.lock_outline),
                ),
                onSubmitted: (_) => _busy ? null : _submit(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(
                    _busy ? 'Değiştiriliyor...' : 'Kullanıcı adını değiştir'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hesap silme. Parola + açık onay ister; silince yerel veriler de
/// temizlenir ve giriş ekranına dönülür.
class DeleteAccountScreen extends StatefulWidget {
  final VoidCallback onDeleted;
  const DeleteAccountScreen({super.key, required this.onDeleted});

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _password = TextEditingController();
  bool _understood = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!_understood) {
      setState(() => _error = 'Devam etmek için onay kutusunu işaretle.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Hesabı kalıcı olarak sil'),
        content: const Text(
            'Bu işlem geri alınamaz. Hesabın ve verilerin silinsin mi?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Vazgeç')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hesabı sil'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    String? confirm;
    if (_password.text.isEmpty) {
      confirm = await _confirmUsernameDialog(context);
      if (confirm == null || !mounted) return;
    }
    final name = Api.username ?? '';
    setState(() => _busy = true);
    try {
      try {
        await Api.deleteAccount(_password.text, confirm: confirm);
      } on ApiException catch (e) {
        if (e.status != 403 || confirm != null || !mounted) rethrow;
        confirm = await _confirmUsernameDialog(context);
        if (confirm == null) rethrow;
        await Api.deleteAccount(_password.text, confirm: confirm);
      }
      // Cihazdaki yerel veriler de gider.
      await CallHistory.clearFor(name);
      await ChatPrefs.clearAll();
      await E2eeLocalData.wipeLocal();
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      widget.onDeleted();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;
    return Scaffold(
      appBar: AppBar(title: const Text('Hesabı sil')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                '"${Api.username ?? ''}" hesabı silinecek.',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              const Text(
                'Hesabın Turbolu hesabınla ortaktır; silersen turboluweb, '
                'TFORUM ve TChat\'te aynı hesapla bir daha giriş '
                'yapamazsın. Bu işlem geri alınamaz.',
                style: TextStyle(fontSize: 13.5),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Parolan',
                  helperText:
                      'Parolan yoksa (sosyal giriş) boş bırak; kullanıcı '
                      'adınla onay istenir.',
                  prefixIcon: Icon(Icons.lock_outline),
                ),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _understood,
                onChanged: (v) => setState(() => _understood = v ?? false),
                title: const Text(
                    'Hesabımın kalıcı olarak silineceğini anlıyorum.'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: TextStyle(color: errorColor)),
              ],
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: errorColor),
                onPressed: _busy ? null : _submit,
                child:
                    Text(_busy ? 'Siliniyor...' : 'Hesabı kalıcı olarak sil'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// QR içeriğinden eşleştirme kodunu çıkarır. Kod düz metin, bağlantı
/// (?code=...) ya da JSON olabilir.
String extractQrCode(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return '';
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map && decoded['code'] != null) {
      return decoded['code'].toString().trim();
    }
  } catch (_) {}
  final uri = Uri.tryParse(text);
  if (uri != null && uri.hasScheme) {
    for (final key in ['code', 'token', 'qr']) {
      final value = uri.queryParameters[key];
      if (value != null && value.isNotEmpty) return value.trim();
    }
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isNotEmpty && segments.last.length >= 4) {
      return Uri.decodeComponent(segments.last).trim();
    }
  }
  return text;
}

/// Web'de kullan / cihaz bağla: QR okut ya da kodu elle gir, onayla.
class QrLinkScreen extends StatefulWidget {
  const QrLinkScreen({super.key});

  @override
  State<QrLinkScreen> createState() => _QrLinkScreenState();
}

class _QrLinkScreenState extends State<QrLinkScreen> {
  final _code = TextEditingController();
  bool _busy = false;

  bool get _cameraSupported =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _confirmAndApprove(String rawCode) async {
    final code = extractQrCode(rawCode);
    if (code.isEmpty) {
      _showError(context, 'Kod boş olamaz.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Cihaz bağla'),
        content: Text('Bu cihazı bağlamak istiyor musun?\n\n'
            'Onaylarsan web\'deki oturum "${Api.username ?? ''}" '
            'hesabıyla açılır. Bunu sen başlatmadıysan onaylama.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Vazgeç')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Bağla')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await Api.approveQr(code);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Cihaz bağlandı. Web oturumu açılıyor.')));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) _showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    final status = await Permission.camera.request();
    if (!mounted) return;
    if (!status.isGranted && !status.isLimited) {
      _showError(
          context, 'Kamera izni verilmedi. Kodu aşağıdan elle girebilirsin.');
      return;
    }
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _QrScanScreen()),
    );
    if (raw != null && mounted) {
      _code.text = extractQrCode(raw);
      await _confirmAndApprove(raw);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Web\'de kullan')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Web\'de TChat giriş ekranındaki QR kodu telefonunla '
                'okut; oturum hesabınla açılır.',
                style: TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 20),
              if (_cameraSupported)
                FilledButton.icon(
                  onPressed: _busy ? null : _scan,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('QR kodu okut'),
                )
              else
                const Text(
                  'Bu cihazda kamera ile okutma yok; kodu elle gir.',
                  style: TextStyle(fontSize: 13.5),
                ),
              const SizedBox(height: 24),
              const Text('Ya da kodu elle gir:',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              TextField(
                controller: _code,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Eşleştirme kodu',
                  prefixIcon: Icon(Icons.qr_code_2_outlined),
                ),
                onSubmitted: (_) =>
                    _busy ? null : _confirmAndApprove(_code.text),
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: _busy ? null : () => _confirmAndApprove(_code.text),
                child: Text(_busy ? 'Bağlanıyor...' : 'Kodu onayla'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QrScanScreen extends StatefulWidget {
  const _QrScanScreen();

  @override
  State<_QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<_QrScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value != null && value.trim().isNotEmpty) {
        _done = true;
        _controller.stop();
        Navigator.of(context).pop(value);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('QR kodu okut'),
        actions: [
          IconButton(
            icon: const Icon(Icons.flashlight_on_outlined),
            tooltip: 'Fener',
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Kamera açılamadı. İzni kontrol et ya da kodu '
                      'elle gir.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Kodu elle gir'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Positioned(
            left: 24,
            right: 24,
            bottom: 32,
            child: Text(
              'QR kodu çerçeveye getir.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 15),
            ),
          ),
        ],
      ),
    );
  }
}
