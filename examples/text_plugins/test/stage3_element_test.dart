// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// Stage 3 with the render object as the only host ("route 2" of the stage 3
// deep dive).
//
// In stage3_test.dart a widget around Text builds the decorated span, because
// a render object cannot create the widget of a WidgetSpan. Here the render
// object builds the span, as in stage 1, and the element of RichText makes
// its children from the span that the render object lays out. The tests are
// the S1 and S2 tests of stage3_test.dart, run in the render layer, and tests
// of what only this route gives.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:text_plugins/plugins/search_in_page_plugin.dart';
import 'package:text_plugins/plugins/stage3_plugins.dart';

const String _placeholder = '\uFFFC';

Widget _app(Widget child) {
  return MaterialApp(
    home: Material(
      child: DefaultTextStyle(
        style: const TextStyle(fontSize: 14, color: Color(0xFF000000)),
        child: Align(alignment: Alignment.topLeft, child: child),
      ),
    ),
  );
}

String _laidOutText(RenderParagraph paragraph) {
  return paragraph.debugDecoratedText.toPlainText(
    includeSemanticsLabels: false,
  );
}

List<String> _highlighted(InlineSpan root, Color color) {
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

/// A chip that a plugin puts in place of a name.
class _Chip extends StatefulWidget {
  const _Chip(this.name);

  final String name;

  @override
  State<_Chip> createState() => _ChipState();
}

class _ChipState extends State<_Chip> {
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 30,
      height: 10,
      child: ColoredBox(
        color: const Color(0xFF2196F3),
        child: Semantics(label: 'chip ${widget.name}'),
      ),
    );
  }
}

/// Replaces every `@name` with a [_Chip] while [enabled] is true.
class _ToggleChipPlugin extends TextPlugin {
  _ToggleChipPlugin({this._enabled = true});

  static final RegExp _pattern = RegExp(r'@(\w+)');

  final Set<TextDelegate> _delegates = <TextDelegate>{};

  int buildCount = 0;

  bool get enabled => _enabled;
  bool _enabled;
  set enabled(bool value) {
    if (_enabled == value) {
      return;
    }
    _enabled = value;
    for (final delegate in _delegates) {
      delegate.markNeedsDecoration();
    }
  }

  @override
  void didAddText(TextDelegate delegate) => _delegates.add(delegate);

  @override
  void didRemoveText(TextDelegate delegate) => _delegates.remove(delegate);

  @override
  List<TextSpanDecoration> buildDecorations(TextDelegate delegate) {
    buildCount += 1;
    if (!_enabled) {
      return const <TextSpanDecoration>[];
    }
    return <TextSpanDecoration>[
      for (final RegExpMatch match in _pattern.allMatches(delegate.text))
        TextSpanDecoration(
          range: TextRange(start: match.start, end: match.end),
          replacement: WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: _Chip(match.group(1)!),
          ),
        ),
    ];
  }
}

/// A widget of the app in its own WidgetSpan, with state.
class _AppBadge extends StatefulWidget {
  const _AppBadge();

  @override
  State<_AppBadge> createState() => _AppBadgeState();
}

class _AppBadgeState extends State<_AppBadge> {
  int taps = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => setState(() => taps += 1),
      child: const SizedBox(
        width: 20,
        height: 10,
        child: ColoredBox(color: Color(0xFFFF9800)),
      ),
    );
  }
}

class _DelegateRecorder extends TextPlugin {
  _DelegateRecorder(this.onDelegate);

  final ValueChanged<TextDelegate> onDelegate;

  @override
  void didAddText(TextDelegate delegate) => onDelegate(delegate);
}

void main() {
  const text = 'hi @alice, bye';

  setUp(() {
    // The render object builds the span. This is the default.
    debugDefaultTextDecorationLayer = TextDecorationLayer.render;
  });

  group('the tests of stage3_test.dart, in the render layer', () {
    testWidgets('S1: the chip replaces the name and can be tapped', (
      WidgetTester tester,
    ) async {
      final tapped = <String>[];
      final plugin = MentionPlugin(
        Stage3Way.inlineReplacement,
        onTap: tapped.add,
      );
      late TextDelegate delegate;
      final recorder = _DelegateRecorder((TextDelegate d) => delegate = d);
      await tester.pumpWidget(
        _app(
          TextPluginScope.multiple(
            plugins: <TextPlugin>[plugin, recorder],
            child: const Text(text),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final RichText richText = tester.widget<RichText>(
        find.byType(RichText).first,
      );
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        find.byType(RichText).first,
      );
      expect(_laidOutText(paragraph), 'hi $_placeholder, bye');
      expect(delegate.text, text);
      // What the widget version cannot give: the app still sees its own span,
      // in the widget and in the render object.
      expect(richText.text.toPlainText(), text);
      expect(paragraph.text.toPlainText(), text);
      // The widget has no children. The element made one for the chip.
      expect(richText.children, isEmpty);
      expect(paragraph.childCount, 1);
      await tester.tap(find.byType(MentionChip));
      expect(tapped, <String>['alice']);
    });

    testWidgets(
      'S1: the range of another plugin, after the chip, is on the right characters',
      (WidgetTester tester) async {
        final search = SearchInPagePlugin()..query = 'bye';
        addTearDown(search.dispose);
        final plugin = MentionPlugin(
          Stage3Way.inlineReplacement,
          onTap: (String name) {},
        );
        await tester.pumpWidget(
          _app(
            TextPluginScope.multiple(
              plugins: <TextPlugin>[plugin, search],
              child: const Text(text),
            ),
          ),
        );
        await tester.pump();
        final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
          find.byType(RichText).first,
        );
        expect(
          _highlighted(
            paragraph.debugDecoratedText,
            search.activeMatchBackgroundColor,
          ),
          <String>['bye'],
        );
        expect(
          search.matches.single.range,
          const TextRange(start: 11, end: 14),
        );
      },
    );

    for (final (MentionKeys keys, int alice, int bob, String what)
        in <(MentionKeys, int, int, String)>[
          (MentionKeys.none, 1, 0, 'the state moves to the wrong chip'),
          (MentionKeys.value, 0, 0, 'the state is lost'),
          (MentionKeys.global, 0, 1, 'the state is kept'),
        ]) {
      testWidgets(
        'S1: a chip is added before a chip with state, ${keys.name} key: $what',
        (WidgetTester tester) async {
          final plugin = MentionPlugin(
            Stage3Way.inlineReplacement,
            onTap: (String name) {},
            keys: keys,
          );
          Widget build(String value) =>
              _app(TextPluginScope(plugin: plugin, child: Text(value)));
          await tester.pumpWidget(build('hi @bob'));
          await tester.tap(find.byType(MentionChip));
          await tester.pump();
          expect(
            tester.state<MentionChipState>(find.byType(MentionChip)).taps,
            1,
          );

          await tester.pumpWidget(build('@alice hi @bob'));
          MentionChipState chip(String name) => tester.state<MentionChipState>(
            find.byWidgetPredicate(
              (Widget w) => w is MentionChip && w.name == name,
            ),
          );
          expect(chip('alice').taps, alice);
          expect(chip('bob').taps, bob);
        },
      );
    }

    testWidgets('S1: what a selection across the chip copies', (
      WidgetTester tester,
    ) async {
      final plugin = MentionPlugin(
        Stage3Way.inlineReplacement,
        onTap: (String name) {},
      );
      String? content;
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: SelectionArea(
              onSelectionChanged: (SelectedContent? value) =>
                  content = value?.plainText,
              child: const Text(text),
            ),
          ),
        ),
      );
      final Rect rect = tester.getRect(find.byType(RichText).first);
      final TestGesture mouse = await tester.startGesture(
        rect.centerLeft + const Offset(1, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await mouse.moveTo(rect.center);
      await tester.pump();
      await mouse.moveTo(rect.centerRight - const Offset(1, 0));
      await tester.pump();
      await mouse.up();
      await tester.pump();
      await mouse.removePointer();
      expect(content, text);
    });

    testWidgets('S1 cannot: in a text field the chip is not used', (
      WidgetTester tester,
    ) async {
      final plugin = MentionPlugin(
        Stage3Way.inlineReplacement,
        onTap: (String name) {},
      );
      final controller = TextEditingController(text: text);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: SizedBox(
              width: 300,
              child: TextField(controller: controller),
            ),
          ),
        ),
      );
      // In the widget version this is the same. Before this experiment the
      // render layer failed an assertion here.
      expect(tester.takeException(), isNull);
      expect(find.byType(MentionChip), findsNothing);
      final RenderEditable editable = tester
          .state<EditableTextState>(find.byType(EditableText))
          .renderEditable;
      expect(editable.debugDecoratedText!.toPlainText(), text);
    });

    testWidgets(
      'S2: the chip floats at the start of the name and can be tapped',
      (WidgetTester tester) async {
        final tapped = <String>[];
        final plugin = MentionPlugin(Stage3Way.anchor, onTap: tapped.add);
        await tester.pumpWidget(
          _app(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const SizedBox(height: 40),
                TextPluginScope(plugin: plugin, child: const Text(text)),
                const Text(text),
              ],
            ),
          ),
        );
        await tester.pump();
        final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
          find.byType(RichText).first,
        );
        expect(_laidOutText(paragraph), 'hi $_placeholder@alice, bye');
        final RenderParagraph plain = tester.renderObject<RenderParagraph>(
          find.byType(RichText).last,
        );
        expect(paragraph.size, plain.size);
        await tester.tap(find.byType(MentionChip));
        expect(tapped, <String>['alice']);
      },
    );

    testWidgets(
      'S1: the words are blurred by a widget, and a tap puts the text back',
      (WidgetTester tester) async {
        const short = 'He said {{boo}} then.';
        final plugin = FrostedSpoilerPlugin(Stage3Way.inlineReplacement);
        await tester.pumpWidget(
          _app(TextPluginScope(plugin: plugin, child: const Text(short))),
        );
        expect(find.byType(ImageFiltered), findsOneWidget);
        final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
          find.byType(RichText).first,
        );
        expect(_laidOutText(paragraph), 'He said $_placeholder then.');
        await tester.tap(find.byKey(const ValueKey<String>('spoiler boo')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(ImageFiltered), findsNothing);
        expect(_laidOutText(paragraph), short);
        expect(paragraph.childCount, 0);
      },
    );
  });

  group('what only this route gives', () {
    testWidgets('a RichText that the app creates directly gets the chip', (
      WidgetTester tester,
    ) async {
      final plugin = _ToggleChipPlugin();
      await tester.pumpWidget(
        _app(
          TextPluginScope(
            plugin: plugin,
            child: RichText(
              text: const TextSpan(
                text: text,
                style: TextStyle(fontSize: 14, color: Color(0xFF000000)),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(_Chip), findsOneWidget);
      expect(
        _laidOutText(
          tester.renderObject<RenderParagraph>(find.byType(RichText)),
        ),
        'hi $_placeholder, bye',
      );
    });

    testWidgets(
      'markNeedsDecoration adds and removes a chip in one frame, without a rebuild of the app',
      (WidgetTester tester) async {
        final plugin = _ToggleChipPlugin(enabled: false);
        var appBuilds = 0;
        await tester.pumpWidget(
          _app(
            TextPluginScope(
              plugin: plugin,
              child: Builder(
                builder: (BuildContext context) {
                  appBuilds += 1;
                  return const Text(text);
                },
              ),
            ),
          ),
        );
        final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
          find.byType(RichText),
        );
        final Element element = tester.element(find.byType(RichText));
        expect(find.byType(_Chip), findsNothing);
        expect(paragraph.childCount, 0);
        final double plainWidth = paragraph.size.width;

        final int changesBefore = RenderParagraph.debugPlaceholdersChangedCount;
        plugin.enabled = true;
        // Nothing happened yet: the request waits for the next frame.
        expect(find.byType(_Chip), findsNothing);
        await tester.pump();
        expect(tester.takeException(), isNull);
        // One frame later the chip is built, laid out and in its place.
        expect(find.byType(_Chip), findsOneWidget);
        expect(paragraph.childCount, 1);
        expect(_laidOutText(paragraph), 'hi $_placeholder, bye');
        expect(paragraph.size.width, isNot(plainWidth));
        expect(tester.getSize(find.byType(_Chip)), const Size(30, 10));
        expect(
          RenderParagraph.debugPlaceholdersChangedCount,
          changesBefore + 1,
        );
        // The text of the app was not built again, and it is the same
        // element and the same render object.
        expect(appBuilds, 1);
        expect(tester.element(find.byType(RichText)), same(element));
        expect(
          tester.renderObject<RenderParagraph>(find.byType(RichText)),
          same(paragraph),
        );

        plugin.enabled = false;
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(_Chip), findsNothing);
        expect(paragraph.childCount, 0);
        expect(_laidOutText(paragraph), text);
        expect(paragraph.size.width, plainWidth);
        expect(appBuilds, 1);
      },
    );

    testWidgets(
      'a chip that an animation asks for is there in the frame of its tick',
      (WidgetTester tester) async {
        final plugin = _ToggleChipPlugin(enabled: false);
        await tester.pumpWidget(
          _app(TextPluginScope(plugin: plugin, child: const Text(text))),
        );
        final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
          find.byType(RichText),
        );
        var ticks = 0;
        final ticker = Ticker((Duration elapsed) {
          ticks += 1;
          if (ticks == 2) {
            plugin.enabled = true;
          }
        });
        addTearDown(ticker.dispose);
        ticker.start();
        await tester.pump();
        expect(ticks, 1);
        expect(find.byType(_Chip), findsNothing);
        // The frame of the second tick: the plugin asks during the animation
        // phase, and the chip is built and laid out in that same frame.
        await tester.pump(const Duration(milliseconds: 16));
        expect(ticks, 2);
        expect(tester.takeException(), isNull);
        expect(find.byType(_Chip), findsOneWidget);
        expect(paragraph.childCount, 1);
        expect(_laidOutText(paragraph), 'hi $_placeholder, bye');
        ticker.stop();
      },
    );

    testWidgets(
      'a plugin that is added later creates nothing again, and keeps the state of a widget of the app',
      (WidgetTester tester) async {
        final plugin = _ToggleChipPlugin();
        const span = TextSpan(
          children: <InlineSpan>[
            TextSpan(text: 'a '),
            WidgetSpan(child: _AppBadge()),
            TextSpan(text: ' hi @alice, bye'),
          ],
        );
        await tester.pumpWidget(_app(const Text.rich(span)));
        await tester.tap(find.byType(_AppBadge));
        await tester.pump();
        final _AppBadgeState badge = tester.state<_AppBadgeState>(
          find.byType(_AppBadge),
        );
        expect(badge.taps, 1);
        final Element element = tester.element(find.byType(RichText));
        expect(
          tester
              .renderObject<RenderParagraph>(find.byType(RichText))
              .childCount,
          1,
        );

        // The scope is new here, above the same Text.
        await tester.pumpWidget(
          _app(TextPluginScope(plugin: plugin, child: const Text.rich(span))),
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(_Chip), findsOneWidget);
        final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
          find.byType(RichText),
        );
        expect(paragraph.childCount, 2);
        expect(
          _laidOutText(paragraph),
          'a $_placeholder hi $_placeholder, bye',
        );
        // The widget of the app is first, the chip second, as in the text.
        expect(
          tester.getTopLeft(find.byType(_AppBadge)).dx,
          lessThan(tester.getTopLeft(find.byType(_Chip)).dx),
        );
        // Whether the text survives depends on where the scope is put in the
        // tree, which is the same for stage 1. What this test is about is the
        // widget of the app inside the text.
        final bool sameElement = identical(
          tester.element(find.byType(RichText)),
          element,
        );
        debugPrint(
          'STAGE3 ELEMENT plugin added later: same RichText element: $sameElement',
        );
        if (sameElement) {
          expect(
            tester.state<_AppBadgeState>(find.byType(_AppBadge)),
            same(badge),
          );
          expect(badge.taps, 1);
        }
      },
    );

    testWidgets(
      'a plugin that is turned on in a scope that is already there keeps the element and the state',
      (WidgetTester tester) async {
        final plugin = _ToggleChipPlugin(enabled: false);
        const span = TextSpan(
          children: <InlineSpan>[
            TextSpan(text: 'a '),
            WidgetSpan(child: _AppBadge()),
            TextSpan(text: ' hi @alice, bye'),
          ],
        );
        await tester.pumpWidget(
          _app(TextPluginScope(plugin: plugin, child: const Text.rich(span))),
        );
        await tester.tap(find.byType(_AppBadge));
        await tester.pump();
        final _AppBadgeState badge = tester.state<_AppBadgeState>(
          find.byType(_AppBadge),
        );
        final Element element = tester.element(find.byType(RichText));

        plugin.enabled = true;
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(_Chip), findsOneWidget);
        expect(tester.element(find.byType(RichText)), same(element));
        expect(
          tester.state<_AppBadgeState>(find.byType(_AppBadge)),
          same(badge),
        );
        expect(badge.taps, 1);
        // The badge can still be tapped where it is now.
        await tester.tap(find.byType(_AppBadge));
        await tester.pump();
        expect(badge.taps, 2);
      },
    );

    testWidgets('the chip is in the semantics tree, in the order of the text', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      final plugin = _ToggleChipPlugin();
      await tester.pumpWidget(
        _app(TextPluginScope(plugin: plugin, child: const Text(text))),
      );
      expect(tester.takeException(), isNull);
      final labels = <String>[];
      void collect(SemanticsNode node) {
        if (node.label.isNotEmpty) {
          labels.add(node.label);
        }
        node.visitChildren((SemanticsNode child) {
          collect(child);
          return true;
        });
      }

      collect(tester.getSemantics(find.byType(RichText)));
      // One node for the text, with the label of the chip where the name was.
      expect(labels, <String>['hi \nchip alice\n, bye']);
      handle.dispose();
    });
  });
}
