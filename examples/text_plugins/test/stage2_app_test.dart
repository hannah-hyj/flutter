// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:text_plugins/stage2_main.dart';

// The stage 2 demo app: links and spoilers on plain Text widgets.

/// A point on the first character of [word] in the text with [key].
Offset _centerOf(WidgetTester tester, Key key, String word) {
  final Finder richText = find.descendant(
    of: find.byKey(key),
    matching: find.byType(RichText),
  );
  final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
    richText.first,
  );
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

String _status(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('status'))).data!;

Future<void> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1000, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const Stage2DemoApp());
}

void main() {
  testWidgets('a URL in a plain Text opens on tap', (
    WidgetTester tester,
  ) async {
    await _pumpApp(tester);
    expect(_status(tester), contains('Last link opened: none yet'));

    await tester.tapAt(
      _centerOf(tester, const Key('links_text'), 'https://dart.dev'),
    );
    await tester.pump();
    expect(_status(tester), contains('Last link opened: https://dart.dev'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('without the link plugin a URL is plain text', (
    WidgetTester tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.byKey(const Key('links_chip')));
    await tester.pump();

    await tester.tapAt(
      _centerOf(tester, const Key('links_text'), 'https://dart.dev'),
    );
    await tester.pump();
    expect(_status(tester), contains('Last link opened: none yet'));
  });

  testWidgets('a link in a spoiler opens only after the spoiler is revealed', (
    WidgetTester tester,
  ) async {
    await _pumpApp(tester);
    final Offset link = _centerOf(
      tester,
      const Key('both_text'),
      'flutter.dev/secret',
    );

    // The first tap reveals the text.
    await tester.tapAt(link);
    await tester.pump();
    expect(_status(tester), contains('Last link opened: none yet'));

    // The second tap is on a link that can be seen.
    await tester.tapAt(
      _centerOf(tester, const Key('both_text'), 'flutter.dev/secret'),
    );
    await tester.pump();
    expect(
      _status(tester),
      contains('Last link opened: https://flutter.dev/secret'),
    );
    expect(tester.takeException(), isNull);
  });
}
