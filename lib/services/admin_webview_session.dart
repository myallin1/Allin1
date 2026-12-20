// ================================================================
// admin_webview_session.dart — shared WebView User-Agent, third-party
// cookie, lifecycle and URL hygiene helpers for Admin WebViews
// ================================================================
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

class AdminWebViewSession {
  AdminWebViewSession._();

  static const String fallbackChromeMobileUa =
      'Mozilla/5.0 (Linux; Android 15; Mobile) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/136.0.0.0 Mobile Safari/537.36';

  static String? _cachedChromeMobileUa;

  static const Set<String> _transientOAuthHosts = <String>{
    'auth.openai.com',
    'accounts.google.com',
    'login.live.com',
    'appleid.apple.com',
    'challenges.cloudflare.com',
  };

  /// Derives a Chrome Mobile User-Agent from Android WebView's runtime
  /// User-Agent by removing the embedded `; wv` and `Version/x.y` markers
  /// while keeping the real Chromium version and OS metadata aligned with
  /// native Client Hints.
  static String buildChromeMobileUserAgent(String? rawUserAgent) {
    final raw = rawUserAgent?.trim() ?? '';
    if (raw.isEmpty || !raw.contains('Chrome/')) {
      return fallbackChromeMobileUa;
    }
    final cleaned = raw
        .replaceAll('; wv)', ')')
        .replaceAll('; wv;', ';')
        .replaceAll(' wv)', ')')
        .replaceAll(RegExp(r'\s*Version/\d+(?:\.\d+)?\s+'), ' ')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    if (cleaned.isEmpty ||
        cleaned.contains('; wv') ||
        !cleaned.contains('Chrome/')) {
      return fallbackChromeMobileUa;
    }
    return cleaned;
  }

  /// Enables third-party cookies (required for cross-domain OAuth such as
  /// OpenAI Auth / Claude <-> Google Sign-In) and optionally upgrades the
  /// Android WebView User-Agent before the first request fires.
  static Future<void> configureController(
    WebViewController controller, {
    required bool useChromeUserAgent,
  }) async {
    final platform = controller.platform;
    if (platform is! AndroidWebViewController) return;

    try {
      await AndroidWebViewCookieManager(
        const PlatformWebViewCookieManagerCreationParams(),
      ).setAcceptThirdPartyCookies(platform, true);
    } catch (e) {
      debugPrint('[AdminWebViewSession] 3P cookies setup failed: $e');
    }

    if (!useChromeUserAgent) return;

    try {
      var ua = _cachedChromeMobileUa;
      if (ua == null) {
        final raw = await platform.getUserAgent();
        ua = buildChromeMobileUserAgent(raw);
        // Only cache when derived from a genuine Chromium WebView UA
        // (and not a previously spoofed Chrome/124 string).
        if (raw != null && raw.contains('Chrome/')) {
          _cachedChromeMobileUa = ua;
        }
      }
      await platform.setUserAgent(ua);
    } catch (e) {
      debugPrint('[AdminWebViewSession] User-Agent setup failed: $e');
    }
  }

  /// Returns whether WebView timers should remain running during [state].
  /// Keeps WebViews alive during `inactive` (IME keyboards, Autofill,
  /// Google Credential Manager/OTP overlays, notification shade) and only
  /// pauses when genuinely backgrounded (`hidden` / `paused` / `detached`).
  static bool isForegroundLifecycle(AppLifecycleState state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  /// Filters out transient OAuth/error pages and one-shot auth query flags
  /// so cold launches never replay an expired session URL such as
  /// `auth.openai.com/error` or `?lightweight_authenticated=1&mweb_fallback=1`.
  static String? sanitizePersistableUrl(
    String? rawUrl, {
    String? sessionKey,
  }) {
    final trimmed = rawUrl?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return null;
    }

    final host = uri.host.toLowerCase();
    final path = uri.path.toLowerCase();

    if (host == 'auth.openai.com' && path.startsWith('/error')) {
      return null;
    }

    if (sessionKey != null) {
      final isTransientAuthHost = _transientOAuthHosts.any(
        (h) => host == h || host.endsWith('.$h'),
      );
      if (isTransientAuthHost) return null;

      if ((host == 'chatgpt.com' || host.endsWith('.chatgpt.com')) &&
          path.startsWith('/auth')) {
        return null;
      }
    }

    if (host == 'chatgpt.com' || host.endsWith('.chatgpt.com')) {
      if (uri.queryParameters.containsKey('lightweight_authenticated') ||
          uri.queryParameters.containsKey('mweb_fallback')) {
        final nextParams = Map<String, String>.from(uri.queryParameters)
          ..remove('lightweight_authenticated')
          ..remove('mweb_fallback');
        final normalized = nextParams.isEmpty
            ? Uri(
                scheme: uri.scheme,
                host: uri.host,
                port: uri.hasPort ? uri.port : null,
                path: uri.path.isEmpty ? '/' : uri.path,
              )
            : uri.replace(queryParameters: nextParams);
        return normalized.toString();
      }
    }

    return trimmed;
  }
}
