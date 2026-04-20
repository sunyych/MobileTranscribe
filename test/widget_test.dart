import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_transcribe/data/app_database.dart';
import 'package:mobile_transcribe/main.dart';
import 'package:mobile_transcribe/providers.dart';

void main() {
  testWidgets('Shows capture tab', (WidgetTester tester) async {
    final db = await AppDatabase.openInMemory();
    addTearDown(() async {
      await db.close();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: const MobileTranscribeApp(),
      ),
    );

    expect(find.text('Capture'), findsOneWidget);
    expect(find.text('Listen'), findsOneWidget);
  });
}
