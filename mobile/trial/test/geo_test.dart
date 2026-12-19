import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/geo.dart';

void main() {
  test('nodeFlag reads the country from the node name', () {
    expect(nodeFlag('NL-Yamabiko'), '🇳🇱');
    expect(nodeFlag('HK-Tsubasa'), '🇭🇰');
    expect(nodeFlag('香港 01'), '🇭🇰');
    expect(nodeFlag('日本-大阪'), '🇯🇵');
    expect(nodeFlag('MyNode'), '🌐');
    expect(nodeFlag('node'), '🌐');
  });
}
