import 'dart:io';

/// Adds a private trust anchor only to the two exact HTTPS origins of the LAN build.
/// This is also used for WSS: dart:io performs the upgrade as an HTTPS request.
class PrxHttpOverrides extends HttpOverrides {
  PrxHttpOverrides(List<int> rootDerOrPem)
    : this.forOrigins(rootDerOrPem, [
        Uri.parse('https://prx-aux.local:8450'),
        Uri.parse('https://prx-aux:8450'),
      ]);

  PrxHttpOverrides.forOrigin(List<int> rootDerOrPem, Uri origin)
    : this.forOrigins(rootDerOrPem, [origin]);

  PrxHttpOverrides.forOrigins(List<int> rootDerOrPem, this._origins)
    : _context = (SecurityContext()..setTrustedCertificatesBytes(rootDerOrPem));

  final SecurityContext _context;
  final List<Uri> _origins;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final HttpClient ordinary = super.createHttpClient(context);
    // A caller asking for its own TLS policy must keep that policy.
    if (context != null) return ordinary;
    return _origins.fold<HttpClient>(ordinary, _addOrigin);
  }

  HttpClient _addOrigin(HttpClient otherOrigins, Uri origin) {
    final HttpClient local = super.createHttpClient(_context);
    local.findProxy = (_) => 'DIRECT';
    local.connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) {
      // HttpClient handles redirects internally. Check every new connection,
      // including redirects, before opening a socket or forwarding headers.
      if (!isPrxOrigin(uri, origin) || proxyHost != null || proxyPort != null) {
        throw const HttpException('Redirect outside the private instance');
      }
      return SecureSocket.startConnect(uri.host, uri.port, context: _context);
    };
    return _RoutedClient(otherOrigins, local, origin);
  }
}

bool isPrxOrigin(Uri uri, Uri origin) =>
    uri.isScheme('https') &&
    uri.host == origin.host &&
    uri.port == origin.port &&
    uri.userInfo.isEmpty;

class _RoutedClient implements HttpClient {
  _RoutedClient(this._ordinary, this._local, this._origin);
  final Uri _origin;
  final HttpClient _ordinary;
  final HttpClient _local;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      (isPrxOrigin(url, _origin) ? _local : _ordinary).openUrl(method, url);
  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);

  // The host/port/path methods of dart:io are explicitly plain HTTP.
  @override
  Future<HttpClientRequest> open(String m, String h, int p, String s) =>
      _ordinary.open(m, h, p, s);
  @override
  Future<HttpClientRequest> get(String h, int p, String s) =>
      open('GET', h, p, s);
  @override
  Future<HttpClientRequest> head(String h, int p, String s) =>
      open('HEAD', h, p, s);
  @override
  Future<HttpClientRequest> put(String h, int p, String s) =>
      open('PUT', h, p, s);
  @override
  Future<HttpClientRequest> post(String h, int p, String s) =>
      open('POST', h, p, s);
  @override
  Future<HttpClientRequest> delete(String h, int p, String s) =>
      open('DELETE', h, p, s);
  @override
  Future<HttpClientRequest> patch(String h, int p, String s) =>
      open('PATCH', h, p, s);

  @override
  Duration get idleTimeout => _ordinary.idleTimeout;
  @override
  set idleTimeout(Duration value) {
    _ordinary.idleTimeout = value;
    _local.idleTimeout = value;
  }

  @override
  Duration? get connectionTimeout => _ordinary.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) {
    _ordinary.connectionTimeout = value;
    _local.connectionTimeout = value;
  }

  @override
  int? get maxConnectionsPerHost => _ordinary.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) {
    _ordinary.maxConnectionsPerHost = value;
    _local.maxConnectionsPerHost = value;
  }

  @override
  bool get autoUncompress => _ordinary.autoUncompress;
  @override
  set autoUncompress(bool value) {
    _ordinary.autoUncompress = value;
    _local.autoUncompress = value;
  }

  @override
  String? get userAgent => _ordinary.userAgent;
  @override
  set userAgent(String? value) {
    _ordinary.userAgent = value;
    _local.userAgent = value;
  }

  @override
  set authenticate(Future<bool> Function(Uri, String, String?)? value) {
    _ordinary.authenticate = value;
    _local.authenticate = value;
  }

  @override
  void addCredentials(
    Uri url,
    String realm,
    HttpClientCredentials credentials,
  ) => (isPrxOrigin(url, _origin) ? _local : _ordinary).addCredentials(
    url,
    realm,
    credentials,
  );
  @override
  set authenticateProxy(
    Future<bool> Function(String, int, String, String?)? value,
  ) => _ordinary.authenticateProxy = value;
  @override
  void addProxyCredentials(
    String host,
    int port,
    String realm,
    HttpClientCredentials credentials,
  ) => _ordinary.addProxyCredentials(host, port, realm, credentials);
  @override
  set findProxy(String Function(Uri)? value) => _ordinary.findProxy = value;
  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(Uri, String?, int?)? value,
  ) => _ordinary.connectionFactory = value;
  @override
  set badCertificateCallback(
    bool Function(X509Certificate, String, int)? value,
  ) => _ordinary.badCertificateCallback = value;
  @override
  set keyLog(Function(String)? value) => _ordinary.keyLog = value;
  @override
  void close({bool force = false}) {
    _ordinary.close(force: force);
    _local.close(force: force);
  }
}
