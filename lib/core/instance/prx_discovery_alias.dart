/// Keep this one instance on the explicitly selected LAN host. Other discovery
/// fields (including branding, SSO and arbitrary links) remain untouched.
void usePrxDiscoveryAlias(Map<String, dynamic> payload, Uri requested) {
  if (requested.scheme != 'https' ||
      requested.host != 'prx-aux' ||
      requested.port != 8450 ||
      requested.userInfo.isNotEmpty)
    return;
  final endpoints = payload['endpoints'];
  if (endpoints is! Map<String, dynamic>) return;
  final updated = Map<String, dynamic>.from(endpoints);
  for (final name in const [
    'api',
    'api_client',
    'api_public',
    'gateway',
    'media',
    'upload_relay',
    'static_cdn',
    'marketing',
    'admin',
    'invite',
    'gift',
    'webapp',
  ]) {
    final value = updated[name];
    if (value is! String) continue;
    final uri = Uri.tryParse(value);
    if (uri != null &&
        uri.scheme == (name == 'gateway' ? 'wss' : 'https') &&
        uri.host == 'prx-aux.local' &&
        uri.port == 8450 &&
        uri.userInfo.isEmpty) {
      updated[name] = uri.replace(host: requested.host).toString();
    }
  }
  payload['endpoints'] = updated;
}
