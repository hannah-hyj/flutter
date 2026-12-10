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

## Three demo apps

There are three apps, one for each stage of the design. Each shows only the
plugins of its own stage. They are three entry points in this folder, and they
share the plugins in [`lib/plugins`](lib/plugins).

| Stage | Live demo | What it shows | App | Plugins |
| :-- | :-- | :-- | :-- | :-- |
| 1. Decoration | <https://text-plugin-mvp-demo.web.app> | A plugin restyles a range: find-in-page, stock tickers, spell check, read aloud, and a plugin that only reads text | [`lib/main.dart`](lib/main.dart) | [`search_in_page_plugin.dart`](lib/plugins/search_in_page_plugin.dart), [`stock_ticker_plugin.dart`](lib/plugins/stock_ticker_plugin.dart), [`spellcheck_linter_plugin.dart`](lib/plugins/spellcheck_linter_plugin.dart), [`read_aloud_plugin.dart`](lib/plugins/read_aloud_plugin.dart), [`seo_extractor_plugin.dart`](lib/plugins/seo_extractor_plugin.dart) |
| 2. Interaction | <https://text-plugin-annotations-demo.web.app> | A range takes a tap, a mouse cursor and a semantics label: links, and a spoiler that is revealed on tap | [`lib/stage2_main.dart`](lib/stage2_main.dart) | [`linkify_plugin.dart`](lib/plugins/linkify_plugin.dart), [`spoiler_mask_plugin.dart`](lib/plugins/spoiler_mask_plugin.dart) |
| 3. Widgets | <https://text-plugin-widget-demo.web.app> | A widget in the line or over a range: mention chips, stock ticker badges, a suggestion menu, a frosted spoiler | [`lib/stage3_main.dart`](lib/stage3_main.dart) | [`stage3_plugins.dart`](lib/plugins/stage3_plugins.dart), [`stock_ticker_plugin.dart`](lib/plugins/stock_ticker_plugin.dart) with `badges: true` |

In the stage 1 app, the search bar is ordinary Material widgets in
[`lib/widgets/search_in_page_bar.dart`](lib/widgets/search_in_page_bar.dart).
The search plugin itself builds no widgets.

The stage 3 app builds its text in the widget layer
(`TextDecorationLayer.widget`), a switch of this prototype. On this branch a
render object does not create the widget of a replacement. The version in
which it does is on the branch `text-plugin-span-stage3-element`.

The framework side of the prototype is in
[`packages/flutter/lib/src/painting/text_span_decoration.dart`](../../packages/flutter/lib/src/painting/text_span_decoration.dart),
[`packages/flutter/lib/src/rendering/text_plugin.dart`](../../packages/flutter/lib/src/rendering/text_plugin.dart)
and
[`packages/flutter/lib/src/widgets/text_plugin.dart`](../../packages/flutter/lib/src/widgets/text_plugin.dart).

## Running the demos

From the root of the Flutter repository:

```bash
cd examples/text_plugins
../../bin/flutter run -d chrome                           # stage 1
../../bin/flutter run -d chrome -t lib/stage2_main.dart   # stage 2
../../bin/flutter run -d chrome -t lib/stage3_main.dart   # stage 3
```

## Running the tests

```bash
cd examples/text_plugins
../../bin/flutter test
```
