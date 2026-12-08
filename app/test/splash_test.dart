import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartpantry/app/splash.dart';

void main() {
  testWidgets('splash menutup seluruh layar lalu hilang', (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(
        home: SplashOverlay(child: Scaffold(body: Text('isi aplikasi'))),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    final screen = tester.getSize(find.byType(SplashOverlay));
    final splash = find.byWidgetPredicate((w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration as BoxDecoration).gradient is RadialGradient);
    expect(splash, findsOneWidget);
    expect(tester.getSize(splash), screen);

    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('isi aplikasi'), findsOneWidget);
    expect(splash, findsNothing);
  });
}
