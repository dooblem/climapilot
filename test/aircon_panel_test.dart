import 'dart:async';
import 'dart:io';

import 'package:climapilot/aircon.dart';
import 'package:climapilot/aircon_panel.dart';
import 'package:climapilot/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reload indicator shows while a command is busy', (tester) async {
    final oldOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = oldOverrides);

    final finishCommand = Completer<void>();
    final server = await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    addTearDown(() => server!.close(force: true));
    server!.listen((request) async {
      if (request.uri.path == '/aircon/get_control_info') {
        request.response.write(
          'ret=OK,pow=1,mode=3,stemp=23.0,shum=0,f_dir=0,f_rate=A',
        );
      } else {
        if (request.uri.path == '/aircon/set_control_info') {
          await finishCommand.future;
        }
        request.response.write('ret=OK');
      }
      await request.response.close();
    });

    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AirconPanel(
            aircon: Aircon(
              id: 'test',
              name: 'Test',
              host: '127.0.0.1:${server.port}',
            ),
            settings: settings,
            reload: ReloadController(),
            builder: (context, panel, readings, error) => panel,
          ),
        ),
      ),
    );

    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 100 && !condition(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(condition(), isTrue);
    }

    await waitFor(() => find.byIcon(Icons.refresh).evaluate().isNotEmpty);
    await tester.tap(find.byTooltip('+1°'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsNothing);
    expect(
      tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.add))
          .onPressed,
      isNull,
    );

    finishCommand.complete();
    await waitFor(() => find.byIcon(Icons.refresh).evaluate().isNotEmpty);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('temperature controls update and restore the displayed value', (
    tester,
  ) async {
    final oldOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = oldOverrides);

    var temperature = '23.0';
    var failNextChange = false;
    final server = await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    addTearDown(() => server!.close(force: true));
    server!.listen((request) async {
      if (request.uri.path == '/aircon/get_control_info') {
        request.response.write(
          'ret=OK,pow=1,mode=3,stemp=$temperature,shum=0,f_dir=0,f_rate=A',
        );
      } else if (request.uri.path == '/aircon/set_control_info') {
        if (failNextChange) {
          failNextChange = false;
          request.response.write('ret=ERROR');
        } else {
          temperature = request.uri.queryParameters['stemp']!;
          request.response.write('ret=OK');
        }
      } else {
        request.response.write('ret=OK');
      }
      await request.response.close();
    });

    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AirconPanel(
            aircon: Aircon(
              id: 'test',
              name: 'Test',
              host: '127.0.0.1:${server.port}',
              halfDegree: true,
            ),
            settings: settings,
            reload: ReloadController(),
            builder: (context, panel, readings, error) => panel,
          ),
        ),
      ),
    );

    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 100 && !condition(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(condition(), isTrue);
    }

    Slider slider() => tester.widget<Slider>(find.byType(Slider));
    IconButton button(IconData icon) =>
        tester.widget<IconButton>(find.widgetWithIcon(IconButton, icon));

    await waitFor(() => button(Icons.add).onPressed != null);
    expect(slider().value, 23);
    expect(find.text('23.0 °C', findRichText: true), findsOneWidget);

    slider().onChanged!(23.5);
    await tester.pump();
    expect(find.text('23.5 °C', findRichText: true), findsOneWidget);
    slider().onChanged!(23);
    await tester.pump();

    await tester.tap(find.byTooltip('-0.5°'));
    await tester.pump();
    expect(slider().value, 22.5);
    expect(find.text('22.5 °C', findRichText: true), findsOneWidget);
    await waitFor(() => button(Icons.remove).onPressed != null);

    await tester.tap(find.byTooltip('+0.5°'));
    await tester.pump();
    expect(slider().value, 23);
    expect(find.text('23.0 °C', findRichText: true), findsOneWidget);
    await waitFor(() => button(Icons.add).onPressed != null);

    failNextChange = true;
    await tester.tap(find.byTooltip('+0.5°'));
    await tester.pump();
    expect(slider().value, 23.5);
    expect(find.text('23.5 °C', findRichText: true), findsOneWidget);
    await waitFor(() => button(Icons.add).onPressed != null);
    expect(slider().value, 23);
    expect(find.text('23.0 °C', findRichText: true), findsOneWidget);
    expect(find.textContaining('Error:'), findsOneWidget);

    temperature = '--';
    await tester.tap(find.byTooltip('Reload'));
    await tester.pump();
    await waitFor(() => slider().onChanged == null);
    expect(find.text('-- °C', findRichText: true), findsOneWidget);
    expect(button(Icons.remove).onPressed, isNull);
    expect(button(Icons.add).onPressed, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
