import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chatbox/screens/splash/nest_splash_screen.dart';
import 'package:chatbox/widgets/nest_logo.dart';

void main() {
  testWidgets('NestLogo renders vector rings, egg, and keyhole', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          backgroundColor: NestLogo.backgroundColor,
          body: Center(child: NestLogo(size: 200)),
        ),
      ),
    );
    expect(find.byType(NestLogo), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
  });

  testWidgets('NestSplashScreen plays 1.6s intro and cross-fades to child when ready', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: NestSplashScreen(
          isReady: true,
          child: Text('NEXT_SCREEN'),
        ),
      ),
    );

    expect(find.byType(NestLogo), findsOneWidget);
    expect(find.text('NEST'), findsOneWidget);
    expect(find.text('Only yours. Only theirs.'), findsOneWidget);
    expect(find.text('Opening your nest…'), findsOneWidget);
    expect(find.text('NEXT_SCREEN'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1650));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('NEXT_SCREEN'), findsOneWidget);
  });

  testWidgets('NestSplashScreen holds and pulses while loading, then transitions when ready', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: NestSplashScreen(
          isReady: false,
          child: Text('NEXT_SCREEN'),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 1700));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('NEXT_SCREEN'), findsNothing);
    expect(find.text('Opening your nest…'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: NestSplashScreen(
          isReady: true,
          child: Text('NEXT_SCREEN'),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('NEXT_SCREEN'), findsOneWidget);
  });

  testWidgets('NestSplashScreen respects reduce motion (disableAnimations)', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: NestSplashScreen(
            isReady: true,
            child: Text('NEXT_SCREEN'),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('NEXT_SCREEN'), findsOneWidget);
  });
}
