// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// Apart from the widget tests: under their binding every HTTP request is
// answered 400 without leaving the process.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/main.dart';

void main() {
  test('a fetch goes through the proxy it is given', () async {
    // A proxy that answers every request itself: what it sees is what was asked of it.
    final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final asked = <String>[];
    proxy.listen((request) async {
      asked.add(request.uri.toString());
      request.response
        ..statusCode = 200
        ..add(List<int>.filled(5000, 120));
      await request.response.close();
    });
    final got = await fetchThrough(
      '127.0.0.1:${proxy.port}',
      Uri.parse('http://site.invalid/page'),
    );
    await proxy.close(force: true);
    expect(got.status, 200);
    expect(got.bytes, 5000);
    expect(asked, ['http://site.invalid/page']);
  });
}
