import 'package:flutter_test/flutter_test.dart';
import 'package:fluxer_app/core/instance/prx_discovery_alias.dart';

void main() {
  test(
    'rewrite only exact same-instance endpoint values on the short origin',
    () {
      final payload = <String, dynamic>{
        'endpoints': <String, dynamic>{
          'api': 'https://prx-aux.local:8450/api',
          'gateway': 'wss://prx-aux.local:8450/gateway',
          'media': 'https://prx-aux.local:8451/media',
          'admin': 'http://prx-aux.local:8450/admin',
          'invite': 'https://prx-aux.local.example:8450/invite',
          'gift': 'https://u@prx-aux.local:8450/gift',
          'unknown': 'https://prx-aux.local:8450/unknown',
        },
      };
      final original = Map<String, dynamic>.from(payload['endpoints'] as Map);
      for (final origin in [
        'https://prx-aux.local:8450',
        'http://prx-aux:8450',
        'https://prx-aux:443',
        'https://u@prx-aux:8450',
      ]) {
        usePrxDiscoveryAlias(payload, Uri.parse(origin));
        expect(payload['endpoints'], original);
      }
      usePrxDiscoveryAlias(
        payload,
        Uri.parse('https://prx-aux:8450/api/.well-known/fluxer'),
      );
      expect(payload['endpoints'], {
        ...original,
        'api': 'https://prx-aux:8450/api',
        'gateway': 'wss://prx-aux:8450/gateway',
      });
    },
  );
}
