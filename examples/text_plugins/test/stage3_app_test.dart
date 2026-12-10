// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:text_plugins/plugins/stage3_plugins.dart';
import 'package:text_plugins/stage3_main.dart';

// The stage 3 demo app: widgets in the line of a plain Text, and over it.

/// The paragraph of the text with [key].
RenderParagraph _paragraph(WidgetTester tester, Key key) {
  final Finder richText = find.descendant(
    of: find.byKey(key),
    matching: find.byType(RichText),
  );
  return tester.renderObject<RenderParagraph>(richText.first);
}

/// A point on the first character of [word] in the text with [key]. The offsets
/// are those of the text that is laid out, which has a placeholder character
/// for each widget in the line.
Offset _centerOf(WidgetTester tester, Key key, String word) {
  final RenderParagraph paragraph = _paragraph(tester, key);
  final String text = paragraph.text.toPlainText(includeSemanticsLabels: false);
  final int start = text.indexOf(word);
  expect(start, isNot(-1), reason: '"$word" is not in "$text"');
  // The middle of the first character. The middle of the word can be the
  // edge between two characters, and a tap exactly on an edge hits neither.
  final List<TextBox> boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: start + 1),
  );
  return paragraph.localToGlobal(boxes.first.toRect().center);
}

Future<void> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1000, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const Stage3DemoApp());
  await tester.pump();
}

void main() {
  testWidgets('a mention is a chip in the line and can be tapped', (
    WidgetTester tester,
  ) async {
    await _pumpApp(tester);
    expect(find.byType(MentionChip), findsNWidgets(3));

    await tester.tap(find.byType(MentionChip).first);
    await tester.pump();
    expect(find.text('Last mention tapped: alice'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without the mention plugin the name is plain text', (
    WidgetTester tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.byKey(const Key('mentions_chip')));
    await tester.pump();
    expect(find.byType(MentionChip), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a ticker symbol is a widget in the line', (
    WidgetTester tester,
  ) async {
    await _pumpApp(tester);
    final String laidOut = _paragraph(
      tester,
      const Key('ticker_text'),
    ).text.toPlainText(includeSemanticsLabels: false);
    // Each of the six symbols is one placeholder in the text that is laid out.
    expect(laidOut, isNot(contains('GOOG')));
    expect('\uFFFC'.allMatches(laidOut), hasLength(6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the suggestion menu opens at the word and the app replaces it', (
    WidgetTester tester,
  ) async {
    await _pumpApp(tester);
    expect(find.byType(SuggestionMenu), findsNothing);

    await tester.tapAt(_centerOf(tester, const Key('typo_text'), 'teh'));
    await tester.pump();
    expect(find.byType(SuggestionMenu), findsOneWidget);

    await tester.tap(find.byType(SuggestionMenu));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('typo_text'))).data,
      startsWith('Tap the underlined word'),
    );
    expect(tester.takeException(), isNull);
  });
}
