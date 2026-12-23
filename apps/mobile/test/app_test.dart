import 'package:cellpi/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the app exposes a runnable entrypoint', () {
    expect(app.main, isA<void Function()>());
  });
}
