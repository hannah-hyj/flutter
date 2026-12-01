// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// The inline-span prototype runs the lifecycle callbacks at build time, when
// the document order of a new text is not known yet. These tests record what
// that means for the color of the active match of a search, frame by frame.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:text_plugins/plugins/search_in_page_plugin.dart';

const Color _match = Color(0xFFFFFF00);
const Color _active = Color(0xFFFF8800);

/// What the match in the text that reads [text] looks like right now:
/// 'active', 'match', or 'none'.
String _styleOf(WidgetTester tester, String text) {
  final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
    find.byWidgetPredicate(
      (Widget widget) =>
          widget is RichText &&
          widget.text.toPlainText(includeSemanticsLabels: false) == text,
    ),
  );
  var result = 'none';
  void visit(InlineSpan span, Color? inherited) {
    if (span is TextSpan) {
      final Color? background = span.style?.backgroundColor ?? inherited;
      if (span.text != null && span.text!.isNotEmpty) {
        if (background == _active) {
          result = 'active';
        } else if (background == _match && result == 'none') {
          result = 'match';
        }
      }
      span.children?.forEach((InlineSpan child) => visit(child, background));
    }
  }

  visit(paragraph.debugDecoratedText, null);
  return result;
}

void main() {
  for (final TextDecorationLayer layer in TextDecorationLayer.values) {
    group('$layer', () {
      setUp(() {
        debugDefaultTextDecorationLayer = layer;
      });

      tearDown(() {
        debugDefaultTextDecorationLayer = TextDecorationLayer.widget;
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
                  for (final String text in texts)
                    Text(text, key: ValueKey<String>(text)),
                ],
              ),
            ),
          ),
        );
      }

      testWidgets('a text with a match that appears above the first match', (
        WidgetTester tester,
      ) async {
        final SearchInPagePlugin plugin = makePlugin();
        await tester.pumpWidget(page(plugin, <String>['Bottom Flutter']));
        await tester.pump();
        expect(_styleOf(tester, 'Bottom Flutter'), 'active');

        // One frame: a text with a match is inserted above.
        await tester.pumpWidget(
          page(plugin, <String>['Top Flutter', 'Bottom Flutter']),
        );
        final String topInFrame1 = _styleOf(tester, 'Top Flutter');
        final String bottomInFrame1 = _styleOf(tester, 'Bottom Flutter');
        final bool anotherFrameIsScheduled = tester.binding.hasScheduledFrame;

        await tester.pump();
        final String topInFrame2 = _styleOf(tester, 'Top Flutter');
        final String bottomInFrame2 = _styleOf(tester, 'Bottom Flutter');

        debugPrint(
          'LAG [$layer] inserted above: frame 1 top=$topInFrame1 bottom=$bottomInFrame1 '
          '(another frame scheduled: $anotherFrameIsScheduled), '
          'frame 2 top=$topInFrame2 bottom=$bottomInFrame2',
        );

        // In the end the first match of the document is the active one.
        expect(topInFrame2, 'active');
        expect(bottomInFrame2, 'match');
        // In the frame in which the text appears, the colors are stale.
        expect(topInFrame1, 'match');
        expect(bottomInFrame1, 'active');
      });

      testWidgets('the first text with a match appears while a query is set', (
        WidgetTester tester,
      ) async {
        final SearchInPagePlugin plugin = makePlugin();
        await tester.pumpWidget(page(plugin, <String>['Nothing here']));
        await tester.pump();

        await tester.pumpWidget(
          page(plugin, <String>['Nothing here', 'Hello Flutter']),
        );
        final String inFrame1 = _styleOf(tester, 'Hello Flutter');
        await tester.pump();
        final String inFrame2 = _styleOf(tester, 'Hello Flutter');
        debugPrint(
          'LAG [$layer] first match appears: frame 1 $inFrame1, frame 2 $inFrame2',
        );

        expect(inFrame2, 'active');
        expect(inFrame1, 'match');
      });

      testWidgets(
        'no lag after the user pressed next: the active match is pinned',
        (WidgetTester tester) async {
          final SearchInPagePlugin plugin = makePlugin();
          await tester.pumpWidget(
            page(plugin, <String>['One Flutter', 'Two Flutter']),
          );
          await tester.pump();
          plugin.nextMatch();
          await tester.pump();
          expect(_styleOf(tester, 'Two Flutter'), 'active');

          await tester.pumpWidget(
            page(plugin, <String>[
              'Zero Flutter',
              'One Flutter',
              'Two Flutter',
            ]),
          );
          final String zeroInFrame1 = _styleOf(tester, 'Zero Flutter');
          final String twoInFrame1 = _styleOf(tester, 'Two Flutter');
          await tester.pump();
          debugPrint(
            'LAG [$layer] after next: frame 1 zero=$zeroInFrame1 two=$twoInFrame1, '
            'frame 2 zero=${_styleOf(tester, 'Zero Flutter')} two=${_styleOf(tester, 'Two Flutter')}',
          );
          expect(zeroInFrame1, 'match');
          expect(twoInFrame1, 'active');
          expect(_styleOf(tester, 'Zero Flutter'), 'match');
          expect(_styleOf(tester, 'Two Flutter'), 'active');
        },
      );

      testWidgets('no lag when the user types a query', (
        WidgetTester tester,
      ) async {
        final SearchInPagePlugin plugin = makePlugin()..query = '';
        await tester.pumpWidget(
          page(plugin, <String>['One Flutter', 'Two Flutter']),
        );
        await tester.pump();

        plugin.query = 'Flutter';
        await tester.pump();
        debugPrint(
          'LAG [$layer] typed query: next frame one=${_styleOf(tester, 'One Flutter')} '
          'two=${_styleOf(tester, 'Two Flutter')}',
        );
        expect(_styleOf(tester, 'One Flutter'), 'active');
        expect(_styleOf(tester, 'Two Flutter'), 'match');
      });
    });
  }
}
