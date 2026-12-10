// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// The corner cases of the text plugin design (RFC 170, Sections 7 and 9),
// tested on the inline-span prototype with the render object building the
// span, which is the proposed design.
//
// A test whose name starts with "GAP" records something that does not work.
// It passes as long as the gap is there, and fails when the gap is closed.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const Color _yellow = Color(0xFFFFFF00);
const Color _red = Color(0xFFFF0000);
const Color _blue = Color(0xFF0000FF);

/// Highlights every occurrence of [word], and records what it is told.
class _WordPlugin extends TextPlugin {
  _WordPlugin(this.word, {this.color = _yellow});

  String word;
  final Color color;
  final List<String> log = <String>[];
  final Set<TextDelegate> delegates = <TextDelegate>{};

  @override
  void didAddText(TextDelegate delegate) {
    delegates.add(delegate);
    log.add('add:${delegate.text}');
  }

  @override
  void didUpdateText(TextDelegate delegate) {
    log.add('update:${delegate.text}');
  }

  @override
  void didRemoveText(TextDelegate delegate) {
    delegates.remove(delegate);
    log.add('remove:${delegate.text}');
  }

  @override
  List<TextSpanDecoration> buildDecorations(TextDelegate delegate) {
    if (word.isEmpty) {
      return const <TextSpanDecoration>[];
    }
    return <TextSpanDecoration>[
      for (final Match match in word.allMatches(delegate.text))
        TextSpanDecoration(
          range: TextRange(start: match.start, end: match.end),
          style: TextStyle(backgroundColor: color),
        ),
    ];
  }

  TextDelegate delegateOf(String text) =>
      delegates.firstWhere((TextDelegate delegate) => delegate.text == text);

  List<String> get texts => delegates.map((TextDelegate d) => d.text).toList()..sort();

  List<String> get lifecycle => log.where((String entry) => !entry.startsWith('update:')).toList();
}

class _OtherWordPlugin extends _WordPlugin {
  _OtherWordPlugin(super.word, {super.color});
}

/// Records the texts it is given. It does not ask for offscreen content: a
/// plugin cannot, the app does.
class _OffscreenPlugin extends TextPlugin {
  final Set<TextDelegate> delegates = <TextDelegate>{};

  @override
  void didAddText(TextDelegate delegate) => delegates.add(delegate);

  @override
  void didRemoveText(TextDelegate delegate) => delegates.remove(delegate);
}

/// Asks for its decorations again while it builds them, which is a bug.
class _MarksWhileBuildingPlugin extends TextPlugin {
  bool mark = false;
  final Set<TextDelegate> delegates = <TextDelegate>{};

  @override
  void didAddText(TextDelegate delegate) => delegates.add(delegate);

  @override
  void didRemoveText(TextDelegate delegate) => delegates.remove(delegate);

  @override
  List<TextSpanDecoration> buildDecorations(TextDelegate delegate) {
    if (mark) {
      delegate.markNeedsDecoration();
    }
    return const <TextSpanDecoration>[];
  }
}

/// Asks for its decorations from the lifecycle callbacks, which is not needed
/// and does nothing.
class _MarksInCallbacksPlugin extends TextPlugin {
  final List<String> log = <String>[];

  @override
  void didAddText(TextDelegate delegate) {
    log.add('add');
    delegate.markNeedsDecoration();
  }

  @override
  void didUpdateText(TextDelegate delegate) {
    log.add('update');
    delegate.markNeedsDecoration();
  }

  @override
  List<TextSpanDecoration> buildDecorations(TextDelegate delegate) {
    log.add('build');
    return const <TextSpanDecoration>[];
  }
}

/// Asks to scroll to a text from inside its own didAddText.
class _ScrollInCallbackPlugin extends TextPlugin {
  @override
  void didAddText(TextDelegate delegate) {
    if (delegate.text == 'item 40') {
      delegate.ensureVisible(const TextRange(start: 0, end: 4));
    }
  }
}

/// The texts of the leaf spans that have [color] as background.
List<String> _highlighted(InlineSpan root, [Color color = _yellow]) {
  final out = <String>[];
  void visit(InlineSpan span, Color? inherited) {
    if (span is TextSpan) {
      final Color? background = span.style?.backgroundColor ?? inherited;
      if (span.text != null && background == color) {
        out.add(span.text!);
      }
      span.children?.forEach((InlineSpan child) => visit(child, background));
    }
  }

  visit(root, null);
  return out;
}

RenderParagraph _paragraph(WidgetTester tester, String text) {
  return tester.renderObject<RenderParagraph>(
    find.byWidgetPredicate(
      (Widget widget) =>
          widget is RichText && widget.text.toPlainText(includeSemanticsLabels: false) == text,
      skipOffstage: false,
    ),
  );
}

List<String> _highlightedIn(WidgetTester tester, String text, [Color color = _yellow]) {
  return _highlighted(_paragraph(tester, text).debugDecoratedText, color);
}

Widget _app(Widget child) {
  return Directionality(textDirection: TextDirection.ltr, child: child);
}

void main() {
  setUp(() {
    debugDefaultTextDecorationLayer = TextDecorationLayer.render;
  });

  group('inline widgets and offsets (9.2)', () {
    testWidgets('an offset in delegate.text is an offset in the text that is laid out', (
      WidgetTester tester,
    ) async {
      final plugin = _WordPlugin('GOOG');
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: const Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(text: 'Buy '),
                  WidgetSpan(child: Text('inner GOOG')),
                  TextSpan(text: ' GOOG', semanticsLabel: 'Alphabet'),
                  TextSpan(text: ' today'),
                ],
              ),
            ),
          ),
        ),
      );
      const outer = 'Buy \uFFFC GOOG today';
      // The inline widget is one character. The semantics label is not used.
      // The text inside the inline widget is a text of its own.
      expect(plugin.texts, <String>[outer, 'inner GOOG']);
      final TextDelegate delegate = plugin.delegateOf(outer);
      // The inline widget is one U+FFFC character of the text.
      expect(delegate.text.indexOf('\uFFFC'), 4);
      // The span with the label is split like any other: only the match is
      // highlighted, not the space before it.
      expect(_highlightedIn(tester, outer), <String>['GOOG']);
      expect(_highlightedIn(tester, 'inner GOOG'), <String>['GOOG']);
      // The plain text that is laid out is the plain text of the app.
      expect(
        _paragraph(tester, outer).debugDecoratedText.toPlainText(includeSemanticsLabels: false),
        outer,
      );
    });

    testWidgets('a range over an inline widget keeps the widget', (WidgetTester tester) async {
      final plugin = _WordPlugin('y \uFFFC G');
      const widgetSpan = WidgetSpan(child: SizedBox(width: 10, height: 10));
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: const Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(text: 'Buy '),
                  widgetSpan,
                  TextSpan(text: ' GOOG'),
                ],
              ),
            ),
          ),
        ),
      );
      const text = 'Buy \uFFFC GOOG';
      expect(_highlightedIn(tester, text), <String>['y ', ' G']);
      final spans = <InlineSpan>[];
      _paragraph(tester, text).debugDecoratedText.visitChildren((InlineSpan span) {
        spans.add(span);
        return true;
      });
      expect(spans.whereType<WidgetSpan>().single, same(widgetSpan));
      expect(tester.getSize(find.byType(SizedBox)), const Size(10, 10));
    });
  });

  group('a span with a semantics label (3.6)', () {
    testWidgets('a highlight on a part of it does not change the semantics tree', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      final plugin = _WordPlugin('');
      const text = 'Buy GOOG now';
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: const Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(text: 'Buy '),
                  TextSpan(text: 'GOOG', semanticsLabel: 'Alphabet'),
                  TextSpan(text: ' now'),
                ],
              ),
            ),
          ),
        ),
      );
      String describe() =>
          tester.getSemantics(find.byType(RichText)).toStringDeep().replaceAll(RegExp(r'#\d+'), '');
      final String none = describe();
      expect(none, contains('Buy Alphabet now'));

      // A part of the labelled span: "GO".
      plugin.word = 'GO';
      plugin.delegateOf(text).markNeedsDecoration();
      await tester.pump();
      expect(_highlightedIn(tester, text), <String>['GO']);
      expect(describe(), none);

      // A range that starts before the labelled span and ends in it.
      plugin.word = 'y GOO';
      plugin.delegateOf(text).markNeedsDecoration();
      await tester.pump();
      expect(_highlightedIn(tester, text), <String>['y ', 'GOO']);
      expect(describe(), none);
      handle.dispose();
    });
  });

  group('truncated text (9.3)', () {
    testWidgets('a match across the ellipsis and one behind it', (WidgetTester tester) async {
      final plugin = _WordPlugin('');
      const text = 'one two three four five six seven eight nine ten';
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: const Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 150,
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10),
                ),
              ),
            ),
          ),
        ),
      );
      final RenderParagraph paragraph = _paragraph(tester, text);
      final Size before = paragraph.size;
      // 150 px at 10 px a character: the text is cut after about 14
      // characters. "three four" starts before that and ends after it.
      plugin.word = 'three four';
      plugin.delegateOf(text).markNeedsDecoration();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_highlightedIn(tester, text), <String>['three four']);
      expect(paragraph.size, before);
      expect(paragraph.debugDecoratedText.toPlainText(), text);

      // The plugin still sees all of the text, and finds a match that is not
      // shown at all.
      expect(plugin.delegateOf(text).text, text);
      plugin.word = 'nine';
      plugin.delegateOf(text).markNeedsDecoration();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_highlightedIn(tester, text), <String>['nine']);
      expect(paragraph.size, before);
    });
  });

  group('a plugin list that changes (9.4)', () {
    testWidgets('only the plugin that is added or removed is told', (WidgetTester tester) async {
      final a = _WordPlugin('hello');
      final b = _OtherWordPlugin('world', color: _red);
      final c = _OffscreenPlugin();
      Widget build(List<TextPlugin> plugins) {
        return _app(TextPluginScope.multiple(plugins: plugins, child: const Text('hello world')));
      }

      await tester.pumpWidget(build(<TextPlugin>[a, b, c]));
      expect(a.lifecycle, <String>['add:hello world']);
      expect(b.lifecycle, <String>['add:hello world']);
      expect(c.delegates, hasLength(1));
      final TextDelegate delegateOfA = a.delegates.single;

      await tester.pumpWidget(build(<TextPlugin>[a, b]));
      expect(a.lifecycle, <String>['add:hello world']);
      expect(b.lifecycle, <String>['add:hello world']);
      expect(c.delegates, isEmpty);
      expect(a.delegates.single, same(delegateOfA));
      expect(_highlightedIn(tester, 'hello world'), <String>['hello']);
      expect(_highlightedIn(tester, 'hello world', _red), <String>['world']);

      // Another order: nobody is added or removed.
      await tester.pumpWidget(build(<TextPlugin>[b, a]));
      expect(a.lifecycle, <String>['add:hello world']);
      expect(b.lifecycle, <String>['add:hello world']);
      expect(a.delegates.single, same(delegateOfA));

      await tester.pumpWidget(build(<TextPlugin>[b]));
      expect(a.lifecycle, <String>['add:hello world', 'remove:hello world']);
      expect(b.lifecycle, <String>['add:hello world']);
      expect(_highlightedIn(tester, 'hello world'), isEmpty);
      expect(_highlightedIn(tester, 'hello world', _red), <String>['world']);
    });
  });

  group('the same plugin twice (9.5)', () {
    testWidgets('a plugin of an inner scope replaces one of the same type', (
      WidgetTester tester,
    ) async {
      final outer = _WordPlugin('text');
      final inner = _WordPlugin('text', color: _red);
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: outer,
            child: Column(
              children: <Widget>[
                const Text('outer text'),
                TextPluginScope(plugin: inner, child: const Text('inner text')),
              ],
            ),
          ),
        ),
      );
      expect(outer.texts, <String>['outer text']);
      expect(inner.texts, <String>['inner text']);
      expect(_highlightedIn(tester, 'outer text'), <String>['text']);
      expect(_highlightedIn(tester, 'inner text'), isEmpty);
      expect(_highlightedIn(tester, 'inner text', _red), <String>['text']);
    });

    testWidgets('the same instance twice in a list is used once', (WidgetTester tester) async {
      final plugin = _WordPlugin('hello');
      await tester.pumpWidget(
        _app(
          TextPluginScope.multiple(
            plugins: <TextPlugin>[plugin, plugin],
            child: const Text('hello world'),
          ),
        ),
      );
      expect(plugin.lifecycle, <String>['add:hello world']);
      expect(_highlightedIn(tester, 'hello world'), <String>['hello']);
    });

    testWidgets('exclude removes the exact type only', (WidgetTester tester) async {
      final base = _WordPlugin('hello');
      final sub = _OtherWordPlugin('world', color: _red);
      await tester.pumpWidget(
        _app(
          TextPluginScope.multiple(
            plugins: <TextPlugin>[base, sub],
            child: const TextPluginScope.exclude(
              types: <Type>{_WordPlugin},
              child: Text('hello world'),
            ),
          ),
        ),
      );
      expect(base.delegates, isEmpty);
      expect(sub.texts, <String>['hello world']);
    });
  });

  group('text in the chrome of an app (9.6)', () {
    testWidgets('an Icon is not given to plugins', (WidgetTester tester) async {
      final plugin = _WordPlugin('');
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: const Row(
              children: <Widget>[
                Icon(IconData(0xe145, fontFamily: 'MaterialIcons')),
                Text('Add'),
              ],
            ),
          ),
        ),
      );
      // The glyph of the icon is a private-use character in a RichText. The
      // icon opts out, so the plugin does not get it as a text.
      expect(plugin.texts, <String>['Add']);
    });
  });

  group('lazy lists (9.7)', () {
    testWidgets('a plugin is told about the items that arrive and leave', (
      WidgetTester tester,
    ) async {
      final plugin = _WordPlugin('');
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: ListView.builder(
              controller: controller,
              itemCount: 1000,
              itemExtent: 100,
              itemBuilder: (BuildContext context, int index) => Text('item $index'),
            ),
          ),
        ),
      );
      // 600 px of viewport and 250 px of cache: 9 items.
      expect(plugin.delegates, hasLength(9));
      expect(plugin.texts, contains('item 0'));

      controller.jumpTo(50000);
      await tester.pump();
      expect(plugin.texts, contains('item 500'));
      expect(plugin.texts, isNot(contains('item 0')));
      expect(plugin.log, contains('remove:item 0'));
      // The number of texts that the plugin holds follows what is mounted.
      expect(plugin.delegates.length, lessThan(15));
      for (final TextDelegate delegate in plugin.delegates) {
        expect(delegate.attached, isTrue);
      }
    });
  });

  group('document order (7.7)', () {
    Future<List<String>> orderOf(WidgetTester tester, _WordPlugin plugin) async {
      final List<TextDelegate> sorted = plugin.delegates.toList()..shuffle();
      TextPlugin.sortInDocumentOrder(sorted);
      final List<TextDelegate> compared = plugin.delegates.toList()
        ..shuffle()
        ..sort(TextPlugin.compareDocumentOrder);
      final List<String> texts = sorted.map((TextDelegate d) => d.text).toList();
      // The two helpers agree.
      expect(compared.map((TextDelegate d) => d.text).toList(), texts);
      return texts;
    }

    testWidgets('columns side by side are read one after the other', (WidgetTester tester) async {
      final plugin = _WordPlugin('');
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: const Row(
              children: <Widget>[
                Column(children: <Widget>[Text('a1'), Text('a2')]),
                Column(children: <Widget>[Text('b1'), Text('b2')]),
              ],
            ),
          ),
        ),
      );
      expect(await orderOf(tester, plugin), <String>['a1', 'a2', 'b1', 'b2']);
    });

    testWidgets('a reversed list is ordered top to bottom', (WidgetTester tester) async {
      final plugin = _WordPlugin('');
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: ListView(
              reverse: true,
              children: const <Widget>[
                SizedBox(height: 50, child: Text('first child')),
                SizedBox(height: 50, child: Text('second child')),
                SizedBox(height: 50, child: Text('third child')),
              ],
            ),
          ),
        ),
      );
      // On screen the first child is at the bottom.
      expect(
        tester.getTopLeft(find.text('first child')).dy,
        greaterThan(tester.getTopLeft(find.text('third child')).dy),
      );
      // The list says that it is read from its last child to its first.
      expect(await orderOf(tester, plugin), <String>['third child', 'second child', 'first child']);
    });

    testWidgets('a column that lays out upwards is ordered top to bottom', (
      WidgetTester tester,
    ) async {
      final plugin = _WordPlugin('');
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: const Column(
              verticalDirection: VerticalDirection.up,
              children: <Widget>[Text('first child'), Text('second child')],
            ),
          ),
        ),
      );
      expect(
        tester.getTopLeft(find.text('first child')).dy,
        greaterThan(tester.getTopLeft(find.text('second child')).dy),
      );
      expect(await orderOf(tester, plugin), <String>['second child', 'first child']);
    });

    testWidgets('a kept-alive item of a lazy list is ordered by its index', (
      WidgetTester tester,
    ) async {
      final plugin = _WordPlugin('');
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: ListView.builder(
              controller: controller,
              itemCount: 100,
              itemExtent: 100,
              // So that the KeepAlive below is the widget that the list sees.
              addAutomaticKeepAlives: false,
              addRepaintBoundaries: false,
              addSemanticIndexes: false,
              itemBuilder: (BuildContext context, int index) {
                // Items 1 and 3 stay mounted when they are scrolled away.
                return KeepAlive(keepAlive: index == 1 || index == 3, child: Text('item $index'));
              },
            ),
          ),
        ),
      );
      controller.jumpTo(4000);
      await tester.pump();
      // The two kept-alive items are still given to the plugin.
      expect(plugin.texts, containsAll(<String>['item 1', 'item 3', 'item 40']));
      expect(plugin.texts, isNot(contains('item 2')));

      final List<String> order = await orderOf(tester, plugin);
      // They come first, in the order of their index, and not after the items
      // that are on screen.
      expect(order.take(2), <String>['item 1', 'item 3']);
      expect(order.indexOf('item 3'), lessThan(order.indexOf('item 40')));
      expect(
        order.sublist(2),
        <String>[for (final String text in order.sublist(2)) text]..sort(
          (String a, String b) => int.parse(a.substring(5)).compareTo(int.parse(b.substring(5))),
        ),
      );
    });
  });

  group('guardrails (3.8)', () {
    testWidgets('markNeedsDecoration during buildDecorations is an error', (
      WidgetTester tester,
    ) async {
      final plugin = _MarksWhileBuildingPlugin();
      await tester.pumpWidget(_app(TextPluginScope(plugin: plugin, child: const Text('hello'))));
      expect(tester.takeException(), isNull);

      plugin.mark = true;
      // The plugin asks from outside of buildDecorations, which is allowed.
      // The framework then calls buildDecorations, where the plugin asks again.
      plugin.delegates.single.markNeedsDecoration();
      await tester.pump();
      final Object? exception = tester.takeException();
      expect(exception, isFlutterError);
      expect(
        (exception! as FlutterError).message,
        contains('markNeedsDecoration() was called during TextPlugin.buildDecorations()'),
      );
      plugin.mark = false;
    });

    testWidgets('markNeedsDecoration in didAddText and didUpdateText does nothing', (
      WidgetTester tester,
    ) async {
      final plugin = _MarksInCallbacksPlugin();
      await tester.pumpWidget(_app(TextPluginScope(plugin: plugin, child: const Text('one'))));
      await tester.pumpWidget(_app(TextPluginScope(plugin: plugin, child: const Text('two'))));
      expect(tester.takeException(), isNull);
      expect(plugin.log, <String>['add', 'build', 'update', 'build']);
      // No frame was asked for: the decorations were built right after.
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('scrolling a range into view (7.6)', () {
    testWidgets('a range of a long text is revealed, not the start of the text', (
      WidgetTester tester,
    ) async {
      final plugin = _WordPlugin('');
      final controller = ScrollController();
      addTearDown(controller.dispose);
      // One text of 200 lines of 10 px, in a viewport of 600 px.
      final String text = <String>[for (var i = 0; i < 200; i += 1) 'line $i'].join('\n');
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: SingleChildScrollView(
              controller: controller,
              child: Text(text, style: const TextStyle(fontSize: 10)),
            ),
          ),
        ),
      );
      final int start = text.indexOf('line 150');
      plugin.delegates.single.ensureVisible(TextRange(start: start, end: start + 8));
      await tester.pump();
      // Line 150 is at 1500 px. It is brought to the bottom edge.
      expect(controller.offset, moreOrLessEquals(1510 - 600, epsilon: 5));
    });

    testWidgets('ensureVisible from a lifecycle callback scrolls after the frame', (
      WidgetTester tester,
    ) async {
      final plugin = _ScrollInCallbackPlugin();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: SingleChildScrollView(
              controller: controller,
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < 50; i += 1) SizedBox(height: 100, child: Text('item $i')),
                ],
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(controller.offset, greaterThan(3000));
    });

    testWidgets('GAP (9.9): a range that is scrolled out of view inside a text field', (
      WidgetTester tester,
    ) async {
      final plugin = _WordPlugin('');
      final String text = <String>[for (var i = 0; i < 40; i += 1) 'line $i'].join('\n');
      final controller = TextEditingController(text: text);
      final focusNode = FocusNode();
      final pageController = ScrollController();
      addTearDown(controller.dispose);
      addTearDown(focusNode.dispose);
      addTearDown(pageController.dispose);
      await tester.pumpWidget(
        _app(
          MediaQuery(
            data: const MediaQueryData(),
            child: TextPluginScope(
              plugin: plugin,
              child: SingleChildScrollView(
                controller: pageController,
                child: Column(
                  children: <Widget>[
                    const SizedBox(height: 2000),
                    SizedBox(
                      width: 400,
                      child: EditableText(
                        controller: controller,
                        focusNode: focusNode,
                        maxLines: 3,
                        style: const TextStyle(fontSize: 10, color: Color(0xFF000000)),
                        cursorColor: const Color(0xFF000000),
                        backgroundCursorColor: const Color(0xFF888888),
                      ),
                    ),
                    const SizedBox(height: 2000),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final EditableTextState state = tester.state<EditableTextState>(find.byType(EditableText));
      final RenderEditable editable = state.renderEditable;
      expect(editable.offset.pixels, 0);
      expect(pageController.offset, 0);

      final int start = text.indexOf('line 30');
      plugin.delegateOf(text).ensureVisible(TextRange(start: start, end: start + 7));
      await tester.pumpAndSettle();

      // The page scrolls towards the field.
      expect(pageController.offset, greaterThan(1000));
      // The field does not scroll its own content: line 30 is still below
      // the three lines that it shows.
      expect(editable.offset.pixels, 0);
    });
  });

  group('offscreen content (7.8)', () {
    Widget build(OffscreenRenderingPolicy? policy, TextPlugin plugin) {
      final Widget list = ListView.builder(
        itemCount: 200,
        itemExtent: 100,
        itemBuilder: (BuildContext context, int index) => Text('item $index'),
      );
      return _app(
        TextPluginScope(
          plugin: plugin,
          child: policy == null
              ? list
              : OffscreenContentRenderingStrategy(policy: policy, child: list),
        ),
      );
    }

    testWidgets('a scope alone leaves a lazy list lazy', (WidgetTester tester) async {
      final plugin = _OffscreenPlugin();
      await tester.pumpWidget(build(null, plugin));
      expect(plugin.delegates, hasLength(9));
    });

    testWidgets('the app turns it on and off, and picks how far the list builds', (
      WidgetTester tester,
    ) async {
      final plugin = _OffscreenPlugin();
      await tester.pumpWidget(build(const OffscreenRenderingPolicy.lazy(), plugin));
      expect(plugin.delegates, hasLength(9));

      // The default: five viewports of 600 px after the viewport.
      await tester.pumpWidget(build(const OffscreenRenderingPolicy.eager(), plugin));
      expect(plugin.delegates, hasLength(36));

      await tester.pumpWidget(
        build(
          const OffscreenRenderingPolicy.eager(cacheExtent: ScrollCacheExtent.pixels(2000)),
          plugin,
        ),
      );
      // 600 px of viewport and 2,000 px of cache after it.
      expect(plugin.delegates, hasLength(26));

      await tester.pumpWidget(
        build(
          const OffscreenRenderingPolicy.eager(cacheExtent: ScrollCacheExtent.pixels(1e6)),
          plugin,
        ),
      );
      expect(plugin.delegates, hasLength(200));

      await tester.pumpWidget(build(const OffscreenRenderingPolicy.lazy(), plugin));
      expect(plugin.delegates, hasLength(9));
    });
  });

  group('text that a plugin is not given (9.8)', () {
    testWidgets('text that Visibility.of says is hidden is not given to plugins', (
      WidgetTester tester,
    ) async {
      final plugin = _WordPlugin('');
      Widget build({required int tab, required bool visible}) {
        return _app(
          TextPluginScope(
            plugin: plugin,
            child: Column(
              children: <Widget>[
                const Text('always'),
                IndexedStack(index: tab, children: const <Widget>[Text('tab 0'), Text('tab 1')]),
                Visibility(visible: visible, maintainState: true, child: const Text('maintained')),
              ],
            ),
          ),
        );
      }

      await tester.pumpWidget(build(tab: 0, visible: true));
      expect(plugin.texts, <String>['always', 'maintained', 'tab 0']);

      // The hidden text stays mounted. The plugin is told that it is gone, and
      // that the text that is shown now has appeared.
      await tester.pumpWidget(build(tab: 1, visible: false));
      expect(find.text('tab 0', skipOffstage: false), findsOneWidget);
      expect(find.text('maintained', skipOffstage: false), findsOneWidget);
      expect(plugin.texts, <String>['always', 'tab 1']);

      await tester.pumpWidget(build(tab: 0, visible: true));
      expect(plugin.texts, <String>['always', 'maintained', 'tab 0']);
    });

    testWidgets('a scope below the hidden widget does not give its text either', (
      WidgetTester tester,
    ) async {
      final plugin = _WordPlugin('');
      await tester.pumpWidget(
        _app(
          IndexedStack(
            children: <Widget>[
              const Text('shown'),
              TextPluginScope(plugin: plugin, child: const Text('hidden tab')),
            ],
          ),
        ),
      );
      expect(plugin.texts, isEmpty);
    });

    testWidgets('GAP: a child of a bare Offstage is given to plugins', (WidgetTester tester) async {
      final plugin = _WordPlugin('');
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: const Column(
              children: <Widget>[
                Text('visible'),
                Offstage(child: Text('offstage')),
              ],
            ),
          ),
        ),
      );
      // Offstage does not say that its child is hidden (Visibility.of).
      expect(plugin.texts, <String>['offstage', 'visible']);
    });

    testWidgets('obscureText that changes while the field is mounted', (WidgetTester tester) async {
      final plugin = _WordPlugin('');
      final controller = TextEditingController(text: 'secret');
      final focusNode = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focusNode.dispose);
      Widget build({required bool obscure}) {
        return _app(
          MediaQuery(
            data: const MediaQueryData(),
            child: TextPluginScope(
              plugin: plugin,
              child: EditableText(
                controller: controller,
                focusNode: focusNode,
                obscureText: obscure,
                style: const TextStyle(fontSize: 10, color: Color(0xFF000000)),
                cursorColor: const Color(0xFF000000),
                backgroundCursorColor: const Color(0xFF888888),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(build(obscure: true));
      expect(plugin.log, isEmpty);
      await tester.pumpWidget(build(obscure: false));
      expect(plugin.texts, <String>['secret']);
      await tester.pumpWidget(build(obscure: true));
      expect(plugin.delegates, isEmpty);
      // The plugin is told about the field once more before it is removed,
      // with the bullets as its text. It never gets the characters of an
      // obscured field.
      expect(plugin.log, <String>[
        'add:secret',
        'update:\u2022\u2022\u2022\u2022\u2022\u2022',
        'remove:\u2022\u2022\u2022\u2022\u2022\u2022',
      ]);
    });
  });

  group('selection (7.4)', () {
    // A text of 20 px characters: 'a', four spaces, 'b'. The plugin gives the
    // spaces a background. All of the text is selected. A space has no glyph,
    // so the color in the middle of the spaces is the background that is on
    // top.
    Future<Color> colorOverSelection(WidgetTester tester, Color decorationColor) async {
      const text = 'a    b';
      final plugin = _WordPlugin('    ', color: decorationColor);
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      final GlobalKey boundary = GlobalKey();
      await tester.pumpWidget(
        _app(
          DefaultSelectionStyle(
            selectionColor: _blue,
            child: Overlay(
              initialEntries: <OverlayEntry>[
                OverlayEntry(
                  builder: (BuildContext context) => TextPluginScope(
                    plugin: plugin,
                    child: SelectableRegion(
                      focusNode: focusNode,
                      selectionControls: emptyTextSelectionControls,
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: RepaintBoundary(
                          key: boundary,
                          child: const Text(text, style: TextStyle(fontSize: 20)),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final Offset topLeft = tester.getTopLeft(find.text(text));
      final TestGesture gesture = await tester.startGesture(
        topLeft + const Offset(1, 10),
        kind: PointerDeviceKind.mouse,
      );
      addTearDown(gesture.removePointer);
      await tester.pump();
      await gesture.moveTo(topLeft + const Offset(119, 10));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      final RenderParagraph paragraph = _paragraph(tester, text);
      expect(paragraph.selections.single, const TextSelection(baseOffset: 0, extentOffset: 6));
      expect(_highlighted(paragraph.debugDecoratedText, decorationColor), <String>['    ']);

      final RenderRepaintBoundary renderBoundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundary),
      );
      late ByteData bytes;
      await tester.runAsync(() async {
        final ui.Image image = await renderBoundary.toImage();
        bytes = (await image.toByteData())!;
        image.dispose();
      });
      // The pixel at (60, 10): in the middle of the four spaces.
      final int index = (10 * renderBoundary.size.width.round() + 60) * 4;
      return Color.fromARGB(
        bytes.getUint8(index + 3),
        bytes.getUint8(index),
        bytes.getUint8(index + 1),
        bytes.getUint8(index + 2),
      );
    }

    testWidgets('GAP: an opaque background of a decoration hides the selection highlight', (
      WidgetTester tester,
    ) async {
      expect(await colorOverSelection(tester, _red), _red);
    });

    testWidgets('a translucent background lets the selection highlight show through', (
      WidgetTester tester,
    ) async {
      final Color color = await colorOverSelection(tester, const Color(0x80FF0000));
      // Red over blue.
      expect(color.r, greaterThan(0.3));
      expect(color.b, greaterThan(0.3));
      expect(color.g, lessThan(0.05));
    });
  });
}
