import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trama_json_view/trama_json_view.dart';

const String _sampleSnippet = '''IntrinsicHeight(
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Expanded(child: Text('Pedidos: 128')),
      TrDivider.vertical(
        style: TrDividerStyle.inherit(
          TrTheme.of(context),
          axis: Axis.vertical,
        ).copyWith(width: 1.5),
      ),
      const Expanded(child: Text('Conversão: 4,2%')),
    ],
  ),
)''';

void main() {
  group('trExtractCodeBlock', () {
    test('copies entire block when line 0 (IntrinsicHeight) is selected', () {
      final block = trExtractCodeBlock(_sampleSnippet, 0);
      expect(block, isNotNull);
      expect(block!.startLine, 0);
      expect(block.endLine, 14);
      expect(block.isMultiLine, isTrue);
      expect(block.text, _sampleSnippet);
    });

    test(
        'copies only array content (without children: and trailing comma) on line 3',
        () {
      final block = trExtractCodeBlock(_sampleSnippet, 3);
      expect(block, isNotNull);
      expect(block!.startLine, 3);
      expect(block.endLine, 12);
      expect(block.isMultiLine, isTrue);
      expect(
        block.text,
        '''[
  const Expanded(child: Text('Pedidos: 128')),
  TrDivider.vertical(
    style: TrDividerStyle.inherit(
      TrTheme.of(context),
      axis: Axis.vertical,
    ).copyWith(width: 1.5),
  ),
  const Expanded(child: Text('Conversão: 4,2%')),
]''',
      );
    });

    test(
        'copies chained method call on closing line (style: TrDividerStyle.inherit(...).copyWith(...))',
        () {
      final block = trExtractCodeBlock(_sampleSnippet, 6);
      expect(block, isNotNull);
      expect(block!.startLine, 6);
      expect(block.endLine, 9);
      expect(
        block.text,
        '''TrDividerStyle.inherit(
  TrTheme.of(context),
  axis: Axis.vertical,
).copyWith(width: 1.5)''',
      );
    });

    test('copies single-line expression without trailing comma', () {
      final block = trExtractCodeBlock(_sampleSnippet, 4);
      expect(block, isNotNull);
      expect(block!.startLine, 4);
      expect(block.endLine, 4);
      expect(block.isMultiLine, isFalse);
      expect(block.text, "const Expanded(child: Text('Pedidos: 128'))");
    });

    test('returns null for pure closing-delimiter lines', () {
      expect(trExtractCodeBlock(_sampleSnippet, 12), isNull); // ],
      expect(trExtractCodeBlock(_sampleSnippet, 13), isNull); // ),
      expect(trExtractCodeBlock(_sampleSnippet, 14), isNull); // )
    });
  });

  group('TrJsonView.code block copy UI', () {
    String? clipboardText;

    setUp(() {
      clipboardText = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<Object?, Object?>;
          clipboardText = args['text'] as String?;
        }
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    testWidgets(
        'shows copy button on mouse hover (web/desktop) and copies block',
        (tester) async {
      String? copiedViaCallback;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TrJsonView.code(
              code: _sampleSnippet,
              onBlockCopied: (text) => copiedViaCallback = text,
            ),
          ),
        ),
      );

      // Initially no block copy button is visible.
      expect(find.byKey(const ValueKey<String>('tr_code_block_copy_3')),
          findsNothing);

      // Hover over line 4 (`children: [` -> index 3).
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      final line4Finder = find.text('4');
      await gesture.moveTo(tester.getCenter(line4Finder));
      await tester.pumpAndSettle();

      final copyBtn =
          find.byKey(const ValueKey<String>('tr_code_block_copy_3'));
      expect(copyBtn, findsOneWidget);

      await tester.tap(copyBtn);
      await tester.pump();

      expect(copiedViaCallback, isNotNull);
      expect(copiedViaCallback!.startsWith('['), isTrue);
      expect(copiedViaCallback!.endsWith(']'), isTrue);
      expect(clipboardText, copiedViaCallback);

      // Advance past the 1500ms reset timer.
      await tester.pump(const Duration(milliseconds: 1600));
    });

    testWidgets('shows pill copy button on tap (mobile) and copies block',
        (tester) async {
      String? copiedViaCallback;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TrJsonView.code(
              code: _sampleSnippet,
              onBlockCopied: (text) => copiedViaCallback = text,
            ),
          ),
        ),
      );

      // Tap line 1 (`IntrinsicHeight(` -> index 0).
      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();

      final copyBtn =
          find.byKey(const ValueKey<String>('tr_code_block_copy_0'));
      expect(copyBtn, findsOneWidget);
      expect(find.text('Copiar bloco'), findsOneWidget);

      await tester.tap(copyBtn);
      await tester.pump();

      expect(copiedViaCallback, _sampleSnippet);
      expect(clipboardText, _sampleSnippet);

      // Advance past the 1500ms reset timer.
      await tester.pump(const Duration(milliseconds: 1600));
    });
  });
}
