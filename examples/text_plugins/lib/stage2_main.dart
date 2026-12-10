// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// The stage 2 demo of text plugins: interaction.
//
// This app shows only stage 2 plugins. A stage 2 plugin returns the same data
// class as a stage 1 plugin, a range with a style, and also sets a recognizer,
// a mouse cursor, hover callbacks or a semantics label on it.
//
// Run it with:
//
//   flutter run -t lib/stage2_main.dart -d chrome

import 'package:flutter/material.dart';

import 'plugins/linkify_plugin.dart';
import 'plugins/spoiler_mask_plugin.dart';

void main() {
  runApp(const Stage2DemoApp());
}

/// The stage 2 demo app.
class Stage2DemoApp extends StatelessWidget {
  /// Creates the stage 2 demo app.
  const Stage2DemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Text Plugins, Stage 2: Interaction',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF00696D)),
      ),
      home: const Stage2DemoPage(),
    );
  }
}

/// The one page of the stage 2 demo.
class Stage2DemoPage extends StatefulWidget {
  /// Creates the page.
  const Stage2DemoPage({super.key});

  @override
  State<Stage2DemoPage> createState() => _Stage2DemoPageState();
}

class _Stage2DemoPageState extends State<Stage2DemoPage> {
  // A plugin with state is created once and disposed by its creator.
  late final LinkifyPlugin _linkify = LinkifyPlugin(onOpen: _handleOpen);
  final SpoilerMaskPlugin _spoiler = SpoilerMaskPlugin();

  bool _enableLinks = true;
  bool _enableSpoilers = true;
  final List<String> _opened = <String>[];

  void _handleOpen(String url) {
    setState(() {
      _opened.insert(0, url);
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
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colorScheme.primaryContainer,
        title: const Text('Text Plugins, Stage 2: Interaction'),
      ),
      body: Column(
        children: <Widget>[
          _buildControls(colorScheme),
          Expanded(
            // The plugins are installed once, around the content. Every Text
            // below is an ordinary Text widget.
            //
            // The spoiler plugin is after the link plugin, so it wins on a
            // range that both decorate: a link inside a hidden spoiler cannot
            // be opened.
            child: TextPluginScope.multiple(
              plugins: <TextPlugin>[
                if (_enableLinks) _linkify,
                if (_enableSpoilers) _spoiler,
              ],
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: <Widget>[
                  _buildLinksCard(),
                  const SizedBox(height: 16),
                  _buildSpoilerCard(),
                  const SizedBox(height: 16),
                  _buildBothCard(),
                  const SizedBox(height: 16),
                  _buildSelectionCard(),
                ],
              ),
            ),
          ),
          _buildStatusBar(colorScheme),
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
              'Every text below is a plain Text widget inside one TextPluginScope. A stage 2 '
              'plugin returns a range with a style, as in stage 1, and also a tap '
              'recognizer, a mouse cursor, hover callbacks or a semantics label. The '
              'framework merges them into the span, so hit testing, the cursor and '
              'semantics are what a TextSpan already does.',
              style: TextStyle(fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: <Widget>[
                FilterChip(
                  key: const Key('links_chip'),
                  avatar: const Icon(Icons.link, size: 16),
                  label: const Text('Link plugin'),
                  selected: _enableLinks,
                  onSelected: (bool value) =>
                      setState(() => _enableLinks = value),
                ),
                FilterChip(
                  key: const Key('spoilers_chip'),
                  avatar: const Icon(Icons.visibility_off_outlined, size: 16),
                  label: const Text('Spoiler plugin'),
                  selected: _enableSpoilers,
                  onSelected: (bool value) =>
                      setState(() => _enableSpoilers = value),
                ),
                ActionChip(
                  key: const Key('hide_spoilers'),
                  avatar: const Icon(Icons.refresh, size: 16),
                  label: const Text('Hide the spoilers again'),
                  onPressed: _enableSpoilers ? _spoiler.hideAll : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLinksCard() {
    return const _DemoCard(
      icon: Icons.link,
      title: '1. Links: a URL in plain text can be tapped',
      note:
          'The link plugin finds URLs and gives each one a color, an underline, a tap '
          'recognizer and a hand cursor. Hover a link, then click it.',
      children: <Widget>[
        Text(
          'Read the docs at https://docs.flutter.dev and https://dart.dev, or browse '
          'www.github.com/flutter/flutter for the source of Flutter.',
          key: Key('links_text'),
          style: TextStyle(fontSize: 15, height: 1.5),
        ),
        SizedBox(height: 8),
        // Text inside a widget of Material takes part too.
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.article_outlined),
          title: Text('A ListTile, not written for links'),
          subtitle: Text(
            'Its subtitle has a link as well: https://pub.dev/packages',
          ),
        ),
      ],
    );
  }

  Widget _buildSpoilerCard() {
    return const _DemoCard(
      icon: Icons.visibility_off_outlined,
      title: '2. Tap to reveal: a spoiler',
      note:
          'The spoiler plugin covers the text between two || with a style whose text '
          'color and background color are the same, and reveals it on tap. A screen '
          'reader hears "Spoiler, hidden" until then.',
      children: <Widget>[
        Text(
          'The winner of the match is ||Dash, the Flutter mascot||. '
          'The final score was ||42 to 7||.',
          key: Key('spoiler_text'),
          style: TextStyle(fontSize: 15, height: 1.5),
        ),
      ],
    );
  }

  Widget _buildBothCard() {
    return const _DemoCard(
      icon: Icons.layers_outlined,
      title: '3. Two plugins on one range',
      note:
          'Here a link is inside a spoiler. The spoiler plugin is installed after the '
          'link plugin, so it wins: the first tap reveals the text and does not open '
          'the link. Once revealed, the link can be opened.',
      children: <Widget>[
        Text(
          'The secret page is ||https://flutter.dev/secret|| and nobody knows.',
          key: Key('both_text'),
          style: TextStyle(fontSize: 15, height: 1.5),
        ),
      ],
    );
  }

  Widget _buildSelectionCard() {
    return const _DemoCard(
      icon: Icons.select_all,
      title: '4. In text that can be selected',
      note:
          'This text is in a SelectionArea. A plain click starts a selection there, so '
          'the link plugin asks for Ctrl or Cmd with the click. Drag to select across '
          'the link.',
      children: <Widget>[
        SelectionArea(
          child: Text(
            'Select this sentence, or open https://flutter.dev with Ctrl or Cmd and a click.',
            key: Key('selection_text'),
            style: TextStyle(fontSize: 15, height: 1.5),
          ),
        ),
      ],
    );
  }

  Widget _buildStatusBar(ColorScheme colorScheme) {
    // The status bar reports what the plugins did. It is not text for them.
    return TextPluginScope.none(
      child: Material(
        color: colorScheme.inverseSurface,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: DefaultTextStyle(
            style: TextStyle(
              color: colorScheme.onInverseSurface,
              fontFamily: 'monospace',
              fontSize: 13,
              height: 1.4,
            ),
            child: SizedBox(
              width: double.infinity,
              child: ValueListenableBuilder<String?>(
                valueListenable: _linkify.hoveredUrl,
                builder: (BuildContext context, String? hovered, Widget? child) {
                  return Text(
                    'Hovering: ${hovered ?? 'nothing'}\n'
                    'Last link opened: ${_opened.isEmpty ? 'none yet' : _opened.first}'
                    '${_opened.length > 1 ? '  (${_opened.length} in total)' : ''}',
                    key: const Key('status'),
                  );
                },
              ),
            ),
          ),
        ),
      ),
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
