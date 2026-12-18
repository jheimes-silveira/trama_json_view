import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trama_json_view/trama_json_view.dart';

String _generateLargeJson(int itemCount) {
  final items = List<Map<String, Object?>>.generate(
    itemCount,
    (i) => <String, Object?>{
      'id': i,
      'name': 'Item número $i',
      'active': i.isEven,
      'score': i * 1.5,
      'tags': <String>['alpha', 'beta', 'tag_$i'],
      'meta': <String, Object?>{
        'createdAt': '2026-01-01T00:00:00Z',
        'owner': 'user_${i % 25}',
      },
    },
  );
  return const JsonEncoder.withIndent('  ').convert(<String, Object?>{
    'total': itemCount,
    'items': items,
  });
}

Future<void> _waitForIdle(TrJsonViewController controller) {
  if (!controller.isProcessing) return Future<void>.value();
  final completer = Completer<void>();
  void listener() {
    if (!controller.isProcessing && !completer.isCompleted) {
      controller.removeListener(listener);
      completer.complete();
    }
  }

  controller.addListener(listener);
  return completer.future.timeout(const Duration(seconds: 5));
}

void main() {
  tearDownAll(() async {
    await TrJsonWorker.instance.shutdown();
  });

  group('Parser & Worker performance', () {
    test('trParseJson parses large valid JSON (~350KB) quickly', () {
      final largeJson = _generateLargeJson(1500);
      expect(largeJson.length, greaterThan(250000));

      final sw = Stopwatch()..start();
      final result = trParseJson(largeJson);
      sw.stop();

      expect(result.isValid, isTrue);
      expect(result.diagnostics, isEmpty);
      expect((result.value as Map<String, Object?>)['total'], 1500);
      expect(
        sw.elapsedMilliseconds,
        lessThan(500),
        reason: 'Parsing ~350KB valid JSON took ${sw.elapsedMilliseconds}ms',
      );
    });

    test('TrJsonWorker reuses persistent Isolate across multiple calls',
        () async {
      final largeJson = _generateLargeJson(1000);
      expect(largeJson.length, greaterThan(trJsonIsolateThreshold));

      // Warm-up call spawns the persistent Isolate once.
      final first = await TrJsonWorker.instance.parse(largeJson);
      expect(first.result.isValid, isTrue);
      expect(first.nodeCount, greaterThan(10000));
      expect(first.lineCount, largeJson.split('\n').length);
      expect(TrJsonWorker.instance.isActive, isTrue);

      // Subsequent calls reuse the active Isolate with low dispatch latency.
      final sw = Stopwatch()..start();
      final second = await TrJsonWorker.instance.parse(largeJson);
      final matches = await TrJsonWorker.instance.search(largeJson, 'user_10');
      sw.stop();

      expect(second.result.isValid, isTrue);
      expect(matches, isNotEmpty);
      expect(
        sw.elapsedMilliseconds,
        lessThan(600),
        reason: 'Reused worker parse+search took ${sw.elapsedMilliseconds}ms',
      );
    });

    test('trJsonBracketDiagnostics is O(N) with many unclosed brackets', () {
      final buffer = StringBuffer();
      for (var i = 0; i < 400; i++) {
        buffer.write('{"k$i": [\n  "val$i",\n');
      }
      final broken = buffer.toString();

      final sw = Stopwatch()..start();
      final diagnostics = trJsonBracketDiagnostics(broken);
      sw.stop();

      expect(diagnostics.length, 800);
      expect(diagnostics.first.line, 1);
      expect(diagnostics.first.column, 1);
      expect(diagnostics.last.line, greaterThan(400));
      expect(
        sw.elapsedMilliseconds,
        lessThan(200),
        reason: '800 bracket diagnostics took ${sw.elapsedMilliseconds}ms',
      );
    });

    test('trJsonCountLines and trJsonIsBlank match standard behavior', () {
      expect(trJsonIsBlank(''), isTrue);
      expect(trJsonIsBlank('   \n\t  '), isTrue);
      expect(trJsonIsBlank('  a '), isFalse);

      expect(trJsonCountLines(''), 1);
      expect(trJsonCountLines('a\nb\nc'), 3);
      expect(trJsonCountLines('a\nb\n'), 3);
    });
  });

  group('Zero-alloc TrJsonFlatTree & Controller caching', () {
    test('TrJsonFlatTree flattens 50,000+ nodes rapidly with lazy paths', () {
      final decoded = jsonDecode(_generateLargeJson(4000));

      final sw = Stopwatch()..start();
      final flat = TrJsonFlatTree.build(
        rootValue: decoded,
        expandAll: true,
        initialExpandDepth: 1,
        expandedKeys: const <String>{},
        collapsedKeys: const <String>{},
      );
      sw.stop();

      expect(flat.length, greaterThan(45000));
      expect(
        sw.elapsedMilliseconds,
        lessThan(250),
        reason:
            'Flattening ${flat.length} nodes took ${sw.elapsedMilliseconds}ms',
      );

      // Verify lazy path materialization and zero-alloc matchesPath.
      final targetIndex = flat.nodes.indexWhere(
        (n) => n.segment == 'owner' && n.value == 'user_0',
      );
      expect(targetIndex, greaterThan(0));
      final materialized = flat.pathAt(targetIndex);
      expect(materialized.toJsonPath(), r'$.items[0].meta.owner');
      expect(flat.matchesPath(targetIndex, materialized), isTrue);
      expect(flat.matchesPath(0, materialized), isFalse);
    });

    test('lineCount and nodeCount are accurate and cached O(1)', () {
      final largeJson = _generateLargeJson(500);
      final controller = TrJsonViewController(
        text: largeJson,
        isolateThreshold: 10 * 1024 * 1024,
      );

      expect(controller.lineCount, largeJson.split('\n').length);
      expect(controller.nodeCount, trJsonCountNodes(controller.value));

      final sw = Stopwatch()..start();
      for (var i = 0; i < 10000; i++) {
        controller.lineCount;
        controller.nodeCount;
        controller.isEmpty;
        controller.isValid;
      }
      sw.stop();
      expect(
        sw.elapsedMilliseconds,
        lessThan(50),
        reason: '10k cached getter calls took ${sw.elapsedMilliseconds}ms',
      );
      controller.dispose();
    });

    test('granular channels isolate toolbar/status/tree notifications', () {
      final controller = TrJsonViewController(
        json: '{"a": {"b": 1}, "c": [1, 2, 3]}',
      );
      addTearDown(controller.dispose);

      var toolbarEvents = 0;
      var statusEvents = 0;
      var treeEvents = 0;
      var searchEvents = 0;
      controller.toolbarListenable.addListener(() => toolbarEvents++);
      controller.statusListenable.addListener(() => statusEvents++);
      controller.treeListenable.addListener(() => treeEvents++);
      controller.searchListenable.addListener(() => searchEvents++);

      // Selecting paths must NOT rebuild toolbar, status, tree, or search.
      controller.selectPath(TrJsonPath.root.child('a'));
      controller.selectPath(TrJsonPath.root.child('c'));
      expect(toolbarEvents, 0);
      expect(statusEvents, 0);
      expect(treeEvents, 0);
      expect(searchEvents, 0);

      // Toggling expansion must ONLY notify treeListenable.
      controller.toggleExpanded(TrJsonPath.root.child('a'));
      expect(treeEvents, 1);
      expect(toolbarEvents, 0);
      expect(statusEvents, 0);
      expect(searchEvents, 0);

      // Search query must ONLY notify searchListenable.
      controller.setQuery('a');
      expect(searchEvents, 1);
      expect(toolbarEvents, 0);
      expect(statusEvents, 0);
      expect(treeEvents, 1);
    });

    test(
        'large document parses, formats, minifies, sorts, and searches via Worker',
        () async {
      final largeJson = _generateLargeJson(500);
      expect(largeJson.length, greaterThan(trJsonIsolateThreshold));

      final controller = TrJsonViewController(text: largeJson);
      expect(controller.isProcessing, isTrue);

      await _waitForIdle(controller);
      expect(controller.isValid, isTrue);
      expect((controller.value as Map<String, Object?>)['total'], 500);
      expect(controller.nodeCount, greaterThan(5000));

      // Search offloads to persistent worker for large text.
      final searchDone = Completer<void>();
      void searchListener() {
        if (controller.matchCount > 0 && !searchDone.isCompleted) {
          controller.searchListenable.removeListener(searchListener);
          searchDone.complete();
        }
      }

      controller.searchListenable.addListener(searchListener);
      controller.setQuery('user_10');
      await searchDone.future.timeout(const Duration(seconds: 5));
      expect(controller.matchCount, greaterThan(0));

      controller.minify();
      expect(controller.isProcessing, isTrue);
      await _waitForIdle(controller);
      expect(controller.lineCount, 1);

      controller.format();
      expect(controller.isProcessing, isTrue);
      await _waitForIdle(controller);
      expect(controller.lineCount, greaterThan(100));

      controller.sortKeys();
      expect(controller.isProcessing, isTrue);
      await _waitForIdle(controller);
      final keys = (controller.value as Map<String, Object?>).keys.toList();
      expect(keys, equals(<String>['items', 'total']));

      controller.dispose();
    });

    test('disposing controller during Worker parse does not throw', () async {
      final largeJson = _generateLargeJson(500);
      final controller = TrJsonViewController(text: largeJson);
      expect(controller.isProcessing, isTrue);
      controller.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
  });

  group('Widget rendering performance & virtualization', () {
    testWidgets('TrJsonViewTheme.of caches derived theme per ColorScheme',
        (tester) async {
      TrJsonViewTheme? first;
      TrJsonViewTheme? second;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              first = TrJsonViewTheme.of(context);
              second = TrJsonViewTheme.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(identical(first, second), isTrue);
    });

    testWidgets(
      'TrJsonView renders expanded 10,000+ node tree fast without root rebuilds on selection',
      (tester) async {
        final largeJson = _generateLargeJson(1000);
        final controller = TrJsonViewController(
          text: largeJson,
          isolateThreshold: 10 * 1024 * 1024,
        )..expandAll();
        addTearDown(controller.dispose);
        expect(controller.flatTree.length, greaterThan(10000));

        var toolbarActionBuilds = 0;
        final probeAction = Builder(
          builder: (context) {
            toolbarActionBuilds++;
            return const SizedBox(width: 8, height: 8);
          },
        );

        final sw = Stopwatch()..start();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 800,
                height: 600,
                child: TrJsonView(
                  controller: controller,
                  toolbarActions: <Widget>[probeAction],
                ),
              ),
            ),
          ),
        );
        sw.stop();

        expect(find.byType(TrJsonView), findsOneWidget);
        expect(
          sw.elapsedMilliseconds,
          lessThan(1500),
          reason:
              'Initial 10k-node tree render took ${sw.elapsedMilliseconds}ms',
        );
        final initialToolbarBuilds = toolbarActionBuilds;

        // Selecting rows 20 times must NOT rebuild the toolbar at all!
        final selectSw = Stopwatch()..start();
        for (var i = 0; i < 20; i++) {
          controller.selectPath(TrJsonPath.root.child('items').child(i));
          await tester.pump();
        }
        selectSw.stop();
        expect(toolbarActionBuilds, initialToolbarBuilds);
        expect(
          selectSw.elapsedMilliseconds,
          lessThan(500),
          reason:
              '20 isolated row selections took ${selectSw.elapsedMilliseconds}ms',
        );

        // Switch to text mode and verify it renders cleanly.
        controller.setMode(TrJsonViewMode.text);
        await tester.pump();
        expect(find.byType(TextField), findsOneWidget);
      },
    );

    testWidgets(
      'TrJsonView.code virtualizes 5,000-line Dart file and handles hover smoothly',
      (tester) async {
        final code = List<String>.generate(
          5000,
          (i) => "final item$i = 'valor_$i'; // comentario $i",
        ).join('\n');

        final sw = Stopwatch()..start();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TrJsonView.code(
                code: code,
                language: 'dart',
                maxHeight: 400,
              ),
            ),
          ),
        );
        sw.stop();

        expect(find.byType(TrJsonView), findsOneWidget);
        expect(
          sw.elapsedMilliseconds,
          lessThan(1000),
          reason:
              '5,000-line virtualized Dart render took ${sw.elapsedMilliseconds}ms',
        );

        // Virtualization proof: line 1 is mounted, line 4500 is NOT mounted!
        expect(find.text('1'), findsOneWidget);
        expect(find.text('4500'), findsNothing);

        // Hovering across visible lines must be fast and isolated.
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);

        final hoverSw = Stopwatch()..start();
        for (var line = 1; line <= 8; line++) {
          await gesture.moveTo(tester.getCenter(find.text('$line')));
          await tester.pump();
        }
        hoverSw.stop();

        expect(
          hoverSw.elapsedMilliseconds,
          lessThan(300),
          reason:
              '8 hover transitions on 5k-line code took ${hoverSw.elapsedMilliseconds}ms',
        );
      },
    );

    testWidgets(
      'TrJsonView with large decoded JSON (5,000+ nodes) renders first frame without sync clone/encode',
      (tester) async {
        final largeMap =
            jsonDecode(_generateLargeJson(500)) as Map<String, Object?>;

        final sw = Stopwatch()..start();
        final controller = (await tester.runAsync(
          () async => TrJsonViewController(json: largeMap),
        ))!;
        sw.stop();
        addTearDown(controller.dispose);

        // First-frame guarantee: constructor must NOT block on sync clone/encode.
        expect(controller.value, isNotNull);
        expect(
          sw.elapsedMilliseconds,
          lessThan(100),
          reason:
              'Constructor with 5k+ node Map took ${sw.elapsedMilliseconds}ms',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 800,
                height: 600,
                child: TrJsonView(controller: controller),
              ),
            ),
          ),
        );

        // Tree renders top-level nodes immediately on frame 1.
        expect(find.byType(TrJsonView), findsOneWidget);

        // Wait for async worker prepareJson to finish.
        await tester.runAsync(() => _waitForIdle(controller));
        await tester.pump();
        expect(controller.isProcessing, isFalse);
        expect(controller.text, isNotEmpty);
        expect(controller.nodeCount, greaterThan(5000));
      },
    );

    testWidgets(
      'TrJsonView.code with 500+ lines inside SingleChildScrollView without maxHeight stays virtualized',
      (tester) async {
        final code = List<String>.generate(
          600,
          (i) => "final line$i = 'value_$i'; // comment $i",
        ).join('\n');

        final sw = Stopwatch()..start();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: TrJsonView.code(
                  code: code,
                  language: 'dart',
                ),
              ),
            ),
          ),
        );
        sw.stop();

        expect(find.byType(TrJsonView), findsOneWidget);
        expect(
          sw.elapsedMilliseconds,
          lessThan(1000),
          reason:
              '600-line code inside SingleChildScrollView took ${sw.elapsedMilliseconds}ms',
        );
        // Proof of mandatory virtualization: line 1 is mounted, line 500 is NOT.
        expect(find.text('1'), findsOneWidget);
        expect(find.text('500'), findsNothing);
      },
    );

    testWidgets(
      'TrJsonView in readOnly text mode virtualizes large documents without TextField',
      (tester) async {
        final largeJson = _generateLargeJson(200);
        final controller = TrJsonViewController(
          text: largeJson,
          mode: TrJsonViewMode.text,
          isolateThreshold: 10 * 1024 * 1024,
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 800,
                height: 600,
                child: TrJsonView(
                  controller: controller,
                  readOnly: true,
                ),
              ),
            ),
          ),
        );

        expect(find.byType(TrJsonView), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
      },
    );
  });

  group('Rodada 2 — otimizações adicionais', () {
    test(
        'updateValue/removeAt/duplicate em JSON grande (5.000+ nós) preservam '
        'valor e usam structural sharing O(depth)', () async {
      final largeMap =
          jsonDecode(_generateLargeJson(500)) as Map<String, Object?>;
      expect(trJsonCountNodes(largeMap), greaterThan(5000));

      final controller = TrJsonViewController(json: largeMap);
      addTearDown(controller.dispose);
      await _waitForIdle(controller);
      expect(controller.isProcessing, isFalse);

      final before = controller.value;
      final beforeItems =
          (before as Map<String, Object?>)['items'] as List<Object?>;
      final item0Before = beforeItems[0];

      final updateSw = Stopwatch()..start();
      controller.updateValue(
        TrJsonPath.root.child('items').child(250).child('name'),
        'Atualizado',
      );
      updateSw.stop();
      expect(
        updateSw.elapsedMilliseconds,
        lessThan(250),
        reason:
            'updateValue em documento grande levou ${updateSw.elapsedMilliseconds}ms',
      );

      final afterUpdate = controller.value as Map<String, Object?>;
      final afterItems = afterUpdate['items'] as List<Object?>;
      expect((afterItems[250] as Map)['name'], 'Atualizado');
      // A referência anterior não foi mutada.
      expect((beforeItems[250] as Map)['name'], 'Item número 250');
      // Subárvore fora do path foi compartilhada estruturalmente.
      expect(identical(afterItems[0], item0Before), isTrue);

      final removeSw = Stopwatch()..start();
      controller.removeAt(TrJsonPath.root.child('items').child(10));
      removeSw.stop();
      expect(
        removeSw.elapsedMilliseconds,
        lessThan(250),
        reason:
            'removeAt em documento grande levou ${removeSw.elapsedMilliseconds}ms',
      );
      final afterRemoveItems =
          (controller.value as Map<String, Object?>)['items'] as List<Object?>;
      expect(afterRemoveItems.length, 499);
      expect((afterRemoveItems[10] as Map)['id'], 11);

      final duplicateSw = Stopwatch()..start();
      controller.duplicate(TrJsonPath.root.child('items').child(0));
      duplicateSw.stop();
      expect(
        duplicateSw.elapsedMilliseconds,
        lessThan(250),
        reason:
            'duplicate em documento grande levou ${duplicateSw.elapsedMilliseconds}ms',
      );
      final afterDupItems =
          (controller.value as Map<String, Object?>)['items'] as List<Object?>;
      expect(afterDupItems.length, 500);
      expect((afterDupItems[0] as Map)['id'], 0);
      expect((afterDupItems[1] as Map)['id'], 0);

      await _waitForIdle(controller);
      expect(controller.isProcessing, isFalse);
      expect(controller.text, contains('Atualizado'));
    });

    test('TrCodeDocument indexa linhas lazy via lineAt e mantém API pública',
        () {
      const source = 'primeira\nsegunda linha mais longa\n\nquarta';
      final doc = TrCodeDocument(source);

      expect(doc.lineCount, 4);
      expect(doc.lineAt(0), 'primeira');
      expect(doc.lineAt(1), 'segunda linha mais longa');
      expect(doc.lineAt(2), '');
      expect(doc.lineAt(3), 'quarta');
      expect(doc.lines, <String>[
        'primeira',
        'segunda linha mais longa',
        '',
        'quarta',
      ]);
      expect(doc.longestLine, 'segunda linha mais longa');
      expect(doc.maxLineLength, 'segunda linha mais longa'.length);
      expect(() => doc.lineAt(4), throwsRangeError);
    });

    test('TrCodeDocument normaliza CRLF e reutiliza cache LRU em extractBlock',
        () {
      const snippet =
          'IntrinsicHeight(\r\n  child: Row(\r\n    children: [\r\n      Text("a"),\r\n    ],\r\n  ),\r\n)';
      final doc = TrCodeDocument(snippet);
      expect(doc.lineCount, 7);
      expect(doc.lineAt(1), '  child: Row(');

      final first = doc.extractBlock(0);
      final second = doc.extractBlock(0);
      expect(first, isNotNull);
      expect(second, isNotNull);
      expect(identical(first, second), isTrue);
      expect(first!.text, snippet.replaceAll('\r\n', '\n'));
      expect(doc.extractBlock(3), isNotNull);

      // Eviction after exceeding the 128-entry LRU capacity.
      final manyLines = List<String>.generate(
        200,
        (i) => 'final item$i = $i;',
      ).join('\n');
      final manyDoc = TrCodeDocument(manyLines);
      final original = manyDoc.extractBlock(0);
      for (var i = 1; i < 130; i++) {
        manyDoc.extractBlock(i);
      }
      final recomputed = manyDoc.extractBlock(0);
      expect(identical(original, recomputed), isFalse);
      expect(identical(manyDoc.extractBlock(0), recomputed), isTrue);
    });

    test('TrJsonCountNodes suporta aninhamento profundo sem stack overflow',
        () {
      Object? deepList = 'leaf';
      for (var i = 0; i < 5000; i++) {
        deepList = <Object?>[deepList];
      }
      expect(trJsonCountNodes(deepList), 5001);

      Object? deepMap = 1;
      for (var i = 0; i < 5000; i++) {
        deepMap = <String, Object?>{'n': deepMap};
      }
      expect(trJsonCountNodes(deepMap), 5001);

      expect(trJsonCountNodes(null), 1);
      expect(trJsonCountNodes(<Object?>[]), 1);
    });

    test(
        'setQuery faz debounce em documentos grandes e cancela no close/dispose',
        () async {
      final smallController = TrJsonViewController(
        text: '{"a": "abc", "b": "abc"}',
      );
      addTearDown(smallController.dispose);
      smallController.setQuery('abc');
      expect(smallController.matchCount, 2);

      final largeText =
          '{${List<String>.generate(400, (i) => '"chave$i": "valor$i"').join(',')}}';
      expect(largeText.length, greaterThanOrEqualTo(4000));
      final controller = TrJsonViewController(
        text: largeText,
        isolateThreshold: 10 * 1024 * 1024,
      );
      addTearDown(controller.dispose);

      var searchEvents = 0;
      controller.searchListenable.addListener(() => searchEvents++);

      controller.setQuery('valor');
      expect(controller.query, 'valor');
      expect(searchEvents, 0);
      expect(controller.matchCount, 0);

      await Future<void>.delayed(const Duration(milliseconds: 220));
      expect(searchEvents, 1);
      expect(controller.matchCount, 400);

      controller.setQuery('valor1');
      controller.closeSearch();
      final eventsAfterClose = searchEvents;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(controller.matchCount, 0);
      expect(controller.query, isEmpty);
      expect(searchEvents, eventsAfterClose);
    });
  });

  group('Rodada 3 — 120 FPS (iterativo, incremental, stress e scroll)', () {
    test(
        'TrJsonFlatTree.build suporta aninhamento profundo (5.000 níveis) sem stack overflow',
        () {
      Object? deep = 'leaf';
      for (var i = 0; i < 5000; i++) {
        deep = <String, Object?>{'n': deep};
      }
      final flat = TrJsonFlatTree.build(
        rootValue: deep,
        expandAll: true,
        initialExpandDepth: 1,
        expandedKeys: const <String>{},
        collapsedKeys: const <String>{},
      );
      expect(flat.length, 5001);
      expect(flat.nodes.last.value, 'leaf');
      expect(flat.nodes.last.depth, 5000);
    });

    test(
        'toggleExpandedAt aplica patch incremental correto e consistente com rebuild',
        () {
      final decoded = jsonDecode(_generateLargeJson(200));
      final controller = TrJsonViewController(
        json: decoded,
        isolateThreshold: 10 * 1024 * 1024,
      )..expandAll();
      addTearDown(controller.dispose);

      final beforeCount = controller.flatTree.length;
      // Encontra o nó "items" (índice 2 na raiz {total, items}).
      final itemsIndex = controller.flatTree.findPathIndex(
        TrJsonPath.root.child('items'),
      );
      expect(itemsIndex, isNotNull);
      expect(controller.flatTree.nodes[itemsIndex!].expanded, isTrue);

      // Recolhe incrementalmente.
      controller.toggleExpandedAt(itemsIndex);
      expect(controller.flatTree.nodes[itemsIndex].expanded, isFalse);
      expect(controller.flatTree.length, lessThan(beforeCount));

      // Expande incrementalmente novamente.
      controller.toggleExpandedAt(itemsIndex);
      expect(controller.flatTree.nodes[itemsIndex].expanded, isTrue);
      // Como _expandAll foi desligado ao recolher, apenas filhos diretos de items ficam visíveis
      // (ou conforme overrides). Verifica integridade de parentIndex e findPathIndex.
      final item0Index = controller.flatTree.findPathIndex(
        TrJsonPath.root.child('items').child(0),
      );
      expect(item0Index, isNotNull);
      expect(
        controller.flatTree.pathAt(item0Index!).toJsonPath(),
        r'$.items[0]',
      );
    });

    testWidgets(
      'Stress de strings gigantes (100KB na árvore e 10KB no código) renderiza sem travar',
      (tester) async {
        final hugeString = 'A' * 100000;
        final controller = TrJsonViewController(
          text: '{"payload": "$hugeString", "ok": true}',
          isolateThreshold: 10 * 1024 * 1024,
        )..expandAll();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 800,
                height: 400,
                child: TrJsonView(controller: controller),
              ),
            ),
          ),
        );
        expect(find.byType(TrJsonView), findsOneWidget);

        final hugeCodeLine = "final data = '${'x' * 10000}';";
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TrJsonView.code(
                code: hugeCodeLine,
                language: 'dart',
                maxHeight: 200,
              ),
            ),
          ),
        );
        expect(find.byType(TrJsonView), findsOneWidget);
      },
    );

    testWidgets(
      'Scroll contínuo em árvore expandida de 10.000+ nós mantém frames leves sem rebuild de toolbar',
      (tester) async {
        final largeJson = _generateLargeJson(1000);
        final controller = TrJsonViewController(
          text: largeJson,
          isolateThreshold: 10 * 1024 * 1024,
        )..expandAll();
        addTearDown(controller.dispose);

        var toolbarBuilds = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 800,
                height: 600,
                child: TrJsonView(
                  controller: controller,
                  toolbarActions: <Widget>[
                    Builder(
                      builder: (_) {
                        toolbarBuilds++;
                        return const SizedBox(width: 8, height: 8);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final initialToolbarBuilds = toolbarBuilds;
        final listFinder = find.byType(ListView);
        expect(listFinder, findsOneWidget);

        // Simula 20 frames de scroll contínuo.
        for (var i = 0; i < 20; i++) {
          await tester.drag(listFinder, const Offset(0, -180));
          await tester.pump(const Duration(milliseconds: 8));
        }
        await tester.pumpAndSettle();

        expect(toolbarBuilds, initialToolbarBuilds);
      },
    );
  });
}
