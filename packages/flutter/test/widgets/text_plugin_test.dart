// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:math' as math;
import 'dart:ui' as ui show BoxHeightStyle, BoxWidthStyle;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

// The tests below set a painter for a text from outside of a plugin. With
// painters that the framework asks the plugin for, a test stores the painter
// here, and the plugins of this file return it.
final Expando<TextPluginPainter> _backgroundPainters = Expando<TextPluginPainter>();
final Expando<TextPluginPainter> _foregroundPainters = Expando<TextPluginPainter>();

extension _PushedPainters on TextDelegate {
  set backgroundPainter(TextPluginPainter? value) {
    _backgroundPainters[this] = value;
    rebuildPainters();
  }

  set foregroundPainter(TextPluginPainter? value) {
    _foregroundPainters[this] = value;
    rebuildPainters();
  }
}

mixin _ReturnsPushedPainters on TextPlugin {
  @override
  TextPluginPainter? buildBackgroundPainter(TextDelegate delegate) => _backgroundPainters[delegate];

  @override
  TextPluginPainter? buildForegroundPainter(TextDelegate delegate) => _foregroundPainters[delegate];
}

class _RecordingTextPlugin extends TextPlugin with _ReturnsPushedPainters {
  final List<TextDelegate> activeDelegates = <TextDelegate>[];
  final List<String> log = <String>[];

  @override
  void didAddText(TextDelegate delegate) {
    activeDelegates.add(delegate);
    log.add('plugin:add:${delegate.text}');
  }

  @override
  void didUpdateText(TextDelegate delegate) {
    log.add('plugin:update:${delegate.text}');
  }

  @override
  void didRemoveText(TextDelegate delegate) {
    activeDelegates.remove(delegate);
    log.add('plugin:remove:${delegate.text}');
  }
}

class _InnerRecordingTextPlugin extends _RecordingTextPlugin {}

/// Runs [onUpdate] once, in the next [didUpdateText].
class _CallbackActionTextPlugin extends TextPlugin with _ReturnsPushedPainters {
  void Function(TextDelegate delegate)? onUpdate;

  @override
  void didUpdateText(TextDelegate delegate) {
    final void Function(TextDelegate delegate)? action = onUpdate;
    onUpdate = null;
    action?.call(delegate);
  }
}

class _CallbackTextPainter extends TextPluginPainter {
  _CallbackTextPainter(this.onPaint, {super.repaint});

  final void Function(Canvas canvas, TextLayout layout) onPaint;

  @override
  void paint(Canvas canvas, TextLayout layout) {
    onPaint(canvas, layout);
  }

  @override
  bool shouldRepaint(covariant _CallbackTextPainter oldPainter) => true;
}

class _HighlightPlugin extends TextPlugin with _ReturnsPushedPainters {
  _HighlightPlugin({required this.name, required this.paintLog, this.paintForeground = false});

  final String name;
  final List<String> paintLog;
  final bool paintForeground;
  final List<TextDelegate> delegates = <TextDelegate>[];

  @override
  void didAddText(TextDelegate delegate) {
    delegates.add(delegate);
    delegate.backgroundPainter = _CallbackTextPainter((Canvas canvas, TextLayout layout) {
      paintLog.add('$name:bg:${delegate.text}');
    });
    if (paintForeground) {
      delegate.foregroundPainter = _CallbackTextPainter((Canvas canvas, TextLayout layout) {
        paintLog.add('$name:fg:${delegate.text}');
      });
    }
  }

  @override
  void didRemoveText(TextDelegate delegate) {
    delegates.remove(delegate);
  }
}

class _OuterHighlightPlugin extends _HighlightPlugin {
  _OuterHighlightPlugin({required super.name, required super.paintLog, super.paintForeground});
}

class _InnerHighlightPlugin extends _HighlightPlugin {
  _InnerHighlightPlugin({required super.name, required super.paintLog, super.paintForeground});
}

void main() {
  testWidgets('TextPlugin tracks lifecycle of Text and RichText widgets in subtree', (
    WidgetTester tester,
  ) async {
    final plugin = _RecordingTextPlugin();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(
          plugin: plugin,
          child: const Column(
            children: <Widget>[
              Text('Hello'),
              Text.rich(
                TextSpan(
                  text: 'Rich ',
                  children: <InlineSpan>[TextSpan(text: 'World')],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    expect(plugin.activeDelegates, hasLength(2));
    expect(plugin.activeDelegates[0].text, 'Hello');
    expect(plugin.activeDelegates[1].text, 'Rich World');
    expect(plugin.log, containsAllInOrder(<String>['plugin:add:Hello', 'plugin:add:Rich World']));

    plugin.log.clear();

    // Update the first Text widget and remove the second one.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(
          plugin: plugin,
          child: const Column(children: <Widget>[Text('Hello Flutter')]),
        ),
      ),
    );

    expect(plugin.activeDelegates, hasLength(1));
    expect(plugin.activeDelegates.single.text, 'Hello Flutter');
    expect(plugin.log, contains('plugin:update:Hello Flutter'));
    expect(plugin.log, contains('plugin:remove:Rich World'));

    plugin.log.clear();

    // Unmount everything.
    await tester.pumpWidget(const SizedBox.shrink());
    expect(plugin.activeDelegates, isEmpty);
    expect(plugin.log, <String>['plugin:remove:Hello Flutter']);
  });

  testWidgets('TextLayout gives a painter the boxes and positions of the text', (
    WidgetTester tester,
  ) async {
    final plugin = _RecordingTextPlugin();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(
          plugin: plugin,
          child: const Align(alignment: Alignment.topLeft, child: Text('Buy GOOG and AAPL today')),
        ),
      ),
    );

    final TextDelegate delegate = plugin.activeDelegates.single;
    final int googStart = delegate.text.indexOf('GOOG');
    final googSelection = TextSelection(baseOffset: googStart, extentOffset: googStart + 4);
    final googPosition = TextPosition(offset: googStart);
    Size? size;
    List<TextBox>? googBoxes;
    TextRange? wordRange;
    Offset? caretOffset;
    double? caretHeight;
    delegate.backgroundPainter = _CallbackTextPainter((Canvas canvas, TextLayout layout) {
      size = layout.size;
      googBoxes = layout.getBoxesForSelection(googSelection);
      final TextPosition centerPos = layout.getPositionForOffset(googBoxes!.first.toRect().center);
      wordRange = layout.getWordBoundary(centerPos);
      caretOffset = layout.getOffsetForCaret(googPosition, Rect.zero);
      caretHeight = layout.getFullHeightForCaret(googPosition);
    });
    await tester.pump();

    // The painter saw the same geometry as the render object.
    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(find.byType(RichText));
    expect(size, paragraph.size);
    expect(googBoxes, isNotEmpty);
    expect(googBoxes, paragraph.getBoxesForSelection(googSelection));
    expect(googBoxes!.first.toRect().width, greaterThan(0));
    expect(googBoxes!.first.toRect().height, greaterThan(0));
    expect(delegate.text.substring(wordRange!.start, wordRange!.end), 'GOOG');
    expect(caretOffset, paragraph.getOffsetForCaret(googPosition, Rect.zero));
    expect(caretHeight, paragraph.getFullHeightForCaret(googPosition));
  });

  testWidgets('A TextLayout is only valid during the paint call that received it', (
    WidgetTester tester,
  ) async {
    final plugin = _RecordingTextPlugin();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(plugin: plugin, child: const Text('Short lived')),
      ),
    );

    TextLayout? leaked;
    plugin.activeDelegates.single.backgroundPainter = _CallbackTextPainter((
      Canvas canvas,
      TextLayout layout,
    ) {
      leaked = layout;
      expect(layout.size.width, greaterThan(0));
    });
    await tester.pump();

    expect(leaked, isNotNull);
    const position = TextPosition(offset: 0);
    expect(() => leaked!.size, throwsAssertionError);
    expect(
      () => leaked!.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 1)),
      throwsAssertionError,
    );
    expect(() => leaked!.getPositionForOffset(Offset.zero), throwsAssertionError);
    expect(() => leaked!.getWordBoundary(position), throwsAssertionError);
    expect(() => leaked!.getOffsetForCaret(position, Rect.zero), throwsAssertionError);
    expect(() => leaked!.getFullHeightForCaret(position), throwsAssertionError);
  });

  testWidgets(
    'A text that is only laid out again repaints with the new layout, without a plugin callback',
    (WidgetTester tester) async {
      final plugin = _RecordingTextPlugin();
      final width = ValueNotifier<double>(800);
      addTearDown(width.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: TextPluginScope(
            plugin: plugin,
            child: Align(
              alignment: Alignment.topLeft,
              child: ValueListenableBuilder<double>(
                valueListenable: width,
                builder: (BuildContext context, double value, Widget? child) {
                  return SizedBox(width: value, child: child);
                },
                child: const Text('one two three four five six seven eight'),
              ),
            ),
          ),
        ),
      );

      final TextDelegate delegate = plugin.activeDelegates.single;
      final sizes = <Size>[];
      final boxCounts = <int>[];
      var notifications = 0;
      delegate.addListener(() => notifications += 1);
      delegate.backgroundPainter = _CallbackTextPainter((Canvas canvas, TextLayout layout) {
        sizes.add(layout.size);
        boxCounts.add(
          layout
              .getBoxesForSelection(
                TextSelection(baseOffset: 0, extentOffset: delegate.text.length),
              )
              .length,
        );
      });
      await tester.pump();
      expect(sizes, hasLength(1));
      expect(boxCounts.single, 1);

      // Only the width changes. The text is the same.
      plugin.log.clear();
      width.value = 200;
      await tester.pump();

      // The plugin and the listeners of the delegate heard nothing.
      expect(plugin.log, isEmpty);
      expect(notifications, 0);
      // The painter ran again, with the new layout.
      expect(sizes, hasLength(2));
      expect(sizes.last.width, lessThanOrEqualTo(200));
      expect(sizes.last.height, greaterThan(sizes.first.height));
      expect(boxCounts.last, greaterThan(1));
    },
  );

  testWidgets('Document order is valid in didAddText for a text inserted between its siblings', (
    WidgetTester tester,
  ) async {
    final plugin = _OrderRecordingTextPlugin();
    Widget build(List<String> labels) {
      return Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(
          plugin: plugin,
          // The texts are direct children of the Column.
          child: Column(
            children: <Widget>[
              for (final String label in labels) Text(label, key: ValueKey<String>(label)),
            ],
          ),
        ),
      );
    }

    await tester.pumpWidget(build(<String>['A', 'B', 'C', 'D']));
    expect(plugin.orderByCompareTo, <String>['A', 'B', 'C', 'D']);
    expect(plugin.orderBySort, <String>['A', 'B', 'C', 'D']);

    await tester.pumpWidget(build(<String>['A', 'X', 'B', 'C', 'D']));
    expect(plugin.addedTexts.last, 'X');
    expect(plugin.orderByCompareTo, <String>['A', 'X', 'B', 'C', 'D']);
    expect(plugin.orderBySort, <String>['A', 'X', 'B', 'C', 'D']);
  });

  testWidgets('Multiple TextPlugins compose and paint in installation order (root first)', (
    WidgetTester tester,
  ) async {
    final paintLog = <String>[];
    final outerPlugin = _OuterHighlightPlugin(
      name: 'outer',
      paintLog: paintLog,
      paintForeground: true,
    );
    final innerPlugin = _InnerHighlightPlugin(
      name: 'inner',
      paintLog: paintLog,
      paintForeground: true,
    );

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(
          plugin: outerPlugin,
          child: TextPluginScope(plugin: innerPlugin, child: const Text('Composable Text')),
        ),
      ),
    );

    expect(paintLog, <String>[
      'outer:bg:Composable Text',
      'inner:bg:Composable Text',
      'outer:fg:Composable Text',
      'inner:fg:Composable Text',
    ]);
  });

  testWidgets('TextPluginPainter repaint listenable triggers paragraph repaint', (
    WidgetTester tester,
  ) async {
    final plugin = _RecordingTextPlugin();
    final repaintNotifier = ValueNotifier<int>(0);
    addTearDown(repaintNotifier.dispose);
    var paintCount = 0;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(plugin: plugin, child: const Text('Repaint Test')),
      ),
    );

    final TextDelegate delegate = plugin.activeDelegates.single;
    delegate.backgroundPainter = _CallbackTextPainter((Canvas canvas, TextLayout layout) {
      paintCount += 1;
    }, repaint: repaintNotifier);

    await tester.pump();
    expect(paintCount, 1);

    repaintNotifier.value += 1;
    await tester.pump();
    expect(paintCount, 2);
  });

  testWidgets('rebuildPainters repaints only if shouldRepaint says so, and keeps the old painter', (
    WidgetTester tester,
  ) async {
    final plugin = _ColorPlugin();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(plugin: plugin, child: const Text('Hello')),
      ),
    );
    final TextDelegate delegate = plugin.delegates.single;
    final RenderObject text = tester.renderObject(find.byType(RichText));
    // The framework asked once, right after didAddText, and not while painting.
    expect(plugin.buildCount, 1);
    final TextPluginPainter? first = delegate.debugBackgroundPainter;
    expect(first, isNotNull);

    // A frame that paints the text again does not ask the plugin.
    text.markNeedsPaint();
    await tester.pump();
    expect(plugin.buildCount, 1);

    // The same color: asked, not painted again, the old painter is kept.
    delegate.rebuildPainters();
    expect(plugin.buildCount, 2);
    expect(text.debugNeedsPaint, isFalse);
    expect(delegate.debugBackgroundPainter, same(first));

    // Another color: painted again with the new painter.
    plugin.color = const Color(0xFF00FF00);
    delegate.rebuildPainters();
    expect(text.debugNeedsPaint, isTrue);
    expect(delegate.debugBackgroundPainter, isNot(same(first)));
    await tester.pump();

    // No painter any more: painted again.
    plugin.color = null;
    delegate.rebuildPainters();
    expect(text.debugNeedsPaint, isTrue);
    expect(delegate.debugBackgroundPainter, isNull);
  });

  testWidgets('A build method that calls rebuildPainters gets a clear error', (
    WidgetTester tester,
  ) async {
    final plugin = _ColorPlugin()..rebuildWhileBuilding = true;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(plugin: plugin, child: const Text('Hello')),
      ),
    );
    final Object? error = tester.takeException();
    expect(error, isFlutterError);
    expect(
      (error! as FlutterError).message,
      contains('rebuildPainters was called while the painters of this text were being built'),
    );
  });

  testWidgets('TextPluginScope.none disables ancestor plugins for subtree', (
    WidgetTester tester,
  ) async {
    final plugin = _RecordingTextPlugin();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(
          plugin: plugin,
          child: const Column(
            children: <Widget>[
              Text('Included'),
              TextPluginScope.none(child: Text('Excluded')),
            ],
          ),
        ),
      ),
    );

    expect(plugin.activeDelegates, hasLength(1));
    expect(plugin.activeDelegates.single.text, 'Included');
  });

  testWidgets('TextPluginScope works alongside SelectionArea', (WidgetTester tester) async {
    final plugin = _RecordingTextPlugin();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextPluginScope(
            plugin: plugin,
            child: const SelectionArea(
              child: Column(
                children: <Widget>[
                  Text('First selectable paragraph'),
                  Text('Second selectable paragraph'),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(plugin.activeDelegates, hasLength(2));
    expect(
      plugin.activeDelegates.map((TextDelegate d) => d.text),
      containsAll(<String>['First selectable paragraph', 'Second selectable paragraph']),
    );
  });

  testWidgets('TextDelegate.ensureVisible scrolls offscreen text range into view', (
    WidgetTester tester,
  ) async {
    final plugin = _RecordingTextPlugin();
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(
          plugin: plugin,
          child: Center(
            child: SizedBox(
              height: 200,
              width: 400,
              child: SingleChildScrollView(
                controller: scrollController,
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Top Paragraph'),
                    SizedBox(height: 600),
                    Text('Bottom Target Paragraph with KEYWORD inside'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(scrollController.offset, 0.0);
    final TextDelegate bottomDelegate = plugin.activeDelegates.last;
    expect(bottomDelegate.text, contains('KEYWORD'));

    final int keywordStart = bottomDelegate.text.indexOf('KEYWORD');
    bottomDelegate.ensureVisible(TextRange(start: keywordStart, end: keywordStart + 7));
    await tester.pumpAndSettle();

    expect(scrollController.offset, greaterThan(400.0));
  });

  testWidgets(
    'TextPlugin.compareDocumentOrder sorts delegates in document order when mounted out of order',
    (WidgetTester tester) async {
      final plugin = _RecordingTextPlugin();
      final scrollController = ScrollController(initialScrollOffset: 800.0);
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: TextPluginScope(
            plugin: plugin,
            child: Center(
              child: SizedBox(
                height: 200,
                width: 400,
                child: ListView.builder(
                  controller: scrollController,
                  itemExtent: 100.0,
                  itemCount: 15,
                  itemBuilder: (BuildContext context, int index) => Text('Item $index'),
                ),
              ),
            ),
          ),
        ),
      );

      // Scroll upward so earlier items are mounted after later items.
      scrollController.jumpTo(400.0);
      await tester.pump();

      final List<TextDelegate> sorted = plugin.activeDelegates.toList()
        ..sort(TextPlugin.compareDocumentOrder);
      final List<int> indices = sorted
          .map((TextDelegate d) => int.parse(d.text.split(' ').last))
          .toList();
      for (var i = 1; i < indices.length; i += 1) {
        expect(indices[i], greaterThan(indices[i - 1]));
      }
    },
  );

  testWidgets('TextPlugin.sortInDocumentOrder and compareDocumentOrder agree on document order', (
    WidgetTester tester,
  ) async {
    final plugin = _RecordingTextPlugin();

    // The texts are numbered in document order. The tree mixes parents that
    // keep a sibling list (Column, Row, Stack) with one that does not (Table),
    // and nests them at different depths.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(
          plugin: plugin,
          child: Column(
            children: <Widget>[
              const Text('T00'),
              const Row(
                children: <Widget>[
                  Text('T01'),
                  Padding(padding: EdgeInsets.all(1), child: Text('T02')),
                  Text('T03'),
                ],
              ),
              Table(
                children: const <TableRow>[
                  TableRow(children: <Widget>[Text('T04'), Text('T05')]),
                  TableRow(
                    children: <Widget>[
                      Column(children: <Widget>[Text('T06'), Text('T07')]),
                      Text('T08'),
                    ],
                  ),
                ],
              ),
              const SizedBox(
                height: 40,
                child: Stack(
                  children: <Widget>[
                    Text('T09'),
                    Positioned(top: 0, left: 0, child: Text('T10')),
                  ],
                ),
              ),
              for (int i = 11; i < 40; i += 1) Text('T$i'),
            ],
          ),
        ),
      ),
    );
    // The column overflows the test surface; only the order matters here.
    tester.takeException();

    final expected = <String>[for (int i = 0; i < 40; i += 1) 'T${i.toString().padLeft(2, '0')}'];
    List<String> textsOf(List<TextDelegate> delegates) {
      return delegates.map((TextDelegate delegate) => delegate.text).toList();
    }

    expect(plugin.activeDelegates, hasLength(40));
    for (final seed in <int>[1, 2, 3]) {
      final List<TextDelegate> shuffled = plugin.activeDelegates.toList()
        ..shuffle(math.Random(seed));

      final List<TextDelegate> walked = shuffled.toList();
      TextPlugin.sortInDocumentOrder(walked);
      expect(textsOf(walked), expected);

      final List<TextDelegate> compared = shuffled.toList()..sort(TextPlugin.compareDocumentOrder);
      expect(textsOf(compared), expected);
    }

    // A subset is ordered the same way, and short lists are left alone.
    final subset = <TextDelegate>[
      for (final String text in <String>['T30', 'T07', 'T02', 'T10', 'T05'])
        plugin.activeDelegates.firstWhere((TextDelegate delegate) => delegate.text == text),
    ];
    TextPlugin.sortInDocumentOrder(subset);
    expect(textsOf(subset), <String>['T02', 'T05', 'T07', 'T10', 'T30']);

    final single = <TextDelegate>[plugin.activeDelegates.first];
    TextPlugin.sortInDocumentOrder(single);
    expect(single, hasLength(1));
  });

  testWidgets(
    'TextPlugin.needsOffscreenContent configures OffscreenContentRenderingStrategy in ListView.builder',
    (WidgetTester tester) async {
      final plugin = _EagerToggleTextPlugin();
      addTearDown(plugin.dispose);
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: TextPluginScope(
            plugin: plugin,
            child: Center(
              child: SizedBox(
                height: 200,
                width: 400,
                child: ListView.builder(
                  controller: scrollController,
                  itemExtent: 100.0,
                  itemCount: 30,
                  itemBuilder: (BuildContext context, int index) => Text('Lazy Item $index'),
                ),
              ),
            ),
          ),
        ),
      );

      // With needsOffscreenContent == false (default), only visible + cacheExtent items are mounted (< 30).
      expect(plugin.activeDelegates.length, lessThan(10));
      expect(plugin.activeDelegates.any((TextDelegate d) => d.text == 'Lazy Item 29'), isFalse);

      // Simulate Ctrl+F switching needsOffscreenContent to true on the plugin.
      plugin.needsOffscreenContent = true;
      await tester.pump();

      // All 30 items in the ListView.builder are now rendered and registered!
      expect(plugin.activeDelegates, hasLength(30));
      final TextDelegate lastItem = plugin.activeDelegates.firstWhere(
        (TextDelegate d) => d.text == 'Lazy Item 29',
      );
      expect(lastItem.attached, isTrue);

      // And we can scroll directly to the previously offscreen item 29 via ensureVisible!
      lastItem.ensureVisible(const TextRange(start: 0, end: 12));
      await tester.pumpAndSettle();
      expect(scrollController.offset, greaterThan(2500.0));
    },
  );

  testWidgets(
    'OffscreenContentRenderingStrategy can override policy or bound cacheExtent for a subtree',
    (WidgetTester tester) async {
      final plugin = _EagerToggleTextPlugin()..needsOffscreenContent = true;
      addTearDown(plugin.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: TextPluginScope(
            plugin: plugin,
            child: OffscreenContentRenderingStrategy(
              policy: const OffscreenRenderingPolicy.lazy(),
              child: Center(
                child: SizedBox(
                  height: 200,
                  width: 400,
                  child: ListView.builder(
                    itemExtent: 100.0,
                    itemCount: 30,
                    itemBuilder: (BuildContext context, int index) => Text('OptOut Item $index'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      // Because the inner OffscreenContentRenderingStrategy explicitly sets lazy,
      // offscreen items beyond the normal cache extent remain unmounted even though
      // the enclosing plugin has needsOffscreenContent == true.
      expect(plugin.activeDelegates.length, lessThan(10));
      expect(plugin.activeDelegates.any((TextDelegate d) => d.text == 'OptOut Item 29'), isFalse);

      // Now test OffscreenRenderingPolicy.eager with a custom bounded cacheExtent (600px -> ~8 items).
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: TextPluginScope(
            plugin: plugin,
            child: const OffscreenContentRenderingStrategy(
              policy: OffscreenRenderingPolicy.eager(cacheExtent: ScrollCacheExtent.pixels(600.0)),
              child: Center(
                child: SizedBox(height: 200, width: 400, child: _BoundedListTestWidget()),
              ),
            ),
          ),
        ),
      );

      expect(plugin.activeDelegates.length, greaterThanOrEqualTo(8));
      expect(plugin.activeDelegates.length, lessThan(15));
    },
  );

  testWidgets('TextPluginScope deduplicates by Type and paints in scope order, then list order', (
    WidgetTester tester,
  ) async {
    final paintLog = <String>[];
    final outerSameType = _OuterHighlightPlugin(name: 'outer-v1', paintLog: paintLog);
    final innerSameType = _OuterHighlightPlugin(name: 'inner-v2', paintLog: paintLog);
    final innerOther = _InnerHighlightPlugin(name: 'inner-other', paintLog: paintLog);
    final outermost = _HighlightPlugin(name: 'outermost', paintLog: paintLog);

    Widget build(List<TextPlugin> innerPlugins) {
      return Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(
          plugin: outermost,
          child: TextPluginScope(
            plugin: outerSameType,
            child: TextPluginScope.multiple(
              // A new list is a new scope configuration.
              key: ValueKey<String>(innerPlugins.map((TextPlugin p) => p.hashCode).join(',')),
              plugins: innerPlugins,
              child: const Text('Ordered Text'),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(build(<TextPlugin>[innerSameType, innerOther]));

    // 1. innerSameType overrides outerSameType because both have runtimeType _OuterHighlightPlugin.
    expect(outerSameType.delegates, isEmpty);
    expect(innerSameType.delegates, hasLength(1));

    // 2. The plugin of the outer scope paints first, then the plugins of the
    // inner scope in the order of its list.
    expect(paintLog, <String>[
      'outermost:bg:Ordered Text',
      'inner-v2:bg:Ordered Text',
      'inner-other:bg:Ordered Text',
    ]);

    // 3. The app changes the order by changing the list. The plugin that
    // overrides one of an outer scope is ordered where it is installed, not
    // where the outer one was.
    paintLog.clear();
    await tester.pumpWidget(build(<TextPlugin>[innerOther, innerSameType]));
    expect(paintLog, <String>[
      'outermost:bg:Ordered Text',
      'inner-other:bg:Ordered Text',
      'inner-v2:bg:Ordered Text',
    ]);
  });

  testWidgets('TextPlugin tracks lifecycle and typing updates of EditableText in subtree', (
    WidgetTester tester,
  ) async {
    final plugin = _RecordingTextPlugin();
    final controller = TextEditingController(text: 'Initial Editable');
    addTearDown(controller.dispose);
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextPluginScope(
            plugin: plugin,
            child: EditableText(
              controller: controller,
              focusNode: focusNode,
              style: const TextStyle(),
              cursorColor: Colors.red,
              backgroundCursorColor: Colors.black,
            ),
          ),
        ),
      ),
    );

    expect(plugin.activeDelegates, hasLength(1));
    final TextDelegate delegate = plugin.activeDelegates.single;
    expect(delegate.text, 'Initial Editable');
    expect(plugin.log, contains('plugin:add:Initial Editable'));

    plugin.log.clear();

    // Type new text into controller
    controller.text = 'Updated Editable';
    await tester.pump();

    expect(delegate.text, 'Updated Editable');
    expect(plugin.log, contains('plugin:update:Updated Editable'));

    plugin.log.clear();

    // Unmount widget
    await tester.pumpWidget(const SizedBox.shrink());
    expect(plugin.activeDelegates, isEmpty);
    expect(plugin.log, contains('plugin:remove:Updated Editable'));
  });

  testWidgets('A text field reports no selections through its delegate', (
    WidgetTester tester,
  ) async {
    final plugin = _RecordingTextPlugin();
    final controller = TextEditingController(text: 'Editable text');
    addTearDown(controller.dispose);
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextPluginScope(
            plugin: plugin,
            child: EditableText(
              controller: controller,
              focusNode: focusNode,
              style: const TextStyle(),
              cursorColor: Colors.red,
              backgroundCursorColor: Colors.black,
            ),
          ),
        ),
      ),
    );

    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 8);
    await tester.pump();

    // The field has a selection and paints it itself.
    final RenderEditable renderEditable = tester
        .state<EditableTextState>(find.byType(EditableText))
        .renderEditable;
    expect(renderEditable.selection, const TextSelection(baseOffset: 0, extentOffset: 8));
    // A plugin that paints selection highlights gets nothing to paint here.
    expect(plugin.activeDelegates.single.selections, isEmpty);
  });

  testWidgets(
    'A plugin painter that leaves the canvas unbalanced throws, for Text and EditableText',
    (WidgetTester tester) async {
      final controller = TextEditingController(text: 'Editable');
      addTearDown(controller.dispose);
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      Future<Object?> errorFor({
        required bool editable,
        required void Function(Canvas canvas) paint,
      }) async {
        final plugin = _RecordingTextPlugin();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TextPluginScope(
                plugin: plugin,
                child: editable
                    ? EditableText(
                        controller: controller,
                        focusNode: focusNode,
                        style: const TextStyle(),
                        cursorColor: Colors.red,
                        backgroundCursorColor: Colors.black,
                      )
                    : const Text('Paragraph'),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        plugin.activeDelegates.single.backgroundPainter = _CallbackTextPainter((
          Canvas canvas,
          TextLayout layout,
        ) {
          paint(canvas);
        });
        await tester.pump();
        final Object? error = tester.takeException();
        await tester.pumpWidget(const SizedBox());
        tester.takeException();
        return error;
      }

      // Both kinds of text go through the same check, in TextDelegateHostMixin.
      for (final editable in <bool>[false, true]) {
        Object? error = await errorFor(editable: editable, paint: (Canvas canvas) => canvas.save());
        expect(error, isFlutterError, reason: 'editable: $editable');
        expect(error.toString(), contains('than it called canvas.restore()'));

        error = await errorFor(editable: editable, paint: (Canvas canvas) {});
        expect(error, isNull, reason: 'editable: $editable');
      }
    },
  );

  testWidgets('An obscured EditableText is not registered with any TextPlugin', (
    WidgetTester tester,
  ) async {
    final scopePlugin = _RecordingTextPlugin();
    final explicitPlugin = _RecordingTextPlugin();
    final controller = TextEditingController(text: 'hunter2');
    addTearDown(controller.dispose);
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);

    Widget build({required bool obscureText, List<TextPlugin>? textPlugins}) {
      return Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: TextPluginScope(
            plugin: scopePlugin,
            child: EditableText(
              controller: controller,
              focusNode: focusNode,
              obscureText: obscureText,
              textPlugins: textPlugins,
              style: const TextStyle(),
              cursorColor: const Color(0xFFFF0000),
              backgroundCursorColor: const Color(0xFF000000),
            ),
          ),
        ),
      );
    }

    RenderEditable findRenderEditable() {
      return tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;
    }

    // Obscured from the start: the plugin of the scope never sees the field.
    await tester.pumpWidget(build(obscureText: true));
    expect(findRenderEditable().textPlugins, isNull);
    expect(scopePlugin.activeDelegates, isEmpty);
    expect(scopePlugin.log, isEmpty);

    // Plugins passed to the field directly are skipped as well.
    await tester.pumpWidget(build(obscureText: true, textPlugins: <TextPlugin>[explicitPlugin]));
    expect(findRenderEditable().textPlugins, isNull);
    expect(explicitPlugin.activeDelegates, isEmpty);
    expect(explicitPlugin.log, isEmpty);

    // No longer obscured: the plugin of the scope is told about the field.
    await tester.pumpWidget(build(obscureText: false));
    expect(findRenderEditable().textPlugins, <TextPlugin>[scopePlugin]);
    expect(scopePlugin.activeDelegates, hasLength(1));
    expect(scopePlugin.log, contains('plugin:add:hunter2'));

    // Obscured again: the plugin loses the field.
    scopePlugin.log.clear();
    await tester.pumpWidget(build(obscureText: true));
    expect(findRenderEditable().textPlugins, isNull);
    expect(scopePlugin.activeDelegates, isEmpty);
    expect(scopePlugin.log, hasLength(1));
    expect(scopePlugin.log.single, startsWith('plugin:remove:'));
  });

  testWidgets(
    'SelectableRegion installs _SelectionHighlightTextPlugin and exposes selections and selectionColor on TextDelegate',
    (WidgetTester tester) async {
      final plugin = _RecordingTextPlugin();
      final GlobalKey key = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SelectionArea(
              child: TextPluginScope(
                plugin: plugin,
                child: Column(
                  key: key,
                  children: const <Widget>[
                    Text('Custom Color Paragraph', selectionColor: Color(0xFFFF5722)),
                    Text.rich(
                      TextSpan(
                        children: <InlineSpan>[
                          TextSpan(text: 'Before '),
                          WidgetSpan(child: SizedBox(width: 10, height: 10)),
                          TextSpan(text: ' After'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(plugin.activeDelegates, hasLength(2));
      final TextDelegate firstDelegate = plugin.activeDelegates[0];
      final TextDelegate secondDelegate = plugin.activeDelegates[1];

      // Verify _SelectionHighlightTextPlugin is installed on the RenderParagraph alongside our plugin.
      final RenderParagraph firstParagraph = tester.renderObject<RenderParagraph>(
        find.byType(RichText).first,
      );
      expect(firstParagraph.plainText, firstDelegate.text);
      expect(firstParagraph.textPlugins, hasLength(2));
      expect(
        firstParagraph.textPlugins!.any((TextPlugin p) => p.handlesSelectionHighlight),
        isTrue,
      );

      expect(firstDelegate.selectionColor, const Color(0xFFFF5722));
      expect(firstDelegate.selections, isEmpty);
      expect(secondDelegate.selections, isEmpty);

      // Select all text across the SelectionArea.
      Actions.invoke(
        key.currentContext!,
        const SelectAllTextIntent(SelectionChangedCause.keyboard),
      );
      await tester.pump();

      expect(firstDelegate.selections, <TextSelection>[
        const TextSelection(baseOffset: 0, extentOffset: 22),
      ]);
      // The second paragraph has a WidgetSpan placeholder at index 7, so it has two selectable fragments.
      expect(secondDelegate.selections, <TextSelection>[
        const TextSelection(baseOffset: 0, extentOffset: 7),
        const TextSelection(baseOffset: 8, extentOffset: 14),
      ]);
    },
  );

  testWidgets(
    'TextPluginScope.exclude filters out feature plugins while preserving _SelectionHighlightTextPlugin',
    (WidgetTester tester) async {
      final plugin = _RecordingTextPlugin();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SelectionArea(
              child: TextPluginScope(
                plugin: plugin,
                child: const Column(
                  children: <Widget>[
                    Text('Body Text'),
                    TextPluginScope.exclude(
                      types: <Type>{_RecordingTextPlugin},
                      child: Text('Toolbar Text'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(plugin.activeDelegates, hasLength(1));
      expect(plugin.activeDelegates.single.text, 'Body Text');

      // Toolbar Text excluded _RecordingTextPlugin but still keeps _SelectionHighlightTextPlugin.
      final RenderParagraph toolbarParagraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text('Toolbar Text'), matching: find.byType(RichText)),
      );
      expect(toolbarParagraph.textPlugins, hasLength(1));
      expect(toolbarParagraph.textPlugins!.single.handlesSelectionHighlight, isTrue);
    },
  );

  testWidgets(
    'Lifecycle callbacks run at the end of the layout of the text, and the plugin paints in that frame',
    (WidgetTester tester) async {
      final plugin = _PaintOnCallbackTextPlugin(() {
        final RenderBox text = tester.renderObject<RenderBox>(find.byType(RichText));
        return text.hasSize && !text.debugNeedsLayout;
      });

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: TextPluginScope(plugin: plugin, child: const Text('Hello Geometry')),
        ),
      );

      // One frame: the callback ran at the end of the layout of the text, when
      // the text is still marked as needing layout, and the painter of the
      // plugin painted with the layout.
      expect(plugin.events, <String>['add:laidOut=false', 'paint:Hello Geometry:boxes=1']);
      plugin.events.clear();

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: TextPluginScope(plugin: plugin, child: const Text('Updated Geometry')),
        ),
      );

      expect(plugin.events, <String>['update:laidOut=false', 'paint:Updated Geometry:boxes=1']);
    },
  );

  testWidgets(
    'Custom RenderBox using TextPainter and non-text RenderBox participate via TextDelegateHostMixin',
    (WidgetTester tester) async {
      final plugin = _RecordingTextPlugin();

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: TextPluginScope(
            plugin: plugin,
            child: const Column(
              children: <Widget>[
                CustomBadgeText(label: 'Badge v1', style: TextStyle(fontSize: 16)),
                LabeledColorBox(
                  label: 'Chart Thumbnail',
                  color: Color(0xFF2196F3),
                  boxSize: Size(80, 40),
                ),
              ],
            ),
          ),
        ),
      );

      expect(
        plugin.log,
        containsAll(<String>['plugin:add:Badge v1', 'plugin:add:Chart Thumbnail']),
      );
      expect(plugin.activeDelegates.length, 2);

      final RenderCustomBadgeText badgeRenderObject = tester.renderObject<RenderCustomBadgeText>(
        find.byType(CustomBadgeText),
      );
      expect(badgeRenderObject.label, 'Badge v1');
      expect(badgeRenderObject.style, const TextStyle(fontSize: 16));

      final RenderLabeledColorBox boxRenderObject = tester.renderObject<RenderLabeledColorBox>(
        find.byType(LabeledColorBox),
      );
      expect(boxRenderObject.label, 'Chart Thumbnail');
      expect(boxRenderObject.color, const Color(0xFF2196F3));
      expect(boxRenderObject.boxSize, const Size(80, 40));

      // A painter gets the geometry that the host render object reports.
      List<TextBox>? badgeBoxes;
      List<TextBox>? boxWidgetBoxes;
      plugin.activeDelegates[0].backgroundPainter = _CallbackTextPainter((
        Canvas canvas,
        TextLayout layout,
      ) {
        badgeBoxes = layout.getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 5),
        );
      });
      plugin.activeDelegates[1].backgroundPainter = _CallbackTextPainter((
        Canvas canvas,
        TextLayout layout,
      ) {
        boxWidgetBoxes = layout.getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 5),
        );
      });
      await tester.pump();
      expect(badgeBoxes, isNotEmpty);
      expect(boxWidgetBoxes!.length, 1);
      expect(boxWidgetBoxes!.single.toRect(), const Rect.fromLTWH(0, 0, 80, 40));

      plugin.log.clear();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: TextPluginScope(
            plugin: plugin,
            child: const Column(
              children: <Widget>[
                CustomBadgeText(label: 'Badge v2', style: TextStyle(fontSize: 16)),
                LabeledColorBox(
                  label: 'Updated Thumbnail',
                  color: Color(0xFF2196F3),
                  boxSize: Size(80, 40),
                ),
              ],
            ),
          ),
        ),
      );

      expect(
        plugin.log,
        containsAll(<String>['plugin:update:Badge v2', 'plugin:update:Updated Thumbnail']),
      );
    },
  );

  // A minimal stack of pages: a Navigator below the scope, so that the scope
  // sees the texts of every route.
  Widget buildNavigatorUnderScope({
    required GlobalKey<NavigatorState> navigatorKey,
    required TextPlugin plugin,
    required Widget firstPage,
  }) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: TextPluginScope(
        plugin: plugin,
        child: Navigator(
          key: navigatorKey,
          onGenerateRoute: (RouteSettings settings) {
            return PageRouteBuilder<void>(
              pageBuilder: (BuildContext context, Animation<double> a, Animation<double> b) {
                return firstPage;
              },
            );
          },
        ),
      ),
    );
  }

  List<String> textsOf(_RecordingTextPlugin plugin) {
    return plugin.activeDelegates.map((TextDelegate delegate) => delegate.text).toList()..sort();
  }

  testWidgets('Text in a route covered by an opaque route is not given to plugins', (
    WidgetTester tester,
  ) async {
    final plugin = _RecordingTextPlugin();
    final navigatorKey = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      buildNavigatorUnderScope(
        navigatorKey: navigatorKey,
        plugin: plugin,
        firstPage: const Text('First page'),
      ),
    );
    expect(textsOf(plugin), <String>['First page']);

    navigatorKey.currentState!.push(
      PageRouteBuilder<void>(
        pageBuilder: (BuildContext context, Animation<double> a, Animation<double> b) {
          return const Text('Second page');
        },
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // During the transition both routes are on stage.
    expect(textsOf(plugin), <String>['First page', 'Second page']);

    await tester.pumpAndSettle();
    // The first route is still mounted, and its text is taken from the plugin.
    expect(find.text('First page', skipOffstage: false), findsOneWidget);
    expect(textsOf(plugin), <String>['Second page']);
    expect(plugin.log, contains('plugin:remove:First page'));

    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    // Uncovered again: the text is given back, with a valid layout.
    expect(textsOf(plugin), <String>['First page']);
    expect(tester.renderObject<RenderBox>(find.text('First page')).hasSize, isTrue);
  });

  testWidgets('Text in a route below a non-opaque route stays with its plugins', (
    WidgetTester tester,
  ) async {
    final plugin = _RecordingTextPlugin();
    final navigatorKey = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      buildNavigatorUnderScope(
        navigatorKey: navigatorKey,
        plugin: plugin,
        firstPage: const Text('First page'),
      ),
    );

    navigatorKey.currentState!.push(
      PageRouteBuilder<void>(
        opaque: false,
        pageBuilder: (BuildContext context, Animation<double> a, Animation<double> b) {
          return const Text('Dialog');
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(textsOf(plugin), <String>['Dialog', 'First page']);
    expect(plugin.log, isNot(contains('plugin:remove:First page')));
  });

  testWidgets('A TextPluginScope inside a covered route does not install its plugins', (
    WidgetTester tester,
  ) async {
    final outer = _RecordingTextPlugin();
    final inner = _InnerRecordingTextPlugin();
    final navigatorKey = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      buildNavigatorUnderScope(
        navigatorKey: navigatorKey,
        plugin: outer,
        firstPage: TextPluginScope(plugin: inner, child: const Text('First page')),
      ),
    );
    expect(textsOf(outer), <String>['First page']);
    expect(textsOf(inner), <String>['First page']);

    navigatorKey.currentState!.push(
      PageRouteBuilder<void>(
        pageBuilder: (BuildContext context, Animation<double> a, Animation<double> b) {
          return const Text('Second page');
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(textsOf(outer), <String>['Second page']);
    expect(textsOf(inner), isEmpty);

    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(textsOf(outer), <String>['First page']);
    expect(textsOf(inner), <String>['First page']);
  });

  testWidgets('A plugin that dirties layout in a lifecycle callback gets a clear error', (
    WidgetTester tester,
  ) async {
    Future<Object?> errorFor(void Function(TextDelegate delegate) action) async {
      final plugin = _CallbackActionTextPlugin();
      final text = ValueNotifier<String>('before');
      addTearDown(text.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: <Widget>[
              const SizedBox(key: Key('sibling'), height: 10),
              TextPluginScope(
                plugin: plugin,
                child: ValueListenableBuilder<String>(
                  valueListenable: text,
                  builder: (BuildContext context, String value, Widget? child) => Text(value),
                ),
              ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);

      // The next time the text changes, run the action in the callback.
      plugin.onUpdate = action;
      text.value = 'after';
      await tester.pump();
      expect(plugin.onUpdate, isNull, reason: 'the callback should have run');
      final Object? error = tester.takeException();

      // Leave a clean tree for the next case.
      await tester.pumpWidget(const SizedBox());
      tester.takeException();
      return error;
    }

    // Marking the text itself as needing layout.
    Object? error = await errorFor((TextDelegate delegate) {
      tester.renderObject(find.byType(RichText)).markNeedsLayout();
    });
    expect(error, isFlutterError);
    expect((error! as FlutterError).message, contains('was mutated in its own performLayout'));
    expect(error.toString(), contains('RenderParagraph'));

    // Marking another render object of the same tree as needing layout.
    error = await errorFor((TextDelegate delegate) {
      tester.renderObject(find.byKey(const Key('sibling'))).markNeedsLayout();
    });
    expect(error, isFlutterError);
    expect(
      (error! as FlutterError).message,
      contains('was mutated in RenderParagraph.performLayout'),
    );

    // What a plugin is allowed to do: set a painter, repaint.
    error = await errorFor((TextDelegate delegate) {
      delegate.backgroundPainter = _CallbackTextPainter((Canvas canvas, TextLayout layout) {});
      delegate.rebuildPainters();
    });
    expect(error, isNull);
  });

  testWidgets('A scroll requested in a lifecycle callback runs after the frame', (
    WidgetTester tester,
  ) async {
    // Scrolls to the text from inside didUpdateText, with no animation.
    Future<void> scrollFromCallback({required bool lazyList}) async {
      final plugin = _CallbackActionTextPlugin();
      final text = ValueNotifier<String>('before');
      addTearDown(text.dispose);
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final children = <Widget>[
        const SizedBox(height: 2000),
        ValueListenableBuilder<String>(
          valueListenable: text,
          builder: (BuildContext context, String value, Widget? child) => Text(value),
        ),
      ];

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: TextPluginScope(
            plugin: plugin,
            child: lazyList
                // A sliver viewport lays out again when its offset changes, so
                // scrolling it in the callback itself would be an error.
                ? ListView(controller: scrollController, cacheExtent: 5000, children: children)
                : SingleChildScrollView(
                    controller: scrollController,
                    child: Column(children: children),
                  ),
          ),
        ),
      );
      expect(scrollController.offset, 0.0);

      double? offsetInCallback;
      plugin.onUpdate = (TextDelegate delegate) {
        delegate.ensureVisible(const TextRange(start: 0, end: 1));
        offsetInCallback = scrollController.offset;
      };
      text.value = 'jump now';
      await tester.pump();
      expect(plugin.onUpdate, isNull, reason: 'the callback should have run');
      expect(tester.takeException(), isNull);
      // Nothing moved inside the callback. The scroll ran at the end of the
      // frame and asked for another frame.
      expect(offsetInCallback, 0.0);
      expect(scrollController.offset, greaterThan(0.0));
      expect(tester.binding.hasScheduledFrame, isTrue);

      // The next frame shows the text.
      await tester.pump();
      expect(tester.takeException(), isNull);
      final Rect textRect = tester.getRect(find.text('jump now'));
      expect(textRect.top, greaterThanOrEqualTo(0.0));
      expect(textRect.bottom, lessThanOrEqualTo(600.0));

      await tester.pumpWidget(const SizedBox());
    }

    await scrollFromCallback(lazyList: true);
    await scrollFromCallback(lazyList: false);
  });

  testWidgets('A scroll requested outside a frame happens right away', (WidgetTester tester) async {
    final plugin = _RecordingTextPlugin();
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(
          plugin: plugin,
          child: ListView(
            controller: scrollController,
            cacheExtent: 5000,
            children: const <Widget>[SizedBox(height: 2000), Text('target')],
          ),
        ),
      ),
    );
    expect(scrollController.offset, 0.0);

    plugin.activeDelegates.single.ensureVisible(const TextRange(start: 0, end: 1));
    expect(scrollController.offset, greaterThan(0.0));
  });

  testWidgets('Layout can be dirtied after the frame that ran the lifecycle callback', (
    WidgetTester tester,
  ) async {
    final plugin = _CallbackActionTextPlugin();
    final text = ValueNotifier<String>('before');
    addTearDown(text.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextPluginScope(
          plugin: plugin,
          child: ValueListenableBuilder<String>(
            valueListenable: text,
            builder: (BuildContext context, String value, Widget? child) => Text(value),
          ),
        ),
      ),
    );

    var ranAfterFrame = false;
    plugin.onUpdate = (TextDelegate delegate) {
      // The pattern a plugin uses when it has to change layout.
      SchedulerBinding.instance.addPostFrameCallback((Duration timeStamp) {
        tester.renderObject(find.byType(RichText)).markNeedsLayout();
        ranAfterFrame = true;
      });
    };
    text.value = 'after';
    await tester.pump();
    expect(ranAfterFrame, isTrue);
    expect(tester.takeException(), isNull);

    // The next frame lays the text out again without an error.
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.renderObject(find.text('after')).debugNeedsLayout, isFalse);
  });
}

class CustomBadgeText extends LeafRenderObjectWidget {
  const CustomBadgeText({super.key, required this.label, required this.style, this.textPlugins});

  final String label;
  final TextStyle style;
  final List<TextPlugin>? textPlugins;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return RenderCustomBadgeText(
      label: label,
      style: style,
      textDirection: Directionality.of(context),
      textPlugins: textPlugins ?? TextPluginScope.maybeOf(context),
    );
  }

  @override
  void updateRenderObject(BuildContext context, RenderCustomBadgeText renderObject) {
    renderObject
      ..label = label
      ..style = style
      ..textDirection = Directionality.of(context)
      ..textPlugins = textPlugins ?? TextPluginScope.maybeOf(context);
  }
}

class RenderCustomBadgeText extends RenderBox with TextDelegateHostMixin {
  RenderCustomBadgeText({
    required String label,
    required TextStyle style,
    required TextDirection textDirection,
    List<TextPlugin>? textPlugins,
  }) : _label = label,
       _style = style,
       _textDirection = textDirection,
       _textPainter = TextPainter(
         text: TextSpan(text: label, style: style),
         textDirection: textDirection,
       ) {
    this.textPlugins = textPlugins;
  }

  final TextPainter _textPainter;

  String get label => _label;
  String _label;
  set label(String value) {
    if (_label == value) {
      return;
    }
    _label = value;
    _textPainter.text = TextSpan(text: _label, style: _style);
    markNeedsTextDelegateUpdate();
    markNeedsLayout();
  }

  TextStyle get style => _style;
  TextStyle _style;
  set style(TextStyle value) {
    if (_style == value) {
      return;
    }
    _style = value;
    _textPainter.text = TextSpan(text: _label, style: _style);
    markNeedsLayout();
  }

  @override
  TextDirection get textDirection => _textDirection;
  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) {
      return;
    }
    _textDirection = value;
    _textPainter.textDirection = value;
    markNeedsLayout();
  }

  @override
  String get plainText => _textPainter.plainText;

  @override
  InlineSpan get textSpan => _textPainter.text!;

  @override
  List<TextBox> getBoxesForSelection(
    TextSelection selection, {
    ui.BoxHeightStyle boxHeightStyle = ui.BoxHeightStyle.tight,
    ui.BoxWidthStyle boxWidthStyle = ui.BoxWidthStyle.tight,
  }) {
    return _textPainter.getBoxesForSelection(
      selection,
      boxHeightStyle: boxHeightStyle,
      boxWidthStyle: boxWidthStyle,
    );
  }

  @override
  TextPosition getPositionForOffset(Offset offset) => _textPainter.getPositionForOffset(offset);

  @override
  TextRange getWordBoundary(TextPosition position) => _textPainter.getWordBoundary(position);

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void performLayout() {
    _textPainter.layout(maxWidth: constraints.maxWidth);
    size = constraints.constrain(_textPainter.size);
    flushTextPluginCallbacksAfterLayout();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    paintTextPluginBackgrounds(context, offset);
    _textPainter.paint(context.canvas, offset);
    paintTextPluginForegrounds(context, offset);
  }

  @override
  void dispose() {
    _textPainter.dispose();
    super.dispose();
  }
}

class LabeledColorBox extends LeafRenderObjectWidget {
  const LabeledColorBox({
    super.key,
    required this.label,
    required this.color,
    this.boxSize = const Size(100, 48),
    this.textPlugins,
  });

  final String label;
  final Color color;
  final Size boxSize;
  final List<TextPlugin>? textPlugins;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return RenderLabeledColorBox(
      label: label,
      color: color,
      boxSize: boxSize,
      textDirection: Directionality.of(context),
      textPlugins: textPlugins ?? TextPluginScope.maybeOf(context),
    );
  }

  @override
  void updateRenderObject(BuildContext context, RenderLabeledColorBox renderObject) {
    renderObject
      ..label = label
      ..color = color
      ..boxSize = boxSize
      ..textDirection = Directionality.of(context)
      ..textPlugins = textPlugins ?? TextPluginScope.maybeOf(context);
  }
}

class RenderLabeledColorBox extends RenderBox with TextDelegateHostMixin {
  RenderLabeledColorBox({
    required String label,
    required Color color,
    required Size boxSize,
    required TextDirection textDirection,
    List<TextPlugin>? textPlugins,
  }) {
    this.label = label;
    this.color = color;
    this.boxSize = boxSize;
    this.textDirection = textDirection;
    this.textPlugins = textPlugins;
  }

  String get label => _label;
  String _label = '';
  set label(String value) {
    if (_label == value) {
      return;
    }
    _label = value;
    markNeedsTextDelegateUpdate();
    markNeedsPaint();
  }

  Color get color => _color;
  Color _color = const Color(0x00000000);
  set color(Color value) {
    if (_color == value) {
      return;
    }
    _color = value;
    markNeedsPaint();
  }

  Size get boxSize => _boxSize;
  Size _boxSize = Size.zero;
  set boxSize(Size value) {
    if (_boxSize == value) {
      return;
    }
    _boxSize = value;
    markNeedsLayout();
  }

  @override
  TextDirection get textDirection => _textDirection;
  TextDirection _textDirection = TextDirection.ltr;
  set textDirection(TextDirection value) {
    if (_textDirection == value) {
      return;
    }
    _textDirection = value;
    markNeedsPaint();
  }

  @override
  String get plainText => _label;

  @override
  List<TextBox> getBoxesForSelection(
    TextSelection selection, {
    ui.BoxHeightStyle boxHeightStyle = ui.BoxHeightStyle.tight,
    ui.BoxWidthStyle boxWidthStyle = ui.BoxWidthStyle.tight,
  }) {
    if (!selection.isValid || selection.isCollapsed) {
      return const <TextBox>[];
    }
    final int start = selection.start.clamp(0, _label.length);
    final int end = selection.end.clamp(0, _label.length);
    if (start >= end) {
      return const <TextBox>[];
    }
    return <TextBox>[TextBox.fromLTRBD(0, 0, size.width, size.height, textDirection)];
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void performLayout() {
    size = constraints.constrain(_boxSize);
    flushTextPluginCallbacksAfterLayout();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    paintTextPluginBackgrounds(context, offset);
    context.canvas.drawRect(offset & size, Paint()..color = _color);
    paintTextPluginForegrounds(context, offset);
  }
}

class _BoundedListTestWidget extends StatelessWidget {
  const _BoundedListTestWidget();

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      itemExtent: 100.0,
      itemCount: 30,
      itemBuilder: (BuildContext context, int index) => Text('Bounded Item $index'),
    );
  }
}

/// Sets a painter in its callbacks, and records when they and the painter run.
class _PaintOnCallbackTextPlugin extends TextPlugin with _ReturnsPushedPainters {
  _PaintOnCallbackTextPlugin(this.isTextLaidOut);

  /// Whether the text has a layout. The delegate does not say, so the test
  /// looks at the render object.
  final bool Function() isTextLaidOut;
  final List<String> events = <String>[];

  void _setPainter(String hook, TextDelegate delegate) {
    events.add('$hook:laidOut=${isTextLaidOut()}');
    delegate.backgroundPainter = _CallbackTextPainter((Canvas canvas, TextLayout layout) {
      final List<TextBox> boxes = layout.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: delegate.text.length),
      );
      events.add('paint:${delegate.text}:boxes=${boxes.length}');
    });
  }

  @override
  void didAddText(TextDelegate delegate) => _setPainter('add', delegate);

  @override
  void didUpdateText(TextDelegate delegate) => _setPainter('update', delegate);
}

/// Paints a color behind its texts, and counts how often it is asked.
class _ColorPlugin extends TextPlugin {
  final List<TextDelegate> delegates = <TextDelegate>[];
  Color? color = const Color(0xFFFF0000);
  int buildCount = 0;
  bool rebuildWhileBuilding = false;

  @override
  void didAddText(TextDelegate delegate) => delegates.add(delegate);

  @override
  void didRemoveText(TextDelegate delegate) => delegates.remove(delegate);

  @override
  TextPluginPainter? buildBackgroundPainter(TextDelegate delegate) {
    buildCount += 1;
    if (rebuildWhileBuilding) {
      delegate.rebuildPainters();
    }
    return color == null ? null : _ColorPainter(color!);
  }
}

class _ColorPainter extends TextPluginPainter {
  _ColorPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, TextLayout layout) {
    canvas.drawRect(Offset.zero & layout.size, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ColorPainter oldPainter) => oldPainter.color != color;
}

/// Orders its texts inside [didAddText], with both document order APIs.
class _OrderRecordingTextPlugin extends TextPlugin with _ReturnsPushedPainters {
  final List<TextDelegate> _delegates = <TextDelegate>[];
  final List<String> addedTexts = <String>[];
  List<String> orderByCompareTo = <String>[];
  List<String> orderBySort = <String>[];

  @override
  void didAddText(TextDelegate delegate) {
    _delegates.add(delegate);
    addedTexts.add(delegate.text);
    final byCompareTo = <TextDelegate>[..._delegates]..sort(TextPlugin.compareDocumentOrder);
    orderByCompareTo = <String>[for (final TextDelegate d in byCompareTo) d.text];
    final bySort = <TextDelegate>[..._delegates];
    TextPlugin.sortInDocumentOrder(bySort);
    orderBySort = <String>[for (final TextDelegate d in bySort) d.text];
  }

  @override
  void didRemoveText(TextDelegate delegate) {
    _delegates.remove(delegate);
  }
}

class _EagerToggleTextPlugin extends TextPlugin with _ReturnsPushedPainters, ChangeNotifier {
  final List<TextDelegate> activeDelegates = <TextDelegate>[];

  bool _needsOffscreenContent = false;
  @override
  bool get needsOffscreenContent => _needsOffscreenContent;
  set needsOffscreenContent(bool value) {
    if (_needsOffscreenContent == value) {
      return;
    }
    _needsOffscreenContent = value;
    notifyListeners();
  }

  @override
  void didAddText(TextDelegate delegate) {
    activeDelegates.add(delegate);
  }

  @override
  void didRemoveText(TextDelegate delegate) {
    activeDelegates.remove(delegate);
  }
}
