# Composable Text Plugins in Flutter: the inline-span design

**Status:** written on 2026-11-30 as the span design in full. On 2026-12-02 it was chosen over the painter design, and RFC 170 ([flutter/rfc#35](https://github.com/flutter/rfc/pull/35)) is rewritten from it. Where the two differ, the RFC is the current text.
**Branch:** [`text-plugin-mvp-inline-span`](https://github.com/hannah-hyj/flutter/tree/text-plugin-mvp-inline-span)
**Evidence:** [text_plugins_inline_span_report.md](./text_plugins_inline_span_report.md), called "the report" below.

> [!NOTE]
> There were two designs for text plugins. In the painter design (prototype on `text-plugin-mvp`), a plugin **paints**: it gets a canvas and the layout of the text. In the one described here, a plugin **describes**: it returns ranges with styles, and the framework merges them into the `InlineSpan` of the text. "RFC 170" in the comparisons below means the painter revision of the RFC.
>
> Every claim about behavior is tied to the prototype. [Appendix A](#appendix-a-what-was-verified) says what was run and what was only read. [Section 10](#10-where-the-prototype-differs-from-this-document) lists where the prototype is not yet what this document describes.

## Overview

This design proposes a composable text plugin system centered on `TextPluginScope`, `TextPlugin`, `TextDelegate` and one data class, `TextSpanDecoration`.

A `TextPluginScope` attaches plugins to every `Text`, `RichText` and `EditableText` below it. A plugin is told about each text, reads its plain text, and returns a list of decorations: a range of that text, and what to do with it. `RenderParagraph` and `RenderEditable` merge the decorations of all plugins into the span they lay out. Nothing new is painted. The text draws its decorations in the way it draws any styled text.

The one fact that explains most of this design, and most of its differences from the painter design: **a painter is an input to paint, a span is an input to layout.**

Text plugins are planned in three stages. With spans the stages are not three mechanisms. They are one data class that gets more fields, plus what spans cannot cover.

| Stage | What a plugin can do | How | Status on the prototype |
| :--- | :--- | :--- | :--- |
| 1. Decoration | Restyle a range: background, underline, also the color and weight of the glyphs | `TextSpanDecoration(range, style)` | Built and tested, in static text and text fields |
| 2. Interaction | Tap, cursor, hover, a label for a screen reader | More fields of the same class: `recognizer`, `mouseCursor`, `onEnter`, `onExit`, `semanticsLabel` | Built and tested in static text. Not possible in an editable field, no keyboard focus |
| 3. Widgets | A widget in the line, or anchored to a word | One more field: `replacement` | Built and tested in static text. A widget over a range, and anything in a text field, needs a separate host |

Find-in-page (`Ctrl+F`) is the urgent use case, and it only needs stage 1.

## Table of contents

- [1. Problem statement and motivation](#1-problem-statement-and-motivation)
- [2. Design goals](#2-design-goals)
- [3. Stage 1: architecture](#3-stage-1-architecture)
- [4. Stage 2: interaction](#4-stage-2-interaction)
- [5. Stage 3: widgets](#5-stage-3-widgets)
- [6. Deep dives](#6-deep-dives)
- [7. Performance](#7-performance)
- [8. Against the painter design](#8-against-the-painter-design)
- [9. Open questions](#9-open-questions)
- [10. Where the prototype differs from this document](#10-where-the-prototype-differs-from-this-document)
- [Appendix A: What was verified](#appendix-a-what-was-verified)

---

## 1. Problem statement and motivation

Flutter applications often need cross-cutting text features that inspect, decorate, or attach interactions to text across a page or widget subtree.

1. Find-in-page search locates all matches across separate [Text](https://github.com/flutter/flutter/blob/master/packages/flutter/lib/src/widgets/text.dart) and [RichText](https://github.com/flutter/flutter/blob/master/packages/flutter/lib/src/widgets/basic.dart) widgets. It also paints active and passive highlights and scrolls the active match into view.

2. Entity and pattern decoration highlights stock tickers (`GOOG`, `AAPL`), hashtags, mentions, or citations without mutating the source string. Callers do not need to pre-tokenize `TextSpan` trees.

3. Automatic linkification detects URLs (`https://...`, `www....`) in plain `Text` widgets, paints link underlines, and handles tap gestures.

4. Live content and SEO extraction indexes visible text across a subtree to generate Schema.org JSON-LD metadata, reading-time analytics, or crawler snapshots.

Items 1, 2 and 4 only need to read text and restyle it, so stage 1 covers them. Item 3 needs a tap, and a link also has to be a link for a screen reader, so it is a stage 2 use case ([Section 4](#4-stage-2-interaction)).

### 1.1 Why custom `Text` subclasses fail

Historically, package authors solved these problems by creating custom replacement widgets such as `LinkifyText`, `SearchableText`, and `ParsedText`. That approach fails in production apps for three reasons.

First, custom widgets do not compose. A developer cannot combine `LinkifyText` from one package with `StockTickerText` from another package on the same paragraph.

Second, replacing widgets requires invasive refactoring. Developers must replace every `Text` widget in the app, including those inside third-party packages or Material and Cupertino components (`ListTile`, `Card`, `DataTable`).

Third, individual text widgets lack document-level coordination unless paired with custom ancestor state management.

Cross-cutting text features therefore belong in an ambient, composable plugin pipeline attached via `InheritedWidget` (`TextPluginScope`). [RenderParagraph](https://github.com/flutter/flutter/blob/master/packages/flutter/lib/src/rendering/paragraph.dart) and [RenderEditable](https://github.com/flutter/flutter/blob/master/packages/flutter/lib/src/rendering/editable.dart) execute this pipeline directly, leaving standard `Text`, `RichText`, and `EditableText` widgets unchanged.

### 1.2 Historical context, prior art, and acknowledgments

This design builds on years of prototyping and architectural discussions across the Flutter team. We want to thank **Michael Goderbauer (`@goderbauer`)**, **Renzo Olivares (`@Renzo-Olivares`)**, and **Kevin Moore (`@kevmoo`)** for their work in this area.

#### 1. Michael Goderbauer's original Text Plugins proposal (November 2023)

In late 2023, **Michael Goderbauer** authored the original [Text Plugins One-Pager](https://docs.google.com/document/d/1doToFSPGJO29_FJ-VE7mD6XiNgF-s2xVaIi-UC495m8/edit?tab=t.0) after building an early [Find-in-Page web demo](https://goderbauer.github.io/demos/find-in-page/) with a custom `SearchableText` widget.

Goderbauer recognized that `SearchableText` could not compose with SEO text extraction, auto-linkification, or stock ticker highlighting. It also could not reach `Text` widgets inside third-party packages. He proposed the three core abstractions used in this design: `TextPluginScope`, `TextPlugin` (`didAddText`, `didUpdateText`, `didRemoveText`), and `TextDelegate` (`text`, `foregroundPainter`, `backgroundPainter`, `getBoxesForSelection`, `handleEvent`).

#### 2. Renzo Olivares's `Ctrl+F` and `TextPluginScope` prototype

**Renzo Olivares** turned the one-pager into a working framework prototype on his [text-plugins-alt](https://github.com/Renzo-Olivares/flutter/tree/text-plugins-alt) branch. His branch demonstrated end-to-end `Ctrl+F` (`SearchInPagePlugin`) alongside selection highlighting (`_SelectionHighlightTextPlugin`).

Renzo's prototype solved several rendering-layer problems that we carry forward here. He made `TextDelegate` implement `Listenable` (notifying plugins after `RenderParagraph.performLayout`) and `Comparable<TextDelegate>` (sorting delegates in visual document order via a Lowest Common Ancestor walk of the `RenderObject` tree).

He also exposed `placeholderRanges` (`includePlaceholders: false`) so regex and substring queries do not match across `WidgetSpan` `0xFFFC` boundaries, and added `ensureVisible()` to scroll active matches into view. Finally, he prototyped `_SelectionHighlightTextPlugin` inside `SelectableRegion` to test whether selection highlighting could use the `TextPlugin` paint pipeline.

#### 3. Kevin Moore's Find-in-Page experiment

**Kevin Moore** built an end-to-end `Ctrl+F` and `Cmd+F` prototype ([PR #193186](https://github.com/flutter/flutter/pull/193186), [RFC #25](https://github.com/flutter/rfc/pull/25)) that implemented Find-in-Page on top of `SelectableRegion`, `SelectionRegistrar`, and `RenderParagraph`'s internal `_SelectableFragment`.

This experiment validated developer demand and surfaced key edge cases, including offscreen lazy sliver discovery and `Semantics` label search. It also showed why `SelectableRegion` could not be the underlying foundation.

Adding search-specific properties (`searchHighlightColor`, `setSearchHighlights`) directly onto `Text`, `RenderParagraph`, and `Selectable` solved `Ctrl+F` in isolation. However, it could not generalize to linkification, spellcheck, or custom highlights, and could not support `EditableText` (`TextField`), which does not register with an ancestor `SelectableRegion`.

In addition, `_SelectableFragment` requires a `SelectionRegistrar`. Searching non-selectable pages required wrapping the subtree in a hidden "find-only" `SelectableRegion` (`_enableSelection: false`). That wrapper still added extra `SelectionContainer` elements per `Text` widget and required special logic to suppress selection cursors, focus changes, and gesture recognizers. These findings motivated unifying our work around `TextPluginScope`.

### 1.3 A note on the name

A **text plugin** in this document is a Dart object that observes and decorates text inside a Flutter app. It has no native code and it is not a package.

It is unrelated to a **Flutter plugin**, which is a package that contains platform-specific code. The name is kept because it follows the earlier text plugin proposals listed above. Where the two could be confused, this document always says "text plugin".

---

## 2. Design goals

### 2.1 Goals

- Existing `Text('...')`, `Text.rich(...)`, `RichText` and `EditableText` (`TextField`) take part when they are inside a `TextPluginScope`. No widget has to be replaced.
- Static text and editable text both support plugins, and decorations follow the text while the user types.
- Several plugins can decorate the same text. Each computes its ranges against the text that the app wrote, whatever the other plugins do.
- A plugin author does not have to know how text is laid out. No boxes, no line breaks, no bidi runs, no trailing spaces at the end of a line. A plugin names a range and picks a style.
- The app does not see the plugins. The span that the app gave to a text stays what the app made.
- Subtrees such as toolbars or a search field can opt out with `TextPluginScope.none` or `TextPluginScope.exclude`.
- A text that has no decoration costs nothing beyond a null check.

### 2.2 Non-goals

- The framework does not provide every plugin. It provides the mechanism and one plugin, `SearchInPagePlugin`.
- Shapes that a `TextStyle` cannot express: a rounded or padded highlight, a border around a match, a box around a paragraph. [Section 8](#8-against-the-painter-design) says what is given up, and [Section 9](#9-open-questions) asks whether a painter should exist next to this.
- `TextPlugin` is not a security or redaction mechanism. A plugin gets no delegate for a password field ([Section 6.7](#67-text-that-a-plugin-is-not-given)), and that is the only protection.
- Text that is drawn by a platform view is out of scope.

### 2.3 The principle

A plugin says *what* should be done to a range. The framework decides *how* and *when* it is drawn. Three things follow, and each one comes back in this document:

1. The API is small, and it reuses what `TextSpan` already does for styles, taps, cursors and semantics.
2. A plugin cannot draw anything that a span cannot express.
3. A decoration is known before the text is laid out, so the lifecycle of a plugin runs before layout ([Section 3.8](#38-the-lifecycle-and-the-frame)).

---

## 3. Stage 1: architecture

### 3.1 Layers and files

| Layer | File | Public symbols | Responsibility |
| :--- | :--- | :--- | :--- |
| Painting | `painting/text_span_decoration.dart` (new) | `TextSpanDecoration`, `decorateTextSpan`, `DecoratedTextSpan` | The data class, and the merge of decorations into an `InlineSpan` tree |
| Rendering | `rendering/text_plugin.dart` (new) | `TextPlugin`, `TextDelegate`, `TextDelegateHostMixin` | The plugin interface, the delegate of a text for a plugin, and the mixin through which a render object asks its plugins and applies the result |
| Rendering | `rendering/paragraph.dart`, `rendering/editable.dart` | `textPlugins` | Use the mixin. Lay out and paint the decorated span |
| Widgets | `widgets/text_plugin.dart` (new) | `TextPluginScope` | Installs plugins for a subtree |
| Widgets | `widgets/basic.dart`, `widgets/editable_text.dart` | | Pass the plugins of the scope to the render object |

Nothing changes in `RendererBinding` or in the frame pipeline.

### 3.2 `TextPlugin`

```dart
abstract class TextPlugin {
  const TextPlugin();

  bool get needsOffscreenContent => false; // Section 6.6

  // A text appeared, changed its plain text, or is gone.
  void didAddText(TextDelegate delegate) {}
  void didUpdateText(TextDelegate delegate) {}
  void didRemoveText(TextDelegate delegate) {}

  // What this plugin wants done to the text of the delegate.
  List<TextSpanDecoration> buildDecorations(TextDelegate delegate) => const <TextSpanDecoration>[];

  // Helpers.
  static void deferToEndOfFrame(VoidCallback callback);          // Section 3.8
  static int compareDocumentOrder(TextDelegate a, TextDelegate b); // Section 6.1
  static void sortInDocumentOrder(List<TextDelegate> delegates);
}
```

The contract of `buildDecorations`:

- The framework calls it right after `didAddText` and `didUpdateText` for that text, and whenever the plugin called `delegate.markNeedsDecoration()`.
- Each range is in `delegate.text`, the plain text that the app wrote. It does not matter what other plugins do to the same text.
- It returns equal decorations for equal state, and it does not change state. The framework compares the result with the last one, and does nothing if they are equal.

There is no painter, no layout object and no paint order number.

### 3.3 `TextSpanDecoration`

```dart
@immutable
class TextSpanDecoration {
  const TextSpanDecoration({
    required this.range,     // In delegate.text.
    this.style,              // Stage 1. Merged onto the style of the range.
    this.recognizer,         // Stage 2.
    this.mouseCursor,        // Stage 2.
    this.onEnter,            // Stage 2.
    this.onExit,             // Stage 2.
    this.semanticsLabel,     // Stage 2.
    this.replacement,        // Stage 3. A PlaceholderSpan in place of the range.
  });
}
```

Stage 1 is `range` and `style`. A complete stage 1 plugin, with its scan left out:

```dart
class SpellcheckLinterPlugin extends TextPlugin {
  static const TextStyle _errorStyle = TextStyle(
    decoration: TextDecoration.underline,
    decorationStyle: TextDecorationStyle.wavy,
    decorationColor: Color(0xFFD32F2F),
  );

  final Map<TextDelegate, List<SpellcheckIssue>> _issues = {};

  @override
  void didAddText(TextDelegate delegate) => _issues[delegate] = _findIssues(delegate.text);

  @override
  void didUpdateText(TextDelegate delegate) => _issues[delegate] = _findIssues(delegate.text);

  @override
  void didRemoveText(TextDelegate delegate) => _issues.remove(delegate);

  @override
  List<TextSpanDecoration> buildDecorations(TextDelegate delegate) => <TextSpanDecoration>[
    for (final SpellcheckIssue issue in _issues[delegate] ?? const <SpellcheckIssue>[])
      TextSpanDecoration(range: issue.range, style: _errorStyle),
  ];
}
```

**Which styles are safe.** `style` is a whole `TextStyle`, and not every field of it is equally safe ([Section 6.3](#63-what-a-span-boundary-does-to-the-text)):

| A decoration that changes | Effect on the text | Cost of a change |
| :--- | :--- | :--- |
| Background, color of the glyphs, underline, other text decorations | None on shaping and line breaks, for every case that was tried | A new paragraph in the engine. A repaint for the render object if the ranges are the same, a layout if they moved |
| Weight, size, font family, letter spacing | The text is shaped differently. Lines can move. Joined scripts can break at the boundary | A layout |

Whether the API should make that difference visible, with separate fields or a rule in the merge, is an open question ([Section 9](#9-open-questions)).

### 3.4 `TextDelegate`

Each pair of a text and a plugin has its own `TextDelegate`.

```dart
class TextDelegate extends ChangeNotifier {
  // Text state. No size and no geometry.
  String get text;                          // The plain text that the app wrote.
  InlineSpan get textSpan;                  // The span that the app made, undecorated.
  List<TextRange> get placeholderRanges;    // Where inline objects that are not text are.
  TextDirection get textDirection;
  bool get isEditable;
  bool get isSelectable;
  bool get attached;

  // "Ask me for my decorations for this text again."
  void markNeedsDecoration();

  // Scrolls the enclosing viewports so that the range is visible.
  void ensureVisible(TextRange range, { ... });
}
```

The plain-text contract:

- `text` is `toPlainText(includeSemanticsLabels: false)` of the app's span. An inline object that is not text, such as a `WidgetSpan`, is one U+FFFC character. A plugin should not assume what such an object is. If it is a widget that contains text, that text has a delegate of its own.
- Offsets are UTF-16 offsets into `text`.
- `text` and `textSpan` are always the undecorated ones. A plugin never sees what another plugin did.

A plugin has no access to the layout of the text, at any time. It does not need it: it does not draw. `ensureVisible` is the one thing that needs geometry, and the framework computes the rectangle of the range itself and calls `RenderObject.showOnScreen`.

The delegate does not expose its render object.

### 3.5 `TextPluginScope` and the order of plugins

```dart
class TextPluginScope extends StatefulWidget {
  const TextPluginScope({required TextPlugin plugin, required Widget child, Key? key});
  const TextPluginScope.multiple({required List<TextPlugin> plugins, required Widget child, Key? key});
  const TextPluginScope.exclude({required Set<Type> types, required Widget child, Key? key});
  const TextPluginScope.none({required Widget child, Key? key});

  static List<TextPlugin>? maybeOf(BuildContext context);
  static List<TextPlugin> of(BuildContext context);
}
```

This is the same widget as in the painter design. Scopes nest. A plugin of an inner scope replaces a plugin of the same type from an outer scope. `exclude` removes plugins by exact type, and `none` removes all.

**Order.** The plugins of a text are ordered as they are installed: the outermost scope first, and within a scope in the order of its list. With spans the order does not decide what is drawn on top. It decides **who wins** where two plugins decorate the same range ([Section 6.2](#62-several-plugins-on-one-range)): the later plugin wins. An app changes the order by changing how it nests its scopes or orders its list.

### 3.6 The merge: `decorateTextSpan`

```dart
DecoratedTextSpan decorateTextSpan(InlineSpan span, List<TextSpanDecoration> decorations);
```

The framework collects the decorations of all plugins of a text, in plugin order, and merges them into the span once. The rules, each with a test:

- **The structure of the app's tree is kept.** A `TextSpan` whose text is touched by a decoration becomes a span without text that has one child for each piece of the text, followed by the original children. Styles are inherited as before.
- **The app's span object is never changed.** The result is a new tree. If no decoration touches the span, the result is the same object, by identity, and the text is not laid out again.
- **What is not inherited is copied.** A recognizer, a mouse cursor and hover callbacks of the app's span are not inherited by children, so they are copied to every piece.
- **A span with a semantics label or identifier is never split**, because neither can be copied. A decoration that covers part of such a span applies to all of it.
- **A range that cuts a surrogate pair is moved** to after the pair. A span boundary inside a pair would be drawn as two broken characters.
- **A `PlaceholderSpan` is not restyled.**
- **A `replacement` changes the plain text**: the range becomes one placeholder character. `DecoratedTextSpan` has `toDecoratedOffset` and `toOriginalOffset` to map between the two texts. Stage 1 and stage 2 decorations never change the plain text.

A subclass of `TextSpan` is not kept for the pieces: a piece is a plain `TextSpan`. An app that finds its spans by type loses that for decorated text.

### 3.7 Where the span is built

`RenderParagraph` and `RenderEditable` build the decorated span, through `TextDelegateHostMixin`. The render object keeps the span it was given, asks its plugins, merges, and gives the result to its `TextPainter`. Three properties follow:

- **The app does not see it.** `RichText.text` and `RenderParagraph.text` stay the span that the app made.
- **Every text is covered**, also a `RichText` that an app creates directly.
- **No widget is added to the tree**, and adding the first plugin to a scope re-creates nothing.

A render object cannot create widgets. A decoration with a `replacement`, which puts a widget into the text, needs the span to be built where widgets are built. The prototype has a second version for that, in which a widget around `Text` and `EditableText` builds the span, with the same plugin API. It is used for stage 3 only ([Section 5](#5-stage-3-widgets)). The report compares the two versions in its Section 7.

### 3.8 The lifecycle and the frame

A frame goes build, layout, paint. A decoration becomes part of the span, and the span is what is laid out. So a decoration has to exist **before layout**.

| What happened | What the framework does | When |
| :--- | :--- | :--- |
| A text appears, or a plugin is added to its scope | `didAddText`, then `buildDecorations`, then the merge | When the render object is given its span and plugins, before its layout |
| The plain text of a text changed | `didUpdateText`, then `buildDecorations`, then the merge | The same |
| A plugin called `delegate.markNeedsDecoration()` | `buildDecorations`, then the merge, for that text only | At the start of the next frame |
| The text was only laid out again (a resize) | Nothing. The engine lays out the same span | |
| A text is gone, or the plugin left the scope | `didRemoveText` | Right away |

The callbacks can run this early because a plugin only reads the text in them, and the text is known as soon as the app has built the `Text` widget.

After the merge, the render object compares the new span with the one it has (`TextSpan.compareTo`), and marks itself for paint or for layout.

**What a plugin may do in a callback.** It may read the text and change its own state. It must not notify listeners synchronously: a callback runs while widgets are being built, and a listener that calls `setState` would do so during build. A plugin that has to tell a widget about a change, such as a search bar that shows a count, does it through `TextPlugin.deferToEndOfFrame`.

**What is not known in a callback: document order.** At build time a new text may not be in the render tree yet. This is the main cost of this lifecycle, and [Section 6.1](#61-document-order-and-the-active-match) is about it.

**There is no callback after layout**, and no new step in the frame.

### 3.9 `SearchInPagePlugin`

The first-party plugin. It is a `ChangeNotifier` with `query`, `caseSensitive`, `matches`, `matchCount`, `activeMatch`, `activeMatchIndex`, `nextMatch()` and `previousMatch()`. It builds no widgets.

- In `didAddText` and `didUpdateText` it scans the one text and stores its matches.
- `buildDecorations` returns one decoration for each match of that text: a background color for an ordinary match, and a background color with an underline and an overline for the active match.
- When the query changes it scans every text it knows, and calls `markNeedsDecoration()` on the texts whose matches changed.
- `nextMatch()` calls `markNeedsDecoration()` on the two texts that hold the old and the new active match, and `ensureVisible` on the new one.
- It keeps the matches in document order by sorting when the order is asked for ([Section 6.1](#61-document-order-and-the-active-match)).

It can also spread the work: with `decorationsPerFrame` it gives new decorations to at most that many texts in a frame ([Section 7](#7-performance)).

### 3.10 What stage 1 cannot do

| A plugin wants to | Why not | Where it goes |
| :--- | :--- | :--- |
| Draw a rounded or padded highlight, a border, a hand-drawn wave | A `TextStyle` has flat boxes of the height of the run, and the underline styles of the engine | Not in this design ([Section 8](#8-against-the-painter-design)) |
| Take a tap, set a cursor, give a label to a screen reader | Stage 1 is `range` and `style` | Stage 2 |
| Put a widget on a range | | Stage 3 |
| Read where a range is on screen | A plugin has no geometry | Not offered |

---

## 4. Stage 2: interaction

Stage 2 adds no mechanism. It is the other fields of `TextSpanDecoration`: `recognizer`, `mouseCursor`, `onEnter`, `onExit` and `semanticsLabel`. The merge puts them on the pieces of the range, and from there on everything is what a `TextSpan` with a recognizer does today: hit testing, the gesture arena, the mouse cursor, and a semantics node of its own for the range.

```dart
TextSpanDecoration(
  range: url.range,
  style: const TextStyle(color: Color(0xFF1A73E8), decoration: TextDecoration.underline),
  recognizer: _recognizerFor(url),   // The plugin owns it and keeps the same instance.
  mouseCursor: SystemMouseCursors.click,
)
```

What works and what does not, from 33 tests on the prototype:

| Need | Result |
| :--- | :--- |
| Tap on a range | Works, with no new hit-testing code |
| A drag that starts on a link scrolls the list | Works |
| Mouse cursor, enter and exit | Works. A range that another plugin split reports enter and exit once for each piece |
| Semantics of a link | Its own node, with a tap action and the link flag. No URL |
| A spoken label instead of the text (a spoiler) | Works |
| Hiding the delimiters of a spoiler | Works: they can take no room. A painter cannot do that |
| A plugin over a recognizer of the app | The plugin wins on its range, the app keeps the rest |
| Two plugins with a recognizer on one range | Only the later one is called |
| Keyboard focus on a range | **Not possible.** Tab does not reach a link |
| A link in an editable text field | **Not possible**, except on macOS. `RenderEditable` asserts that a field with recognizers is read-only |
| A link in a read-only field | Works with a modifier key |
| A link in a `SelectionArea` | Works only with a recognizer that stays out of the arena without a modifier key. An ordinary tap recognizer takes the double click |

So stage 2 with spans is complete for static text, and it has three gaps that need something else: focus, editable fields, and more than one listener on a range.

---

## 5. Stage 3: widgets

Stage 3 has one more field, `replacement`, and it also needs a host for what that field cannot do. All of it needs the span to be built in the widget layer ([Section 3.7](#37-where-the-span-is-built)).

| Way | What it is | Good for | Limits |
| :--- | :--- | :--- | :--- |
| **Replacement** | `replacement: WidgetSpan(...)` in place of the range. The range becomes one placeholder in the text that is laid out | A chip in the line: a mention, a ticker badge | Changes the size of the text. Not in a text field. A replacement that is longer than a line does not wrap with the line |
| **Anchor** | A `WidgetSpan` of no size at an offset, and an `OverlayPortal` that floats relative to it | A menu or a popup at a word | The anchor has no size, so it cannot cover the word. Not in a text field |
| **Host** | The text is not changed. A plugin returns `TextPositioned(range: ..., child: ...)` widgets, and a host places them on the ranges, behind the text, in front of it, or in the `Overlay` | A cover over a range (a frosted spoiler), and anything in a text field | It is a separate mechanism, the same idea as stage 3 of the painter design. The prototype has a small version |

From 25 tests on the prototype:

- A mention chip works as a replacement in static text.
- A suggestion menu works with an anchor: it floats over the content below and does not push it down. As a replacement it fails, because the menu is in the line.
- A frosted spoiler works as a replacement on one line, and needs the host when it wraps.
- Nothing reaches a text field without the host. A field needs the text it lays out to be the string of its controller, so the framework drops a replacement there.
- A widget with state keeps it across a change of the decorations only with a `GlobalKey`.
- Offsets of other plugins stay right when a range is replaced, through the mapping of [Section 3.6](#36-the-merge-decoratetextspan).

So spans make the common case of stage 3 nearly free, and leave the general case to a host.

---

## 6. Deep dives

### 6.1 Document order and the active match

Find-in-page needs three things beyond a style for a range: which texts exist, their order in the document (for "3 of 12" and for next and previous), and which match is the active one. The active match has another style than the others.

**The conflict.** A decoration has to be decided before layout. The place of a new text in the document is known only when the text is in the render tree, and for an item of a lazy list that is during layout. So "is this the active match?" has to be answered before the order exists.

**What the plugin does.**

1. In `didAddText` and `didUpdateText` it scans the one text, stores its matches, and marks its order as stale. It does not sort.
2. It schedules one piece of work for the end of the frame (`deferToEndOfFrame`): choose the active match, and notify listeners.
3. It sorts on demand, with `TextPlugin.sortInDocumentOrder`. `matches`, `activeMatchIndex`, `nextMatch()` and `previousMatch()` sort first if the order is stale. By the time anything asks, the frame has been laid out.

"3 of 12" in a search bar: the 12 is `matchCount`, which needs no order. The 3 is `activeMatchIndex`, which sorts on demand. The search bar reads both when it rebuilds after the notification of step 2.

Document order itself is the same as in the painter design: it follows the order of the children in the render tree, found by walking to the lowest common ancestor. It is wrong for a parent that shows its children in another order, such as a reversed list.

**The price: one frame of stale color.** The decorations of a text are built in step 1, with the active match that is known then. The active match is chosen in step 2. If it changes, the texts that are affected get their new decorations in the next frame. A test records it:

| What happens during a frame | The frame in which it happens | The next frame |
| :--- | :--- | :--- |
| A text with a match is inserted above the first match, and the user has not pressed next or previous | The new match has the ordinary color. The old first match is still active | Right |
| The first text with a match appears while a query is set | Ordinary color | Active |
| A text appears after the user pressed next or previous | Right: the active match is pinned | |
| The user types a query, or presses next or previous | Right in the next frame: this happens between frames, and the plugin chooses right away | |

The same test on the painter prototype shows the right color in the first frame in the first two rows. Not tested here: the text that holds the active match changes or is removed. From the code, that is one stale frame too, and for a text that changes in every frame while it holds the active match, the active color may not show at all.

Ways to remove the stale frame are open ([Section 9](#9-open-questions)).

### 6.2 Several plugins on one range

Plugins do not disturb each other's offsets: every range is in the text that the app wrote. Where two plugins decorate the same characters, the merge applies them in plugin order:

| Both set | Result |
| :--- | :--- |
| Different fields of the style (a background and an underline) | Both apply |
| The same field (two background colors) | The later one shows |
| Two text decorations (an underline and a strike-through) | The later one shows |
| A recognizer | The later one is called. A span has one recognizer |
| Mouse cursor, hover callbacks, semantics label | The later one |
| A replacement | The later one. The earlier one is dropped |

This differs from painters, where two plugins that highlight the same word both draw, and both colors show through each other. "The later one wins" is tested for styles and for recognizers. The other rows are read from the merge.

What could be done about it is open ([Section 9](#9-open-questions)): text decorations could be combined and not replaced, and backgrounds could be blended, or drawn by the framework one over the other ([Section 7.4](#74-two-ways-to-lower-the-cost)). Interaction is one winner by nature.

### 6.3 What a span boundary does to the text

A plugin computes ranges from a string. A range can end inside something that the text shaper treats as one unit, and with spans the range becomes a span boundary. A test records what the engine does, with macOS system fonts on the native test engine:

| Text | Boundary | Result |
| :--- | :--- | :--- |
| Latin kerning pair, a ligature | Color, background or underline | Unchanged |
| An Arabic word | Color | Unchanged: the letters stay joined |
| An Arabic word | **Font size** | **The joining breaks** |
| A letter and a combining accent, an emoji joined with zero-width joiners | Color | Unchanged |
| An emoji outside the basic plane | Between its two code units | **Broken**: two replacement characters. The merge moves such a boundary |
| A Hebrew run inside Latin text | Color | Unchanged, every caret position is where it was |
| A long word in a narrow box | Color | Unchanged, no new place for a line break |

So a decoration that only changes paint is safe in every case that was tried, and a decoration that changes the font is not. Not tried: the web engine, complex scripts beyond Arabic and Hebrew, vertical and justified text.

### 6.4 Selection, semantics and offsets

- **Selection survives a decoration.** A decoration splits spans, which is a layout change of the span tree though no character changed. `RenderParagraph` keeps its selectable fragments when the plain text is the same, and the selection of the user with them. This needed a change in `RenderParagraph`.
- **Stage 1 does not change semantics.** The semantics dump is the same with zero, one and four highlights.
- **Offsets.** Stage 1 and stage 2 decorations leave the plain text the same string, so the offsets of selection, semantics and the caret do not move. Only a `replacement` changes it.
- **The selection highlight as a plugin** was tried behind a debug flag: a plugin that returns the selection as a background color. It works. It is not part of this proposal.

### 6.5 Text fields

`EditableText` already builds its span in `buildTextSpan`, with the composing underline and spell check in it. The decorations of plugins are merged on top.

- The composing underline, a plugin decoration and the caret coexist on one range: plain text, caret rectangles and the underline are unchanged.
- Typing costs the same as without a plugin, because the span is rebuilt and laid out on every keystroke anyway.
- A `replacement` is dropped in a text field.
- A recognizer in an editable field is not possible ([Section 4](#4-stage-2-interaction)).

So for decoration a text field is like any other text. For interaction and widgets it is not.

### 6.6 Scrolling and offscreen content

These two are the same as in the painter design, and are not repeated in full:

- `TextDelegate.ensureVisible(range)`: the plugin passes a range, the framework computes its rectangle and calls `showOnScreen` on the render object of the text, and each enclosing viewport scrolls itself. A scroll that is requested while a frame is produced happens at the end of that frame.
- `TextPlugin.needsOffscreenContent` and `OffscreenContentRenderingStrategy`: a plugin can ask lazy lists in its scope to build content that is off screen, so that find-in-page can count it and reach it. It is off by default. With spans it matters more than with painters, because it is the main way to get many texts mounted at once ([Section 7](#7-performance)).

### 6.7 Text that a plugin is not given

- **Password fields.** An `EditableText` with `obscureText` is given no plugins, neither those of the scope nor its own.
- **Covered routes.** Text in a route that is covered by an opaque route is not given to plugins.
- `TextPluginScope.none` and `TextPluginScope.exclude`.

---

## 7. Performance

### 7.1 The cost model

| Situation | Cost |
| :--- | :--- |
| A text with no plugin in scope | A null check |
| A text with plugins and no decoration | The callbacks. The app's span is used as it is |
| A text is rebuilt and nothing changed | One call of `buildDecorations` per plugin, and a comparison of two lists |
| A decoration of a text changes | The merge, and **a new paragraph in the engine for that text** |
| The same, and the ranges moved | Also a layout of the render object, and of its ancestors up to a relayout boundary |
| Typing in a field | As without a plugin |

The count of paragraphs does not change: a text has one `ui.Paragraph` with or without plugins. What changes is that the paragraph is built again whenever a decoration of that text changes, because a paragraph is immutable. A painter keeps it.

### 7.2 Measurements

The painter against spans **with the engine fix** of Section 7.4. Both were measured on 2026-12-03 on the same local profile build of the engine with a backport of the fix, macOS, Apple M1 Pro, one run each. Milliseconds for one change and the frames it causes. The report has every case in its Section 4.0, with a CPU profile for each.

| Case | Painter | Span, with the engine fix | Span / painter |
| :--- | --: | --: | --: |
| A lazy list, about 30 texts on screen, the query changes | 0.079 | 0.189 | 2.4 |
| The same, next match | 0.112 | 0.131 | 1.2 |
| The same, scrolling with a search active | 0.272 | 0.230 | 0.8 |
| A page of 300 paragraphs, 15 of them get new highlights | 0.862 | 1.41 | 1.6 |
| 100 paragraphs of 500 characters get new highlights at once | 2.86 | 8.65 | 3.0 |
| 100 short texts get new highlights at once | 1.41 | 3.44 | 2.4 |
| One text of 2,000 words, the highlight moves | 0.242 | 0.879 | 3.6 |
| One paragraph of 24,000 characters with 1,000 matches, the query changes | 1.69 | 5.77 | 3.4 |
| 40 texts, a highlight that changes color every frame | 0.249 | 0.951 | 3.8 |
| A selection drag across 40 paragraphs, one pointer move | 0.062 | 0.086 | 1.4 |
| Typing in a field of 1,800 characters with 40 matches | 0.683 | 0.742 | 1.1 |

With the fix, a paragraph of 500 characters that gets a new highlight costs about 87 µs, and a short text about 35 µs. The painter costs about 29 µs and 14 µs. Nothing in the table misses a frame.

There is no case here in which more than 128 texts change in one frame. That is more than the cache of the engine holds, and it is not what this design is for. The report has such cases as stress data.

### 7.3 Where the time goes

With the fix, in the case of 100 paragraphs (8.65 ms): 1.5 ms are Dart, and the rest is the engine. Drawing the new paragraphs is 2.9 ms, building them 1.8 ms, and `Paragraph.layout`, which now only breaks the lines, 1.35 ms. Before the fix `Paragraph.layout` was two thirds of the total, because it shaped the text again. The text plugin code of the framework, with the merge, is 0.5 ms.

### 7.4 Two ways to lower the cost

1. **The engine does not have to shape again.** A highlight on another word does not change any input of shaping. SkParagraph shaped anyway, because the key of its paragraph cache compared the positions of the style blocks. This is reported as [flutter/flutter#197244](https://github.com/flutter/flutter/issues/197244), and a fix is in review in Skia. The numbers of Section 7.2 are with a backport of it. Without it, on the same kind of build, 100 paragraphs of 500 characters that all get new highlights cost 24 ms and not 9 ms. The cache holds 128 paragraphs, so the gain applies when up to 128 texts change in one frame. The paragraph is still built again in every case.
2. **The framework paints paint-only decorations itself.** A decoration that only sets a background color is not put into the span. The render object asks the paragraph it has for the boxes of the range and draws them. This was tried behind a flag, before the engine fix, and a change of many highlights was about six times faster. It was not measured with the fix, which removes a part of the same cost. It was tried for a background color only. It also makes two backgrounds on one range draw one over the other ([Section 6.2](#62-several-plugins-on-one-range)), and it gives up a property of spans: a highlight across bold, italic and larger text is drawn box by box again.

### 7.5 When it matters

A lazy list only has what is on screen, so it stays far below a frame. The expensive case needs many mounted texts whose highlights change in the same frame. Two things get there: a page that is a `Column` in a scroll view, and a search plugin that asks for offscreen content. And the query has to match most of the page, as the first one or two letters do.

A plugin that would change more texts in one frame than the cache of the engine holds can spread the work over frames. The search plugin has `decorationsPerFrame` for that.

---

## 8. Against the painter design

| | Painter (RFC 170) | Inline span (this document) |
| :--- | :--- | :--- |
| What a plugin hands over | Painters, which draw on a canvas with the layout of the text | A list of ranges with styles |
| What a plugin author has to know | Boxes, line wraps, bidi, trailing spaces | A `TextStyle` |
| What it can draw | Any shape | What a `TextStyle` can say |
| Can it change the glyphs or the layout | No | Yes: color, weight, size, hidden characters, inline widgets |
| Can it break the text of the app | No, by construction | Yes, with a decoration that changes the font ([Section 6.3](#63-what-a-span-boundary-does-to-the-text)) |
| Two plugins on one range | Both draw | The later one wins for the same field |
| A highlight across bold, italic and larger text | Box by box, with seams | One continuous highlight |
| When the lifecycle runs | At the end of the layout of the text | Before layout |
| Document order when a text appears | Valid | Not known. One frame of stale color for the active match in some cases |
| A new step in the frame | None | None |
| Cost of a change | A repaint | A new paragraph, often a layout |
| Stage 2 | A separate annotation design | Fields of the same class. No focus, no editable field |
| Stage 3 | A host | A field for inline widgets, and a host for the rest |
| Text fields | The same as static text, in all stages | The same for decoration only |

What this design gives up, and a plugin author may miss: the look of a highlight (rounded, padded, bordered), two highlights that show through each other, and the certainty that a plugin cannot disturb the text.

What it gains: one small API for the three stages, plugins that cannot get the geometry wrong because they never see it, and restyling of the text itself.

Both can exist in one plugin API: decorations for what only spans can do, and a painter for shapes. That was not built ([Section 9](#9-open-questions)).

---

## 9. Open questions

| # | Question | Where |
| :--- | :--- | :--- |
| 1 | Spans, painters, or both in one plugin API? | [8](#8-against-the-painter-design) |
| 2 | The stale frame of the active match. Accept it, never move the active match by itself, or draw order-dependent decorations after layout? | [6.1](#61-document-order-and-the-active-match) |
| 3 | Two plugins on one range. Combine text decorations? Blend backgrounds, or let the framework draw them? Warn when two recognizers meet? | [6.2](#62-several-plugins-on-one-range) |
| 4 | Should the API separate decorations that only change paint from those that change the layout, so that the cost and the risk show in the code of a plugin? | [3.3](#33-textspandecoration) |
| 5 | Should the framework paint paint-only decorations itself, and for which fields? | [7.4](#74-two-ways-to-lower-the-cost) |
| 6 | The paragraph cache holds 128 paragraphs. With the fix in Skia that is the limit for a page on which many texts change together. Should it be larger? And measure again when the fix has landed | [7.4](#74-two-ways-to-lower-the-cost) |
| 7 | Links in editable fields, and keyboard focus on a range | [4](#4-stage-2-interaction) |
| 8 | The host for stage 3: the one of the painter design, or a new one? And how does the render-layer version hand a text with a widget on it to the widget layer? | [5](#5-stage-3-widgets) |
| 9 | Should custom painters and widgets become new `InlineSpan` subclasses, as a reviewer of the RFC suggested? Not explored | |

---

## 10. Where the prototype differs from this document

The prototype was built to compare, and it was cut from the painter prototype before the review of the RFC. This document describes the design as it would be proposed.

| This document | The prototype |
| :--- | :--- |
| The render object builds the span. The widget layer only for a text with a widget on it | The render object builds the span by default. The widget-layer version is complete too, behind a switch for experiments: `TextPluginScope.decorationLayer` and `debugDefaultTextDecorationLayer`. The combination was not built |
| The framework may paint paint-only decorations itself (an open question) | Built for a background color, behind `debugPaintHighlightsInFramework`, off by default |
| | `TextPlugin.notifiesDecorationChanges`: every text of the scope is asked again when the plugin notifies. A simpler and slower way than `markNeedsDecoration()`. The benchmark uses it to compare the two |
| | `TextDelegate.selections` and `selectionColor`, and an internal `handlesSelectionHighlight`, for the selection experiment, off by default |
| A host for stage 3 | A small version, in the widget-layer version only |
| The demo app shows all stages | The demo app shows the four stage 1 plugins. The stage 2 and stage 3 plugins are in tests |

Updated on 2026-12-03: the prototype now orders plugins as they are installed (no `paintOrder`), has `TextPlugin.compareDocumentOrder` and `TextPlugin.sortInDocumentOrder` (`TextDelegate` is not `Comparable`), and `Icon` opts out. The corner cases have tests in `text_plugin_corner_cases_test.dart`.

---

## Appendix A: What was verified

"Ran" means a test was run for this document on 2026-11-30, on `text-plugin-mvp-inline-span`. "Read" means the code was read and no test was run for the claim. "Report" means the claim is taken from the report, which says how it was measured.

| Claim | How |
| :--- | :--- |
| The API of Sections 3.2 to 3.4, apart from the differences of Section 10 | Read |
| The rules of the merge ([Section 3.6](#36-the-merge-decoratetextspan)) | Ran: `text_span_decoration_test.dart` (15 tests) |
| What a span boundary does to the text ([Section 6.3](#63-what-a-span-boundary-does-to-the-text)) | Ran: `text_span_decoration_shaping_test.dart` (8 tests) |
| Stage 1 in static text and text fields, selection, semantics, obscured text, covered routes ([Sections 3](#3-stage-1-architecture), [6.4](#64-selection-semantics-and-offsets), [6.5](#65-text-fields), [6.7](#67-text-that-a-plugin-is-not-given)) | Ran: `text_plugin_span_test.dart` (47 tests, each on both versions of Section 3.7) |
| Stage 2 ([Section 4](#4-stage-2-interaction)) | Ran: `stage2_test.dart` (33 tests) |
| Stage 3 ([Section 5](#5-stage-3-widgets)) | Ran: `stage3_test.dart` (25 tests) |
| The stale frame of the active match ([Section 6.1](#61-document-order-and-the-active-match)) | Ran: `active_match_lag_test.dart`. The painter column was run on `text-plugin-mvp` |
| The rows of [Section 6.2](#62-several-plugins-on-one-range) other than styles and recognizers | Read |
| The tests of the example app together | Ran: 72 tests |
| The framework paints a background ([Section 7.4](#74-two-ways-to-lower-the-cost)) | Ran: `text_plugin_framework_highlight_test.dart` (10 tests). The 11 ms is from the report |
| Every number of [Section 7](#7-performance) | Report. Not measured again for this document |
| The status of the fix in Skia | Read from the comment of its author on the issue, 2026-11-25 |
| The numbers with the fix ([Section 7.4](#74-two-ways-to-lower-the-cost)) | Report, Section 4.10: a hand backport on a local build, one run |
| The painter column of [Section 8](#8-against-the-painter-design) | From RFC 170 as it was pushed on 2026-11-30 |

Not verified by anything: the web engine, mobile devices, and how any of this looks on a screen. The images in the report are from the test engine.
