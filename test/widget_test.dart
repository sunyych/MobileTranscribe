import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_transcribe/main.dart';
import 'package:mobile_transcribe/providers.dart';

void main() {
  testWidgets('Shows capture tab', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWith(
            (_) => throw UnimplementedError('Database is unused on Capture'),
          ),
        ],
        child: const MobileTranscribeApp(),
      ),
    );

    expect(find.text('Capture'), findsWidgets);
    expect(find.text('Session transcript'), findsOneWidget);
    expect(find.text('Listen'), findsOneWidget);
  });
}
