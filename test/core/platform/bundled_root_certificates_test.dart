import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxer_app/core/platform/bundled_root_certificates.dart';
import 'package:fluxer_app/core/platform/prx_http_overrides.dart';

class _FileAssetBundle extends CachingAssetBundle {
  _FileAssetBundle(this.files);

  final Map<String, String> files;
  int loads = 0;

  @override
  Future<ByteData> load(String key) async {
    loads += 1;
    final Uint8List bytes = File(files[key]!).readAsBytesSync();
    return ByteData.sublistView(bytes);
  }
}

late Directory _tls;

Future<void> _openssl(String args) async {
  final ProcessResult result = await Process.run(
    'openssl',
    args.split(' '),
    workingDirectory: _tls.path,
  );
  if (result.exitCode != 0) {
    throw StateError('openssl $args failed: ${result.stderr}');
  }
}

Future<void> _createCertificates() async {
  _tls = Directory.systemTemp.createTempSync('fluxer_tls_');
  File('${_tls.path}/server.ext').writeAsStringSync(
    'subjectAltName=DNS:localhost\n'
    'basicConstraints=CA:FALSE\n'
    'extendedKeyUsage=serverAuth\n',
  );
  await _openssl(
    'req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem '
    '-days 30 -subj /CN=fluxer-test-root',
  );
  await _openssl(
    'req -newkey rsa:2048 -nodes -keyout server.key -out server.csr '
    '-subj /CN=localhost',
  );
  await _openssl(
    'x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial '
    '-out server.pem -days 30 -extfile server.ext',
  );
}

Future<SecureServerSocket> _serve() async {
  final SecurityContext serverContext = SecurityContext()
    ..useCertificateChain('${_tls.path}/server.pem')
    ..usePrivateKey('${_tls.path}/server.key');
  final SecureServerSocket server = await SecureServerSocket.bind(
    InternetAddress.loopbackIPv4,
    0,
    serverContext,
  );
  server.listen((SecureSocket socket) {
    socket.write('ok');
    unawaited(socket.close());
  }, onError: (Object _) {});
  addTearDown(server.close);
  return server;
}

Future<String> _connect(
  SecureServerSocket server,
  SecurityContext context,
) async {
  final SecureSocket socket = await SecureSocket.connect(
    'localhost',
    server.port,
    context: context,
  );
  final String body = await utf8.decodeStream(socket);
  await socket.close();
  return body;
}

void main() {
  setUpAll(_createCertificates);
  tearDownAll(() => _tls.deleteSync(recursive: true));

  test('android trusts servers that chain to a bundled root', () async {
    final SecureServerSocket server = await _serve();
    final SecurityContext context = SecurityContext();

    await expectLater(
      _connect(server, context),
      throwsA(isA<HandshakeException>()),
    );

    await trustBundledRootCertificates(
      isAndroid: true,
      bundle: _FileAssetBundle(<String, String>{
        bundledRootCertificatesAsset: '${_tls.path}/ca.pem',
      }),
      context: context,
    );

    expect(await _connect(server, context), 'ok');
  });

  test('private CA is confined to the instance for HTTP, redirects and WSS', () async {
    final context = SecurityContext()
      ..useCertificateChain('${_tls.path}/server.pem')
      ..usePrivateKey('${_tls.path}/server.key');
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    final second = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    addTearDown(() => server.close(force: true));
    addTearDown(() => second.close(force: true));
    final origin = Uri.parse('https://localhost:${server.port}');
    final other = Uri.parse('https://localhost:${second.port}');
    int otherRequests = 0;
    second.listen((r) async {
      otherRequests++;
      await r.response.close();
    }, onError: (Object _) {});
    server.listen((r) async {
      if (r.uri.path == '/redirect') {
        await r.response.redirect(other);
      } else if (WebSocketTransformer.isUpgradeRequest(r)) {
        final ws = await WebSocketTransformer.upgrade(r);
        ws.add('gateway-ready');
        await ws.close();
      } else {
        r.response.write('discovery');
        await r.response.close();
      }
    }, onError: (Object _) {});
    final ca = File('${_tls.path}/ca.pem').readAsBytesSync();
    final overrides = PrxHttpOverrides.forOrigin(ca, origin);
    final client = overrides.createHttpClient(null);
    addTearDown(() => client.close(force: true));
    Future<String> fetch(Uri uri) async {
      final request = await client.getUrl(uri);
      return utf8.decodeStream(await request.close());
    }

    expect(await fetch(origin), 'discovery');
    final ws = await WebSocket.connect(
      origin.replace(scheme: 'wss', path: '/gateway').toString(),
      customClient: client,
    );
    expect(await ws.first, 'gateway-ready');
    await ws.close();
    final req = await client.getUrl(origin.resolve('/redirect'));
    req.headers.set(HttpHeaders.authorizationHeader, 'dummy-test-only');
    await expectLater(req.close(), throwsA(isA<HttpException>()));
    await expectLater(fetch(other), throwsA(isA<HandshakeException>()));
    expect(otherRequests, 0);
    final dual = PrxHttpOverrides.forOrigins(ca, [
      origin,
      other,
    ]).createHttpClient(null);
    addTearDown(() => dual.close(force: true));
    await (await (await dual.getUrl(other)).close()).drain<void>();
    expect(otherRequests, 1);
    final toOther = await dual.getUrl(origin.resolve('/redirect'));
    toOther.headers.set(HttpHeaders.authorizationHeader, 'dummy-test-only');
    await expectLater(toOther.close(), throwsA(isA<HttpException>()));
    expect(otherRequests, 1);
    // IP is in neither the SAN nor the client origin; backend TLS stays strict.
    final alias = origin.replace(host: '127.0.0.1');
    final aliasClient = PrxHttpOverrides.forOrigin(
      ca,
      alias,
    ).createHttpClient(null);
    addTearDown(() => aliasClient.close(force: true));
    await expectLater(
      aliasClient.getUrl(alias),
      throwsA(isA<HandshakeException>()),
    );
  });
  test('the default context loads the bundle once per isolate', () async {
    final _FileAssetBundle bundle = _FileAssetBundle(<String, String>{
      bundledRootCertificatesAsset: '${_tls.path}/ca.pem',
    });

    await trustBundledRootCertificates(isAndroid: true, bundle: bundle);
    await trustBundledRootCertificates(isAndroid: true, bundle: bundle);

    expect(bundle.loads, 1);
  });

  test('other platforms keep their system trust as is', () async {
    final SecureServerSocket server = await _serve();
    final SecurityContext context = SecurityContext();

    await trustBundledRootCertificates(
      isAndroid: false,
      bundle: _FileAssetBundle(<String, String>{
        bundledRootCertificatesAsset: '${_tls.path}/ca.pem',
      }),
      context: context,
    );

    await expectLater(
      _connect(server, context),
      throwsA(isA<HandshakeException>()),
    );
  });

  test('the bundled roots parse and include ISRG Root X1', () {
    final String pem = File(bundledRootCertificatesAsset).readAsStringSync();

    SecurityContext().setTrustedCertificatesBytes(utf8.encode(pem));
    expect(
      pem,
      contains(
        'MIIFazCCA1OgAwIBAgIRAIIQz7DSQONZRGPgu2OCiwAwDQYJKoZIhvcNAQELBQAw',
      ),
    );
  });
}
