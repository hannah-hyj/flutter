// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:text_plugins/plugins/stage3_plugins.dart';
import 'package:text_plugins/stage_demos.dart';

// The cards that the stage 2 and stage 3 builds of the demo add to the page.

Widget _app(Widget card) {
  return MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: card)),
  );
}

/// The center of the first box of [word] in the text with [key].
Offset _centerOf(WidgetTester tester, Key key, String word) {
  final Finder richText = find.descendant(
    of: find.byKey(key),
    matching: find.byType(RichText),
  );
  final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
    richText.first,
  );
  final String text = tester.widget<Text>(find.byKey(key)).data!;
  final int start = text.indexOf(word);
  expect(start, isNot(-1));
  final List<TextBox> boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: start + word.length),
  );
  return paragraph.localToGlobal(boxes.first.toRect().center);
}

void main() {
  testWidgets('stage 2: a URL in a plain Text opens on tap', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_app(const Stage2DemoCard()));
    expect(find.textContaining('Last link opened: none yet'), findsOneWidget);

    await tester.tapAt(
      _centerOf(tester, const Key('stage2_links_text'), 'https://dart.dev'),
    );
    await tester.pump();
    expect(
      find.textContaining('Last link opened: https://dart.dev'),
      findsOneWidget,
    );
  });

  testWidgets('stage 2: a link in a hidden spoiler does not open', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_app(const Stage2DemoCard()));
    // The spoiler is revealed by the first tap, and the link is not opened.
    await tester.tapAt(
      _centerOf(tester, const Key('stage2_spoiler_text'), 'Dash'),
    );
    await tester.pump();
    expect(find.textContaining('Last link opened: none yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stage 3: a mention is a chip in the line and can be tapped', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_app(const Stage3DemoCard()));
    await tester.pump();
    expect(find.byType(MentionChip), findsNWidgets(2));

    await tester.tap(find.byType(MentionChip).first);
    await tester.pump();
    expect(find.text('Last mention tapped: alice'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
