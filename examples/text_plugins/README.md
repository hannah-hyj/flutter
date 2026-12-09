# Flutter Text Plugins Demo (`examples/text_plugins`)

An interactive demo of the text plugin design of
[RFC 170, Composable Text Plugins in Flutter](https://github.com/flutter/rfc/pull/35):
`TextPluginScope`, `TextPlugin`, `TextDelegate` and one data class for what a
plugin wants done to a range of text.

A plugin in this design does not paint. It returns ranges with styles, and the
framework merges them into the `InlineSpan` of the text. This branch is the
prototype of that design, so some names are older than the ones in the RFC:
`TextSpanDecoration` here is `TextAttribute` there, and `buildDecorations` is
`buildAttributes`.

## One app, three demos

The demo is one app that is built three times, with
`--dart-define=TEXT_PLUGIN_DEMO_STAGE=1`, `2` or `3`. Each build shows
everything of the stages before it.

| Stage | Live demo | What it adds | Code |
| :-- | :-- | :-- | :-- |
| 1. Decoration | <https://text-plugin-mvp-demo.web.app> | A plugin restyles a range: search, stock tickers, spell check, read aloud, and a plugin that only reads text | [`lib/main.dart`](lib/main.dart), [`lib/plugins/search_in_page_plugin.dart`](lib/plugins/search_in_page_plugin.dart), [`stock_ticker_plugin.dart`](lib/plugins/stock_ticker_plugin.dart), [`spellcheck_linter_plugin.dart`](lib/plugins/spellcheck_linter_plugin.dart), [`read_aloud_plugin.dart`](lib/plugins/read_aloud_plugin.dart), [`seo_extractor_plugin.dart`](lib/plugins/seo_extractor_plugin.dart) |
| 2. Interaction | <https://text-plugin-annotations-demo.web.app> | A range takes a tap, a mouse cursor and a semantics label: links, and a spoiler that is revealed on tap | [`lib/stage_demos.dart`](lib/stage_demos.dart), [`linkify_plugin.dart`](lib/plugins/linkify_plugin.dart), [`spoiler_mask_plugin.dart`](lib/plugins/spoiler_mask_plugin.dart) |
| 3. Widgets | <https://text-plugin-widget-demo.web.app> | A widget in the line or over a range: mention chips, a suggestion menu, a frosted spoiler | [`lib/stage_demos.dart`](lib/stage_demos.dart), [`stage3_plugins.dart`](lib/plugins/stage3_plugins.dart) |

The search bar is ordinary Material widgets in
[`lib/widgets/search_in_page_bar.dart`](lib/widgets/search_in_page_bar.dart).
The search plugin itself builds no widgets.

The stage 3 card builds its text in the widget layer
(`TextDecorationLayer.widget`), a switch of this prototype. On this branch a
render object does not create the widget of a replacement. The version in
which it does is on the branch `text-plugin-span-stage3-element`.

The framework side of the prototype is in
[`packages/flutter/lib/src/painting/text_span_decoration.dart`](../../packages/flutter/lib/src/painting/text_span_decoration.dart),
[`packages/flutter/lib/src/rendering/text_plugin.dart`](../../packages/flutter/lib/src/rendering/text_plugin.dart)
and
[`packages/flutter/lib/src/widgets/text_plugin.dart`](../../packages/flutter/lib/src/widgets/text_plugin.dart).

## Running the demo

From the root of the Flutter repository:

```bash
./bin/flutter run -t examples/text_plugins/lib/main.dart -d chrome
# Stage 2 or stage 3:
./bin/flutter run -t examples/text_plugins/lib/main.dart -d chrome --dart-define=TEXT_PLUGIN_DEMO_STAGE=3
```

## Running the tests

```bash
cd examples/text_plugins
../../bin/flutter test
```
