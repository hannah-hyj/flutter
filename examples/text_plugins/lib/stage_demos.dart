// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter/material.dart';

import 'plugins/linkify_plugin.dart';
import 'plugins/spoiler_mask_plugin.dart';
import 'plugins/stage3_plugins.dart';

/// Which stage of the text plugin design this build of the demo shows.
///
/// The demo is one app that is built three times:
///
///  * 1 (the default): stage 1 only, a plugin restyles a range.
///  * 2: also stage 2, a range takes a tap, a cursor and a semantics label.
///  * 3: also stage 3, a widget in the line or over a range.
///
/// Pass it with `--dart-define=TEXT_PLUGIN_DEMO_STAGE=2`.
const int demoStage = int.fromEnvironment(
  'TEXT_PLUGIN_DEMO_STAGE',
  defaultValue: 1,
);

/// The name of the stage that this build shows, for the title of the app.
const String demoStageName = demoStage <= 1
    ? 'Stage 1: decoration'
    : demoStage == 2
    ? 'Stage 2: interaction'
    : 'Stage 3: widgets';

class _DemoCard extends StatelessWidget {
  const _DemoCard({
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextPluginScope.none(
              child: Row(
                children: <Widget>[
                  Icon(
                    icon,
                    size: 20,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    // A note explains the demo. It is not text that the plugins should
    // decorate.
    return TextPluginScope.none(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Stage 2: the same data class as stage 1, with a recognizer, a mouse cursor,
/// hover callbacks and a semantics label.
///
/// The plugins of this card are added to those of the page with a nested
/// [TextPluginScope], so the text of the card is also searched and the stock
/// tickers in it are also highlighted.
class Stage2DemoCard extends StatefulWidget {
  /// Creates the stage 2 card.
  const Stage2DemoCard({super.key});

  @override
  State<Stage2DemoCard> createState() => _Stage2DemoCardState();
}

class _Stage2DemoCardState extends State<Stage2DemoCard> {
  late final LinkifyPlugin _linkify = LinkifyPlugin(onOpen: _handleOpen);
  final SpoilerMaskPlugin _spoiler = SpoilerMaskPlugin();
  String? _lastOpened;

  void _handleOpen(String url) {
    setState(() {
      _lastOpened = url;
    });
  }

  @override
  void dispose() {
    _linkify.dispose();
    _spoiler.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _DemoCard(
      icon: Icons.touch_app_outlined,
      title: 'Stage 2: Interaction (links and a spoiler, on plain Text)',
      children: <Widget>[
        const _Note(
          'These are plain Text widgets. A link plugin gives each URL a style, a tap '
          'recognizer and a mouse cursor. A spoiler plugin covers the text between two '
          '|| with a style and reveals it on tap. Both return the same data class as a '
          'stage 1 plugin, with more fields set.',
        ),
        // The spoiler plugin is after the link plugin, so it wins on a range
        // that both decorate: a link inside a hidden spoiler cannot be opened.
        TextPluginScope.multiple(
          plugins: <TextPlugin>[_linkify, _spoiler],
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Read the docs at https://docs.flutter.dev and https://dart.dev, or '
                'browse www.github.com/flutter/flutter for the source of Flutter.',
                key: Key('stage2_links_text'),
                style: TextStyle(fontSize: 15, height: 1.5),
              ),
              SizedBox(height: 8),
              Text(
                'Spoiler: the winner of the match is ||Dash, the Flutter mascot||. '
                'Tap the cover to reveal it. A link in a spoiler stays hidden too: '
                '||https://flutter.dev/secret||.',
                key: Key('stage2_spoiler_text'),
                style: TextStyle(fontSize: 15, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextPluginScope.none(
          child: ValueListenableBuilder<String?>(
            valueListenable: _linkify.hoveredUrl,
            builder: (BuildContext context, String? hovered, Widget? child) {
              return Text(
                'Hovering: ${hovered ?? 'nothing'}\n'
                'Last link opened: ${_lastOpened ?? 'none yet'}',
                key: const Key('stage2_status'),
                style: const TextStyle(
                  fontSize: 13,
                  fontFamily: 'monospace',
                  height: 1.4,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Stage 3: a plugin puts a widget in the line, or over a range.
///
/// The card builds its text in the widget layer
/// ([TextDecorationLayer.widget]), because on this branch a render object does
/// not create the widget of a replacement.
class Stage3DemoCard extends StatefulWidget {
  /// Creates the stage 3 card.
  const Stage3DemoCard({super.key});

  @override
  State<Stage3DemoCard> createState() => _Stage3DemoCardState();
}

class _Stage3DemoCardState extends State<Stage3DemoCard> {
  late final MentionPlugin _mentions = MentionPlugin(
    Stage3Way.inlineReplacement,
    onTap: _handleMention,
  );
  final FrostedSpoilerPlugin _frosted = FrostedSpoilerPlugin(
    Stage3Way.positioned,
  );
  late final SuggestionMenuPlugin _suggestions = SuggestionMenuPlugin(
    Stage3Way.anchor,
    onAccept: _handleAccept,
  );

  static const String _initialTypoText =
      'Tap teh underlined word to fix teh typo.';
  String _typoText = _initialTypoText;
  String? _lastMention;

  void _handleMention(String name) {
    setState(() {
      _lastMention = name;
    });
  }

  void _handleAccept(TextDelegate delegate, TextRange range) {
    setState(() {
      _typoText = _typoText.replaceRange(range.start, range.end, 'the');
    });
  }

  @override
  void dispose() {
    _suggestions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _DemoCard(
      icon: Icons.widgets_outlined,
      title: 'Stage 3: Widgets (a chip in the line, a menu, a frosted cover)',
      children: <Widget>[
        const _Note(
          'Still plain Text widgets. A mention plugin replaces each @name with a chip '
          'widget in the line. A suggestion plugin opens a menu at a misspelled word. '
          'A frosted spoiler plugin places a blur widget over the text between {{ and '
          '}}, which a text style cannot draw.',
        ),
        TextPluginScope.multiple(
          decorationLayer: TextDecorationLayer.widget,
          plugins: <TextPlugin>[_mentions, _suggestions, _frosted],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Thanks @alice and @bob for the review of this page.',
                key: Key('stage3_mention_text'),
                style: TextStyle(fontSize: 15, height: 1.8),
              ),
              const SizedBox(height: 8),
              Text(
                _typoText,
                key: const Key('stage3_typo_text'),
                style: const TextStyle(fontSize: 15, height: 1.5),
              ),
              const SizedBox(height: 8),
              const Text(
                'The ending of the story: {{the butler did it}}. Tap the blur to reveal it.',
                key: Key('stage3_frosted_text'),
                style: TextStyle(fontSize: 15, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextPluginScope.none(
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Last mention tapped: ${_lastMention ?? 'none yet'}',
                  key: const Key('stage3_status'),
                  style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
                ),
              ),
              TextButton(
                onPressed: _typoText == _initialTypoText
                    ? null
                    : () {
                        setState(() {
                          _typoText = _initialTypoText;
                        });
                      },
                child: const Text('Reset typos'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
