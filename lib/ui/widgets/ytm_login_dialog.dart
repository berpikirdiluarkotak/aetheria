import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/utils/platform_capabilities.dart';
import '../../data/secure/credential_store.dart';
import '../../providers/app_providers.dart';

/// YouTube Music login dialog supporting In-App WebView (Mobile/macOS) and secure cookie import (Desktop).
class YtmLoginDialog extends ConsumerStatefulWidget {
  const YtmLoginDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const YtmLoginDialog(),
    );
  }

  @override
  ConsumerState<YtmLoginDialog> createState() => _YtmLoginDialogState();
}

class _YtmLoginDialogState extends ConsumerState<YtmLoginDialog> {
  final TextEditingController _cookieCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  WebViewController? _webCtrl;
  bool _useManualCookie = false;
  bool _busy = false;
  String? _error;

  bool get _supportsWebView =>
      !kIsWeb &&
      (PlatformCapabilities.isAndroid ||
          PlatformCapabilities.isIOS ||
          PlatformCapabilities.isMacOS);

  @override
  void initState() {
    super.initState();
    _useManualCookie = !_supportsWebView;
    if (_supportsWebView) {
      _webCtrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageFinished: (url) async {
              if (url.contains('music.youtube.com')) {
                await _tryCaptureWebViewSession();
              }
            },
          ),
        )
        ..loadRequest(Uri.parse('https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F'));
    }
  }

  @override
  void dispose() {
    _cookieCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _tryCaptureWebViewSession() async {
    if (_webCtrl == null) return;
    try {
      final raw = await _webCtrl!.runJavaScriptReturningResult('document.cookie');
      final cookieStr = raw.toString().replaceAll(RegExp(r'^"|"$'), '');
      if (cookieStr.contains('SAPISID') ||
          cookieStr.contains('__Secure-3PAPISID')) {
        await ref.read(authProvider.notifier).signIn(YtmCredentials(
              cookieHeader: cookieStr,
              accountName: 'Akun Google Terhubung',
            ));
        if (mounted) Navigator.of(context).pop();
      }
    } catch (_) {}
  }

  Future<void> _submitManualCookie() async {
    final cookie = _cookieCtrl.text.trim();
    if (!cookie.contains('SAPISID') && !cookie.contains('__Secure-3PAPISID')) {
      setState(() {
        _error =
            'Header cookie harus menyertakan SAPISID atau __Secure-3PAPISID dari music.youtube.com.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    await ref.read(authProvider.notifier).signIn(YtmCredentials(
          cookieHeader: cookie,
          accountName: _nameCtrl.text.trim().isEmpty
              ? 'Akun YouTube Music'
              : _nameCtrl.text.trim(),
        ));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('Hubungkan YouTube Music')),
          if (_supportsWebView)
            TextButton(
              onPressed: () =>
                  setState(() => _useManualCookie = !_useManualCookie),
              child: Text(_useManualCookie ? 'WebView' : 'Impor Cookie'),
            ),
        ],
      ),
      content: SizedBox(
        width: 480,
        height: _useManualCookie ? null : 460,
        child: _useManualCookie
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Kredensial disimpan terenkripsi di Keystore/Keychain/DPAPI perangkat. '
                    'Anda tetap dapat menggunakan mode Tamu tanpa login.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama Akun (opsional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _cookieCtrl,
                    minLines: 3,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'Cookie Header music.youtube.com',
                      hintText: 'SAPISID=...; __Secure-3PAPISID=...;',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: theme.colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              )
            : ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: WebViewWidget(controller: _webCtrl!),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        if (!_useManualCookie)
          FilledButton(
            onPressed: _tryCaptureWebViewSession,
            child: const Text('Sinkronkan Sesi'),
          )
        else
          FilledButton(
            onPressed: _busy ? null : _submitManualCookie,
            child: const Text('Simpan Terenkripsi'),
          ),
      ],
    );
  }
}
