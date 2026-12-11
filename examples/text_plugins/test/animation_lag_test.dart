// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// What a user can see of the build-time lifecycle of the inline-span
// prototype while something animates. Each test reads the span that is laid
// out in each frame. Nothing here was looked at on a screen.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:text_plugins/plugins/search_in_page_plugin.dart';

const Color _match = Color(0xFFFFFF00);
const Color _active = Color(0xFFFF8800);

RenderParagraph _paragraphWhere(
  WidgetTester tester,
  bool Function(String text) test,
) {
  return tester.renderObject<RenderParagraph>(
    find.byWidgetPredicate(
      (Widget widget) =>
          widget is RichText &&
          test(widget.text.toPlainText(includeSemanticsLabels: false)),
    ),
  );
}

/// The background colors of the pieces of the text that is laid out.
List<Color> _backgrounds(RenderParagraph paragraph) {
  final out = <Color>[];
  void visit(InlineSpan span, Color? inherited) {
    if (span is TextSpan) {
      final Color? background = span.style?.backgroundColor ?? inherited;
      if (span.text != null && span.text!.isNotEmpty && background != null) {
        out.add(background);
      }
      span.children?.forEach((InlineSpan child) => visit(child, background));
    }
  }

  visit(paragraph.debugDecoratedText, null);
  return out;
}

/// 'active', 'match' or 'none' for the text that [test] accepts.
String _styleWhere(WidgetTester tester, bool Function(String text) test) {
  final List<Color> backgrounds = _backgrounds(_paragraphWhere(tester, test));
  if (backgrounds.contains(_active)) {
    return 'active';
  }
  return backgrounds.contains(_match) ? 'match' : 'none';
}

/// Gives the whole text a background whose blue channel is [value].
class _PulsePlugin extends TextPlugin {
  int value = 0;
  TextDelegate? delegate;

  @override
  void didAddText(TextDelegate delegate) => this.delegate = delegate;

  @override
  void didRemoveText(TextDelegate delegate) => this.delegate = null;

  @override
  List<TextSpanDecoration> buildDecorations(TextDelegate delegate) {
    return <TextSpanDecoration>[
      TextSpanDecoration(
        range: TextRange(start: 0, end: delegate.text.length),
        style: TextStyle(backgroundColor: Color.fromARGB(255, 0, 0, value)),
      ),
    ];
  }
}

void main() {
  for (final TextDecorationLayer layer in TextDecorationLayer.values) {
    group('$layer', () {
      setUp(() {
        debugDefaultTextDecorationLayer = layer;
      });

      tearDown(() {
        debugDefaultTextDecorationLayer = TextDecorationLayer.render;
      });

      testWidgets('a highlight that a ticker animates', (
        WidgetTester tester,
      ) async {
        final plugin = _PulsePlugin();
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: TextPluginScope(plugin: plugin, child: const Text('pulse')),
          ),
        );
        // The value of the animation in each frame, and the value that the
        // text of that frame shows.
        final animated = <int>[];
        final shown = <int>[];
        final Ticker ticker = tester.createTicker((Duration elapsed) {
          plugin.value += 1;
          plugin.delegate!.markNeedsDecoration();
        });
        addTearDown(ticker.dispose);
        ticker.start();
        for (var frame = 0; frame < 6; frame += 1) {
          await tester.pump(const Duration(milliseconds: 16));
          animated.add(plugin.value);
          shown.add(
            (_backgrounds(_paragraphWhere(tester, (String t) => t == 'pulse'))
                        .single
                        .b *
                    255)
                .round(),
          );
        }
        ticker.stop();
        debugPrint(
          'ANIM [$layer] ticker highlight: animation=$animated shown=$shown',
        );
        expect(animated, <int>[1, 2, 3, 4, 5, 6]);
        // Where the render object builds the span, a request for decorations
        // is answered at the start of the next frame. So a decoration that a
        // ticker changes is one frame behind its animation. Where a widget
        // builds the span, the request rebuilds the widget in the same frame.
        expect(
          shown,
          layer == TextDecorationLayer.render
              ? <int>[0, 1, 2, 3, 4, 5]
              : animated,
        );
      });

      SearchInPagePlugin makePlugin() {
        final plugin = SearchInPagePlugin(
          matchHighlightColor: _match,
          activeMatchBackgroundColor: _active,
        )..query = 'Flutter';
        addTearDown(plugin.dispose);
        return plugin;
      }

      Widget page(SearchInPagePlugin plugin, List<String> texts) {
        return MaterialApp(
          home: Scaffold(
            body: TextPluginScope(
              plugin: plugin,
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < texts.length; i += 1)
                    Text(texts[i], key: ValueKey<int>(i)),
                ],
              ),
            ),
          ),
        );
      }

      // The first text changes in every frame and holds the first match of
      // the page. [textOf] gives its content for a frame. Returns the style
      // of the changing text in each frame.
      Future<List<String>> run(
        WidgetTester tester,
        String label,
        String Function(int frame) textOf, {
        bool pressNext = false,
      }) async {
        final SearchInPagePlugin plugin = makePlugin();
        await tester.pumpWidget(
          page(plugin, <String>[textOf(0), 'Below Flutter']),
        );
        await tester.pump();
        if (pressNext) {
          // Away and back, so that the user chose the changing text.
          plugin.nextMatch();
          await tester.pump();
          plugin.previousMatch();
          await tester.pump();
        }
        final changing = <String>[
          _styleWhere(tester, (String t) => t == textOf(0)),
        ];
        final below = <String>[
          _styleWhere(tester, (String t) => t == 'Below Flutter'),
        ];
        for (var frame = 1; frame <= 12; frame += 1) {
          // One frame for each change, as an animation does it.
          await tester.pumpWidget(
            page(plugin, <String>[textOf(frame), 'Below Flutter']),
          );
          changing.add(_styleWhere(tester, (String t) => t == textOf(frame)));
          below.add(_styleWhere(tester, (String t) => t == 'Below Flutter'));
        }
        debugPrint('ANIM [$layer] $label: changing=$changing below=$below');
        expect(below, everyElement('match'));
        expect(plugin.activeMatchIndex, 0);
        return changing;
      }

      testWidgets(
        'the active match is in a text that changes every frame, same range',
        (WidgetTester tester) async {
          final List<String> styles = await run(
            tester,
            'same range',
            (int frame) => 'Flutter frame $frame',
          );
          expect(styles, everyElement('active'));
        },
      );

      // Before SearchInPagePlugin kept the active match in a text whose
      // match moved, this showed the ordinary color in every frame of the
      // animation, and the active color only after the animation stopped.
      testWidgets(
        'the active match is in a text that changes every frame, the range moves',
        (WidgetTester tester) async {
          final List<String> styles = await run(
            tester,
            'range moves',
            (int frame) => '${'x' * frame} Flutter',
          );
          expect(styles, everyElement('active'));
        },
      );

      testWidgets(
        'the same after the user chose that match with next and previous',
        (WidgetTester tester) async {
          final List<String> styles = await run(
            tester,
            'range moves, chosen by the user',
            (int frame) => '${'x' * frame} Flutter',
            pressNext: true,
          );
          expect(styles, everyElement('active'));
        },
      );

      testWidgets(
        'the text of the active match loses its match: one stale frame',
        (WidgetTester tester) async {
          final SearchInPagePlugin plugin = makePlugin();
          await tester.pumpWidget(
            page(plugin, <String>['Top Flutter', 'Below Flutter']),
          );
          await tester.pump();
          expect(
            _styleWhere(tester, (String t) => t == 'Top Flutter'),
            'active',
          );

          await tester.pumpWidget(
            page(plugin, <String>['Top nothing', 'Below Flutter']),
          );
          final String inFrame1 = _styleWhere(
            tester,
            (String t) => t == 'Below Flutter',
          );
          await tester.pump();
          final String inFrame2 = _styleWhere(
            tester,
            (String t) => t == 'Below Flutter',
          );
          debugPrint(
            'ANIM [$layer] active text loses its match: frame 1 $inFrame1, frame 2 $inFrame2',
          );
          // The next match becomes the active one, one frame late.
          expect(inFrame1, 'match');
          expect(inFrame2, 'active');
        },
      );

      testWidgets('the text of the active match is removed: one stale frame', (
        WidgetTester tester,
      ) async {
        final SearchInPagePlugin plugin = makePlugin();
        Widget build(bool withTop) {
          return MaterialApp(
            home: Scaffold(
              body: TextPluginScope(
                plugin: plugin,
                child: Column(
                  children: <Widget>[
                    if (withTop)
                      const Text('Top Flutter', key: ValueKey<String>('top')),
                    const Text('Below Flutter', key: ValueKey<String>('below')),
                  ],
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(build(true));
        await tester.pump();
        expect(_styleWhere(tester, (String t) => t == 'Top Flutter'), 'active');

        await tester.pumpWidget(build(false));
        final String inFrame1 = _styleWhere(
          tester,
          (String t) => t == 'Below Flutter',
        );
        await tester.pump();
        final String inFrame2 = _styleWhere(
          tester,
          (String t) => t == 'Below Flutter',
        );
        debugPrint(
          'ANIM [$layer] active text is removed: frame 1 $inFrame1, frame 2 $inFrame2',
        );
        expect(inFrame1, 'match');
        expect(inFrame2, 'active');
      });
    });
  }
}
