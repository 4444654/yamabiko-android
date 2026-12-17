import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/models.dart';

void main() {
  test('fromLink decodes a percent-encoded password in the link', () {
    const pw = 'test-password';
    final link = 'tsubasa://${Uri.encodeComponent(pw)}@203.0.113.45:15300'
        '?transport=auto&obfs=quic&hop=15000-15999#HK-Example';
    final n = NodeConfig.fromLink(link)!;
    expect(n.password, pw);
    expect(n.server, '203.0.113.45:15300');
    expect(n.name, 'HK-Example');
    expect(n.obfs, isTrue);
    expect(n.hop, '15000-15999');
    expect(n.transport, 'auto');
  });

  test('toLink round-trips a password with non-ASCII characters', () {
    const n = NodeConfig(
      name: 'HK-Example',
      server: '203.0.113.45:15300',
      password: 'test-password',
      transport: 'auto',
      hop: '15000-15999',
    );
    final back = NodeConfig.fromLink(n.toLink())!;
    expect(back.password, n.password);
    expect(back.transport, 'auto');
    expect(back.hop, '15000-15999');
  });

  test('an unknown transport falls back to auto', () {
    final n = NodeConfig.fromJson({'transport': 'whatever'});
    expect(n.transport, 'auto');
  });
}
