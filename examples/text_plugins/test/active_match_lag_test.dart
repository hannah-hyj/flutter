// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// The counterpart of the test with the same name on the inline-span branch:
// with painters, the active match has its color in the frame in which a text
// appears.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:text_plugins/plugins/search_in_page_plugin.dart';

const Color _match = Color(0xFFFFFF00);
const Color _active = Color(0xFFFF8800);

String _styleOf(WidgetTester tester, String text) {
  final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
    find.byWidgetPredicate(
      (Widget widget) =>
          widget is RichText &&
          widget.text.toPlainText(includeSemanticsLabels: false) == text,
    ),
  );
  bool paintsColor(Color color) {
    // ignore: unnecessary_cast
    final matcher = (paints..rrect(color: color)) as Matcher;
    return matcher.matches(paragraph, <dynamic, dynamic>{});
  }

  if (paintsColor(_active)) {
    return 'active';
  }
  if (paintsColor(_match)) {
    return 'match';
  }
  return 'none';
}

void main() {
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

    await tester.pumpWidget(
      page(plugin, <String>['Top Flutter', 'Bottom Flutter']),
    );
    final String top = _styleOf(tester, 'Top Flutter');
    final String bottom = _styleOf(tester, 'Bottom Flutter');
    debugPrint('LAG [painter] inserted above: frame 1 top=$top bottom=$bottom');
    expect(top, 'active');
    expect(bottom, 'match');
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
    debugPrint('LAG [painter] first match appears: frame 1 $inFrame1');
    expect(inFrame1, 'active');
  });
}
