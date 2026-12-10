// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// The stage 3 demo of text plugins: widgets on text.
//
// This app shows only stage 3 plugins. A stage 3 plugin puts a real widget
// into the line of a text, or over a range of it.
//
// Run it with:
//
//   flutter run -t lib/stage3_main.dart -d chrome

import 'package:flutter/material.dart';

import 'plugins/stage3_plugins.dart';
import 'plugins/stock_ticker_plugin.dart';

void main() {
  runApp(const Stage3DemoApp());
}

/// The stage 3 demo app.
class Stage3DemoApp extends StatelessWidget {
  /// Creates the stage 3 demo app.
  const Stage3DemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Text Plugins, Stage 3: Widgets',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF8E4585)),
      ),
      home: const Stage3DemoPage(),
    );
  }
}

/// The one page of the stage 3 demo.
class Stage3DemoPage extends StatefulWidget {
  /// Creates the page.
  const Stage3DemoPage({super.key});

  @override
  State<Stage3DemoPage> createState() => _Stage3DemoPageState();
}

class _Stage3DemoPageState extends State<Stage3DemoPage> {
  // A plugin with state is created once and disposed by its creator.
  late final MentionPlugin _mentions = MentionPlugin(
    Stage3Way.inlineReplacement,
    onTap: _handleMention,
  );
  final StockTickerPlugin _tickers = StockTickerPlugin(badges: true);
  late final SuggestionMenuPlugin _suggestions = SuggestionMenuPlugin(
    Stage3Way.anchor,
    onAccept: _handleAccept,
  );
  final FrostedSpoilerPlugin _frosted = FrostedSpoilerPlugin(
    Stage3Way.positioned,
  );

  bool _enableMentions = true;
  bool _enableTickers = true;
  bool _enableSuggestions = true;
  bool _enableFrosted = true;

  static const String _initialTypoText =
      'Tap teh underlined word, and a menu opens next to it. Fix teh typo from the menu.';
  String _typoText = _initialTypoText;
  String? _lastMention;

  void _handleMention(String name) {
    setState(() {
      _lastMention = name;
    });
  }

  // A plugin cannot change the text of a Text widget. It tells the app which
  // range the user wants replaced, and the app changes its own string.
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
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colorScheme.primaryContainer,
        title: const Text('Text Plugins, Stage 3: Widgets'),
      ),
      body: Column(
        children: <Widget>[
          _buildControls(colorScheme),
          Expanded(
            // The plugins are installed once, around the content. Every Text
            // below is an ordinary Text widget.
            //
            // The text is built in the widget layer here
            // (TextDecorationLayer.widget), a switch of this prototype: on
            // this branch a render object does not create the widget of a
            // replacement.
            child: TextPluginScope.multiple(
              decorationLayer: TextDecorationLayer.widget,
              plugins: <TextPlugin>[
                if (_enableTickers) _tickers,
                if (_enableMentions) _mentions,
                if (_enableSuggestions) _suggestions,
                if (_enableFrosted) _frosted,
              ],
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: <Widget>[
                  _buildMentionCard(),
                  const SizedBox(height: 16),
                  _buildTickerCard(),
                  const SizedBox(height: 16),
                  _buildSuggestionCard(),
                  const SizedBox(height: 16),
                  _buildFrostedCard(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControls(ColorScheme colorScheme) {
    return Material(
      color: colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'Every text below is a plain Text widget inside one TextPluginScope. A stage 3 '
              'plugin puts a real widget into the line of a text, or over a range of it. '
              'Turn a plugin off to see the text as the app wrote it.',
              style: TextStyle(fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                FilterChip(
                  key: const Key('mentions_chip'),
                  avatar: const Icon(Icons.alternate_email, size: 16),
                  label: const Text('Mention chips'),
                  selected: _enableMentions,
                  onSelected: (bool value) =>
                      setState(() => _enableMentions = value),
                ),
                FilterChip(
                  key: const Key('tickers_chip'),
                  avatar: const Icon(Icons.show_chart, size: 16),
                  label: const Text('Ticker badges'),
                  selected: _enableTickers,
                  onSelected: (bool value) =>
                      setState(() => _enableTickers = value),
                ),
                FilterChip(
                  key: const Key('suggestions_chip'),
                  avatar: const Icon(Icons.spellcheck, size: 16),
                  label: const Text('Suggestion menu'),
                  selected: _enableSuggestions,
                  onSelected: (bool value) =>
                      setState(() => _enableSuggestions = value),
                ),
                FilterChip(
                  key: const Key('frosted_chip'),
                  avatar: const Icon(Icons.blur_on, size: 16),
                  label: const Text('Frosted spoiler'),
                  selected: _enableFrosted,
                  onSelected: (bool value) =>
                      setState(() => _enableFrosted = value),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMentionCard() {
    return _DemoCard(
      icon: Icons.alternate_email,
      title: '1. A widget in the line: mention chips',
      note:
          'The mention plugin replaces each @name with a chip widget. The chip is a '
          'real widget: it has its own ink, its own state, and it can be tapped. The '
          'line wraps around it.',
      children: <Widget>[
        const Text(
          'Thanks @alice and @bob for the review, and @carol for the design of this page.',
          key: Key('mention_text'),
          style: TextStyle(fontSize: 15, height: 1.8),
        ),
        const SizedBox(height: 8),
        TextPluginScope.none(
          child: Text(
            'Last mention tapped: ${_lastMention ?? 'none yet'}',
            key: const Key('mention_status'),
            style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
          ),
        ),
      ],
    );
  }

  Widget _buildTickerCard() {
    return const _DemoCard(
      icon: Icons.show_chart,
      title: '2. A widget in the line: stock ticker badges',
      note:
          'The ticker plugin replaces each symbol with a rounded badge that shows the '
          'price change. A text style cannot draw a rounded badge with padding. In '
          'stage 1 the same plugin can only give the symbol a background color.',
      children: <Widget>[
        Text(
          'Markets today: GOOG and NVDA are up, while TSLA and AMZN are down. '
          'AAPL and MSFT report earnings next week.',
          key: Key('ticker_text'),
          style: TextStyle(fontSize: 15, height: 1.8),
        ),
      ],
    );
  }

  Widget _buildSuggestionCard() {
    return _DemoCard(
      icon: Icons.spellcheck,
      title: '3. A widget next to a word: a suggestion menu',
      note:
          'The suggestion plugin underlines "teh". A tap opens a menu that is anchored '
          'to the word. The plugin does not change the text itself: it tells the app '
          'which range to replace.',
      children: <Widget>[
        Text(
          _typoText,
          key: const Key('typo_text'),
          style: const TextStyle(fontSize: 15, height: 1.5),
        ),
        TextPluginScope.none(
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('reset_typos'),
              onPressed: _typoText == _initialTypoText
                  ? null
                  : () => setState(() => _typoText = _initialTypoText),
              child: const Text('Reset the typos'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFrostedCard() {
    return const _DemoCard(
      icon: Icons.blur_on,
      title: '4. A widget over a range: a frosted spoiler',
      note:
          'The frosted spoiler plugin places a blur widget over the text between {{ and '
          '}}. A blur of what is behind it is something a widget can do and a text '
          'style cannot. Tap the blur to reveal the text.',
      children: <Widget>[
        Text(
          'The ending of the story: {{the gardener was the heir all along}}. '
          'Do not tell anyone.',
          key: Key('frosted_text'),
          style: TextStyle(fontSize: 15, height: 1.5),
        ),
      ],
    );
  }
}

class _DemoCard extends StatelessWidget {
  const _DemoCard({
    required this.icon,
    required this.title,
    required this.note,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // The title and the note explain the demo. The plugins are not
            // given them.
            TextPluginScope.none(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(icon, size: 20, color: colorScheme.primary),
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
                  const SizedBox(height: 6),
                  Text(
                    note,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: colorScheme.onSurfaceVariant,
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
