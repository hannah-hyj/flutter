# Composable Text Plugins: implementation plan for stage 1, the inline-span design

**Status:** written 2026-12-01, brought up to date on 2026-12-03. It replaces, on this branch, the plan for the painter design. That plan is on `text-plugin-mvp`.
**Design:** RFC 170, [flutter/rfc#35](https://github.com/flutter/rfc/pull/35), called "the RFC". Evidence: [text_plugins_inline_span_report.md](./text_plugins_inline_span_report.md), called "the report".
**Prototype branch:** `text-plugin-mvp-inline-span`, cut from the painter prototype at `0d2e3bd20d2`, which is based on `upstream/master` at `e71a5b5d8ba`.
**Tracking issue to link from every PR:** [flutter/flutter#197904](https://github.com/flutter/flutter/issues/197904), which lists the 13 PRs. The request that find-in-page answers is [flutter/flutter#65504](https://github.com/flutter/flutter/issues/65504) (Ctrl+F support, finding text on a page, even when scrolled off screen). PR 11 is the one that addresses it.
**Open PRs, all drafts:** PR 1 is [flutter/flutter#197903](https://github.com/flutter/flutter/pull/197903). PR 2 is [flutter/flutter#197908](https://github.com/flutter/flutter/pull/197908), which is stacked on PR 1. PR 6 is [flutter/flutter#197963](https://github.com/flutter/flutter/pull/197963), which does not depend on the others. PR 2 was two PRs until 2026-12-04: [flutter/flutter#197910](https://github.com/flutter/flutter/pull/197910), in which `RenderParagraph` adopts the mixin, is closed and its commits are in PR 2.

> [!IMPORTANT]
> The inline-span design was chosen on 2026-12-02, and RFC 170 ([flutter/rfc#35](https://github.com/flutter/rfc/pull/35)) now describes it. PRs 1 and 2 are open as drafts, on the branches [`text-plugin-span-TextSpanDecoration`](https://github.com/hannah-hyj/flutter/tree/text-plugin-span-TextSpanDecoration) and [`text-plugin-span-TextPlugin`](https://github.com/hannah-hyj/flutter/tree/text-plugin-span-TextPlugin). PR 6 is open as a draft too, [flutter/flutter#197963](https://github.com/flutter/flutter/pull/197963), on the branch [`text-plugin-span-keep-selection`](https://github.com/hannah-hyj/flutter/tree/text-plugin-span-keep-selection).

---

> **Out of date in places since the RFC review of 2026-12-09.** [Section 3.12 of the RFC](https://github.com/flutter/rfc/pull/35) has the current list of PRs. What changed:
>
> - PR 8 has no `TextPluginSuspension`. `Overlay` marks a covered entry as not visible with `VisibilityScope`, and a text that is not visible (`Visibility.of`) is given no plugins.
> - A new PR 10, a P1 bug fix: `RenderObject.visitChildrenInReadingOrder`, for kept-alive items of a lazy list and for reversed lists. `ensureVisible` is PR 11 and `SearchInPagePlugin` is PR 12.
> - The old PR 13 is gone: `TextPlugin` has no `needsOffscreenContent`. The app wraps its content in `OffscreenContentRenderingStrategy`. The offscreen PR is now PR 13, and the default extent of `OffscreenRenderingPolicy.eager` is five viewports, not one million pixels.
> - `TextDelegate` is not a `ChangeNotifier`, and it has no `isEditable` in stage 1.
> - `markNeedsAttributes()` inside `buildAttributes` fails an assertion.

## Table of contents

- [0. Summary](#0-summary)
- [1. Scope](#1-scope)
- [2. Where the prototype is](#2-where-the-prototype-is)
- [3. Decisions to make before the first PR](#3-decisions-to-make-before-the-first-pr)
- [4. Splitting principles](#4-splitting-principles)
- [5. Step 0: bring the prototype in line](#5-step-0-bring-the-prototype-in-line)
- [6. The PRs](#6-the-prs)
- [7. After stage 1](#7-after-stage-1)
- [8. Test migration map](#8-test-migration-map)
- [9. Risk register](#9-risk-register)
- [10. Against the plan for the painter design](#10-against-the-plan-for-the-painter-design)

---

## 0. Summary

This plan lands **stage 1 only**: a text plugin can read text and restyle ranges of it. That is what Ctrl+F needs.

The prototype is one branch. Stage 1 lands as **13 PRs in sequence**, after one step that brings the prototype in line with the RFC, most of which is done ([Section 5](#5-step-0-bring-the-prototype-in-line)). Every PR is green on its own and changes nothing for an app that does not use `TextPluginScope`. Three of them do not depend on the others and can be opened first: PR 1, 6 and 12.

| Priority | PR | Title | Layer | ~Code / ~Test lines | Depends on |
| :-- | :-- | :-- | :-- | :-- | :-- |
| **P0** | **1** | `TextSpanDecoration` and its merge, `applyAll` | painting | 350 / 500 | |
| **P0** | **2** | `TextPlugin`, `TextDelegate`, `TextDelegateHostMixin`, and `RenderParagraph` adopts the mixin | rendering | 480 / 850 | 1 |
| **P0** | **3** | `TextPluginScope`, `RichText` passes the plugins, exports, first sample | widgets | 300 / 350 | 2 (and 6, see below) |
| P1, text fields | **4** | `RenderEditable` adopts the mixin | rendering | 90 / 180 | 2 |
| P1, text fields | **5** | `EditableText` passes the plugins, and the obscured-text rule | widgets | 40 / 120 | 3, 4 |
| P1, bug | **6** | `RenderParagraph` keeps the selection when only the styles of its span change | rendering | 15 / 45 | |
| P1, bug | **7** | `Icon` opts out of ambient text plugins | widgets | 5 / 30 | 3 |
| P1, bug | **8** | Covered routes: `TextPluginSuspension` in `Overlay` | widgets | 80 / 130 | 3 |
| P1 | **9** | Document order: `TextPlugin.sortInDocumentOrder` | rendering | 150 / 150 | 2 |
| P1 | **10** | `TextDelegate.ensureVisible` | rendering | 80 / 120 | 2 |
| P1 | **11** | `SearchInPagePlugin`, `SearchMatch`, sample | widgets | 450 / 350 | 5, 9, 10 (and 13 for offscreen content) |
| P2 | **12** | `OffscreenRenderingPolicy`, `OffscreenContentRenderingStrategy`, `Viewport` | widgets (scrolling) | 110 / 150 | |
| P2 | **13** | `TextPlugin.needsOffscreenContent` and scope wiring | widgets | 70 / 120 | 3, 12 |

**Priorities.**

- **P0, the core.** What a plugin needs to decorate static text: the data class and the merge, the plugin interface with `RenderParagraph`, and the scope. Three PRs. After them a plugin works end to end on static text.
- **P1.** Text fields, bugs that must not ship unfixed, and what find-in-page needs on top of the core.
  - *Text fields.* Everything that touches `RenderEditable` and `EditableText`: the render object adopts the mixin (PR 4), and the widget passes the plugins, with the obscured-text rule (PR 5). It was P0 until 2026-12-04. The core is reviewed and landed on static text first, and text fields follow. Until PR 5 lands, a plugin does not see the text of a text field.
  - *Bugs.* Each is wrong behavior for every app that adds a scope: a highlight clears the selection of the user (PR 6), every icon is given to plugins as a text of one character (PR 7), and a search counts matches in routes that cannot be seen (PR 8).
  - *Find-in-page.* Document order (PR 9), scrolling to a match (PR 10) and the plugin itself (PR 11).
- **P2.** Optional, and off by default: content of lazy lists that is not built yet (PRs 12 and 13).

Three rules for the order in which they land:

1. **The obscured-text rule lands with PR 5, not after it.** Without it a plugin can read a password field from the moment `EditableText` passes its plugins.
2. **PR 6 lands before PR 3.** From PR 2 on, a decoration clears the selection of a `RenderParagraph`, but no widget passes plugins before PR 3. PR 6 is small and independent, so it can go first.
3. **PRs 7 and 8 land right after PR 3.** Their bugs show from the moment a scope exists.

**The size of a PR.** The aim is under about 500 lines of code in a PR, tests not counted, and one question for the reviewer in each. PR 1 asks whether the merge is correct. PR 2 asks whether the plugin interface and its lifecycle are right, and it has `RenderParagraph` in it so that the reviewer sees the mixin in use. PR 1 and PR 2 stay apart: the debate about the interface should not hold up the merge.

The PRs are numbered in the order of priority. They were renumbered on 2026-12-04, when two PRs became one (the mixin and `RenderParagraph`, now PR 2) and text fields became P1. In the numbering of 2026-12-03 these were PRs 1, 2 and 3, 5, 4, 6, 7, 8, 9, 10, 11, 12, 13 and 14.

The line counts are rough estimates from the prototype. Those of PR 1, PR 2 and PR 6 are counted on their branches.

Two differences from the plan for the painter design shape this sequence:

- **The first PR is in the painting layer and stands alone.** The merge of decorations into a span tree is a pure function with its own tests. It is the piece with the most ways to be wrong, and it can be reviewed before any plugin code exists.
- **There is no PR for the frame pipeline.** The painter plan started with a post-layout phase in `RendererBinding`. This design has none.

---

## 1. Scope

**In stage 1:**

- `TextSpanDecoration` with `range` and `style`, and the merge.
- `TextPlugin` with the three lifecycle callbacks and `buildDecorations`, `TextDelegate` with `markNeedsDecoration` and `ensureVisible`, and the document order helpers.
- `RenderParagraph` and `RenderEditable` build and lay out the decorated span.
- `TextPluginScope` with a list of plugins, `exclude` and `none`.
- Offscreen content for lazy lists, off by default.
- `SearchInPagePlugin`.

**Not in stage 1, and not in this plan** ([Section 7](#7-after-stage-1)):

- Stage 2: the fields `recognizer`, `mouseCursor`, `onEnter`, `onExit` and `semanticsLabel`.
- Stage 3: the field `replacement`, the element of `RichText` that creates the widgets of plugins, and a host for widgets over the text.
- The framework painting paint-only decorations itself.
- The selection highlight as a plugin.

`TextSpanDecoration` is designed to get those fields later. Adding a field with a default is not a breaking change.

---

## 2. Where the prototype is

### 2.1 What is on the branch

Against `e71a5b5d8ba`, in `packages/flutter`:

| File | Lines added | What is in it | Lands in |
| :-- | --: | :-- | :-- |
| `painting/text_span_decoration.dart` (new) | 611 | The data class with all fields, the merge, the offset mapping for replacements | PR 1 (stage 1 parts). The rest after stage 1 |
| `rendering/text_plugin.dart` (new) | 1,115 | `TextPlugin`, `TextDelegate`, the set of delegates of a text, `TextDelegateHostMixin`, the document order helpers, the experiment switch, the framework-painted highlight | PR 2, 9 and 10. The switch and the painted highlight do not land |
| `rendering/paragraph.dart` | 78 | The mixin, `_setPainterText`, keeping the selectable fragments | PR 2 and 6 |
| `rendering/editable.dart` | 86 | The mixin, `_setPainterText` | PR 4 |
| `widgets/text_plugin.dart` (new) | 894 | `TextPluginScope`, `TextPluginSuspension`, the widget-layer builder, the stage 3 host | PR 3, 8 and 13. The builder and the host after stage 1 |
| `widgets/basic.dart`, `widgets/text.dart`, `widgets/editable_text.dart` | 36, 47, 99 | Passing the plugins down; the widget-layer builder around `Text` and `EditableText` | PR 3 and 5. The builder after stage 1 |
| `widgets/icon.dart` | 4 | `Icon` opts out | PR 7 |
| `widgets/overlay.dart` | 12 | Covered routes | PR 8 |
| `widgets/viewport.dart` | 109 | Offscreen content | PR 12 |
| `widgets/selectable_region.dart` | 66 | The selection experiment | Does not land |
| `rendering/object.dart`, `semantics/semantics.dart` | 14, 9 | An early copy of a semantics fix that is not part of text plugins | Does not land ([Section 5](#5-step-0-bring-the-prototype-in-line)) |

The line counts are of 2026-12-03.

### 2.2 Things that must not land in this series

- `TextDecorationLayer`, `TextPluginScope.decorationLayer` and `debugDefaultTextDecorationLayer`: the switch between the two ways to build the span. It exists to compare them. The render object is the default since 2026-12-03.
- `TextPlugin.notifiesDecorationChanges` and the version number that carries it to the render objects. The benchmark uses it to compare it with `markNeedsDecoration()`.
- `TextPluginSpanBuilder`: the widget-layer version. Stage 1 uses the render objects only.
- `debugPaintHighlightsInFramework` and the code behind it.
- `debugSelectionHighlightAsTextPlugin`, `TextDelegate.selections`, `selectionColor`, and `TextPlugin.handlesSelectionHighlight`.
- `TextWidgetPlugin`, `TextPositioned` and the host.
- The benchmark, its results, the image tests, and the documents in the root of the repository.

### 2.3 Verified state of the prototype

Ran on 2026-12-03, on the branch as it is. All pass.

| Tests | Number |
| :-- | --: |
| The merge, `text_span_decoration_test.dart` | 16 |
| Shaping at a span boundary, with macOS system fonts | 8 |
| Stage 1, `text_plugin_span_test.dart`, each test with both ways to build the span | 47 |
| The corner cases of the RFC, `text_plugin_corner_cases_test.dart`. 5 of them record a known gap | 21 |
| The framework-painted highlight | 10 |
| The example app: stage 2 (33), stage 3 (25), the active match (8), animation (12), others (6) | 84 |

The existing tests of `RenderParagraph`, `Text`, `RichText`, `EditableText`, `Icon` and `SelectableRegion` were run with the changes of 2026-12-03 and pass.

Not verified: anything on the web engine or on a mobile device. `text_field_test.dart`, "text selection style 1", fails a golden comparison by 7.04 % on this branch and in the same way on the painter prototype. It was not investigated.

---

## 3. Decisions to make before the first PR

| # | Decision | Why it comes first | State |
| :-- | :-- | :-- | :-- |
| D1 | **Spans, painters, or both in one plugin API** | This whole plan depends on it | **Decided on 2026-12-02: spans.** The RFC was rewritten for it |
| D2 | **The engine fix for the paragraph cache**, [flutter/flutter#197244](https://github.com/flutter/flutter/issues/197244), has landed and rolled into Flutter | Without it 100 paragraphs of 500 characters that change in one frame take 24 ms. With a backport of it they take 8.7 ms, against 2.9 ms for the painter (the report, Section 4.0) | In review in Skia as change 1440696. Not landed |
| D3 | **The size of the paragraph cache.** It holds 128 paragraphs. With the fix, more than 128 texts that change together get nothing from it | It decides how many texts may change in one frame | **Decided on 2026-12-03: the design is for up to 128 texts that change in one frame.** A plugin that would change more spreads the work over frames (`decorationsPerFrame`). A larger cache is not asked for |
| D4 | **The stale frame of the active match** (RFC, Section 7.1): accept it, never move the active match by itself, or something else | It decides what `SearchInPagePlugin` does in PR 11 | Open, and smaller than it was. Tests of 2026-12-03 leave it in two situations: a text that appears, and the active match moving to another text. Typing, animation and a text that changes in every frame are right |
| D5 | **Two plugins on one range** (RFC, Section 7.2): is "the later one wins" the rule for stage 1? | It is part of the contract of the merge in PR 1 | Open. The prototype has that rule |
| D6 | **Paint-only and layout-changing styles**: one `style` field, or a way to tell them apart | It is the public shape of `TextSpanDecoration` in PR 1 | Open |
| D8 | **A span of the app that is one unit: a recognizer, hover callbacks, a semantics label or a semantics identifier.** It is not split, so a decoration on a part of it applies to all of it (RFC, Section 3.6) | It is part of the contract of the merge in PR 1 | Open. For the label and the identifier a possible solution is built and is up as a draft, [flutter/flutter#197906](https://github.com/flutter/flutter/pull/197906): see below. For a recognizer and hover callbacks there is the issue [flutter/flutter#197960](https://github.com/flutter/flutter/issues/197960) and the draft [flutter/flutter#197961](https://github.com/flutter/flutter/pull/197961) |
| D7 | **Find-in-page and screen readers.** A reviewer of the RFC asked what assistive technology needs from find-in-page. If it needs semantics for a range, stage 1 is not enough alone | It can gate stage 1 for either design | Tested by hand with VoiceOver on macOS on 2026-12-04: nothing is announced when the active match moves. **Proposed on 2026-12-04: an announcement.** The search bar announces the position, such as "match 3 of 12", from `activeMatchIndex` and `matchCount`. The plugin stays without widgets and strings. Moving the focus of the screen reader to the match is left to stage 2. Open until the review agrees. Not built, and other screen readers are not tested |

**A possible solution for D8, not one of the 13 PRs.** [flutter/flutter#197906](https://github.com/flutter/flutter/pull/197906) (branch `text-plugin-span-semantics-label-for-children`) lets a `TextSpan` that has children and no text carry a `semanticsLabel` or a `semanticsIdentifier`, which then stands for the text of its children. With it, the merge can split a labelled span and put the pieces under one span that has the label, so a highlight covers only its range and assistive technology still gets the text as one unit. That change of the merge is on the prototype, with tests, and not on the branch of PR 1. The draft covers the label and the identifier, which is [flutter/flutter#197907](https://github.com/flutter/flutter/issues/197907). A recognizer and hover callbacks need the same. That is an issue of its own, [flutter/flutter#197960](https://github.com/flutter/flutter/issues/197960), because it changes which span answers a tap. Its draft is [flutter/flutter#197961](https://github.com/flutter/flutter/pull/197961). It is a change to `TextSpan` itself, so it waits for a review of the idea. If it is accepted, it should land before PR 1.

D1 is decided. D2 is the gate that is left: PR 11 should not ship before the fix is in Flutter. D5, D6 and D8 can be decided in the review of PR 1, but changing them later is a breaking change.

---

## 4. Splitting principles

1. Every PR is green alone and has its own tests.
2. Nothing changes for an app that has no `TextPluginScope`. Until PR 3 no public widget takes plugins.
3. Rendering before widgets. A PR does not reach up a layer.
4. Pieces that do not depend on text plugins go first and alone: PR 1, 6 and 12.
5. One question for the reviewer in a PR. The mixin lands with `RenderParagraph`, its first user, so that the reviewer sees it work. `RenderEditable` is then "adopt the mixin".
6. The experiment code of [Section 2.2](#22-things-that-must-not-land-in-this-series) is removed while carving, not landed and removed later.

---

## 5. Step 0: bring the prototype in line

No PR. This is work on the branch before the first PR is carved.

| # | Step | State |
| :-- | :-- | :-- |
| 1 | **Rebase onto current master.** The branch is based on `e71a5b5d8ba`. When the painter prototype was merged with master on 2026-11-30, the only conflicts were in semantics files, where the branch carried an early copy of a fix that has landed upstream since. The same is expected here. Take upstream's version | **Not done.** The branches of PR 1 and PR 6 are on current master already |
| 2 | **Apply the review of RFC 170** where it applies to this design: remove `TextPlugin.paintOrder`, so that plugins are ordered as they are installed. Move document order to the static `TextPlugin.compareDocumentOrder` and `TextPlugin.sortInDocumentOrder`, so that `TextDelegate` is not `Comparable` | Done on 2026-12-03 |
| 3 | **Remove the switch.** Make the render objects the only way to build the span, and delete what [Section 2.2](#22-things-that-must-not-land-in-this-series) lists. Tests that run "once per option" run once | **Partly.** The render object is the default. The switch and the widget-layer version are still there, because the stage 3 tests and the benchmark use them. They are removed while the PRs are carved |
| 4 | **Fix the quadratic step of the merge.** It looked at every decoration for every piece of a text | Done on 2026-12-03, with a test of 400 overlapping decorations. Not benchmarked alone. One paragraph with 1,000 matches now takes 5.8 ms on the engine with the fix, and took 17 ms before both |
| 5 | **Run everything again**, and the benchmark on an engine with the fix of D2 | Done on 2026-12-03 ([Section 2.3](#23-verified-state-of-the-prototype), and the report, Section 4.0) |

Done on 2026-12-03 beyond this list, each with a test:

- `Icon` opts out of the plugins of the scope (PR 7).
- A decoration that an animation asks for is applied in the frame of its tick, and not one frame later (PR 2).
- `SearchInPagePlugin` keeps the active match in a text whose match moved (PR 11).
- A plugin that replaces one of the same type from an outer scope is ordered where it is installed (PR 3). This one has no test.

---

## 6. The PRs

Each entry says what it contains, what is left out, and how to tell that it is right. The entries are in the order of priority: P0, then P1, then P2.

### PR 1: `TextSpanDecoration` and its merge, `applyAll`

**Priority: P0.**

**Contains.** `painting/text_span_decoration.dart`: the class with `range` and `style`, and its static method `applyAll(span, decorations)`, which is the merge and returns the decorated span. There is no `DecoratedTextSpan`: the offset mapping that stage 3 needs will be a second method. The export in `painting.dart`.

**Left out.** The other fields and the offset mapping. They come with stages 2 and 3.

**The contract to review** (RFC, Section 3.6): the structure of the tree is kept; the app's span is not changed, and is returned by identity if nothing touches it; a span of the app that is one unit is not split, and a decoration on a part of it applies to all of it: a span with a recognizer, `onEnter`, `onExit`, a semantics label or a semantics identifier (D8); a mouse cursor is copied to every piece; a range that is not valid fails an assertion; a range that cuts a surrogate pair fails an assertion, and is moved to after the pair in release mode; a later decoration wins for the same field (D5).

**Tests.** The stage 1 tests of `text_span_decoration_test.dart` and all of `text_span_decoration_shaping_test.dart`.

**Why first.** It is a pure function. It does not need a plugin, a render object or a widget.

**State.** The branch `text-plugin-span-TextSpanDecoration` has it on current master, with the merge written again for `range` and `style` only, as one sweep over the text, and 25 tests. The code has a TODO at the rule for one unit, with the links to [flutter/flutter#197907](https://github.com/flutter/flutter/issues/197907) (label and identifier) and [flutter/flutter#197960](https://github.com/flutter/flutter/issues/197960) (recognizer and hover callbacks). The shaping tests are not on that branch: they need macOS system fonts. One test in the test font is there in their place. Open for this PR: D5, D6 and D8.

### PR 2: `TextPlugin`, `TextDelegate`, `TextDelegateHostMixin`, and `RenderParagraph` adopts the mixin

**Priority: P0.**

**Contains, the interface.** `rendering/text_plugin.dart`: `TextPlugin` (`didAddText`, `didUpdateText`, `didRemoveText`, `buildDecorations`, `deferToEndOfFrame`), `TextDelegate` (`text`, `textSpan`, `placeholderRanges`, `textDirection`, `isEditable`, `markNeedsDecoration`), and the mixin: one delegate for each plugin of a text, the callbacks when the span or the plugins are set, the merge, and `applyDecoratedTextSpan` for the render object to implement. A request from `markNeedsDecoration` is applied before the build of the next frame, or in the same frame if it is made during the animation phase of a frame.

**Contains, the first user.** `RenderParagraph.textPlugins`, `applyDecoratedTextSpan`, and the text painter gets the decorated span while `RenderParagraph.text` stays the span of the app.

**Left out.** Document order, `ensureVisible`, `needsOffscreenContent`.

**Tests.** With a small test render object that uses the mixin: the lifecycle and its pairing, one call of `buildDecorations` after each callback, equal decorations do not touch the text, a decoration from state set in `didAddText` is there in the first frame, removing a plugin removes its decorations. With `RenderParagraph`, the stage 1 tests for static text: highlights across styled runs, `maxLines`, selection, semantics unchanged with highlights, what code outside of the plugin sees.

**To watch.** The render object must not replace its span in the middle of an event handler: a selection that changes during a drag reads the boxes of the text right after it notifies. That is why a request waits for the next frame. A request from an animation is the exception: build and layout of that frame have not started, so it is applied in that frame, and the decoration is not one frame behind the animation.

**Why one PR.** These were two PRs until 2026-12-04. The mixin alone is code that nothing uses, and a reviewer cannot see it work. The change to `RenderParagraph` is about 40 lines. Together they are about 480 lines of code.

**State.** The branch `text-plugin-span-TextPlugin` has it, on top of the branch of PR 1, with 24 tests.

### PR 3: `TextPluginScope`, `RichText` passes the plugins, exports, first sample

**Priority: P0.**

**Contains.** `widgets/text_plugin.dart` with `TextPluginScope` and its three constructors (a list of plugins, `exclude`, `none`), `maybeOf` and `of`. `RichText` passes `textPlugins ?? TextPluginScope.maybeOf(context)` to its render object. The exports. One API sample, a plugin that underlines a word.

**Tests.** Nesting, replacing a plugin of the same type, `exclude`, `none`, and the order of plugins (as installed).

**From here on** an app can use text plugins on static text.

### PR 4: `RenderEditable` adopts the mixin

**Priority: P1, text fields.**

**Contains.** The same as the second half of PR 2, for `RenderEditable`. A change that only changes colors and text decorations is a repaint.

**Tests.** The composing underline and a decoration on one range, caret rectangles unchanged, typing.

### PR 5: `EditableText` passes the plugins, and the obscured-text rule

**Priority: P1, text fields.**

**Contains.** `EditableText` passes the plugins to `RenderEditable`. With `obscureText` it passes none, neither those of the scope nor its own.

**Tests.** A plugin in a text field, and a password field gets no delegate.

### PR 6: `RenderParagraph` keeps the selection when only the styles of its span change

**Priority: P1, a bug.**

**Contains.** When `RenderParagraph.text` changes in a way that `TextSpan.compareTo` calls a layout change, and the plain text is the same string, the selectable fragments are kept and not created again.

**Why.** A decoration splits spans. Without this, a highlight that appears clears the selection of the user. It is also right without text plugins: an app that restyles part of a selected text loses the selection today.

**Tests.** A selection survives a change of the span that keeps the plain text. Independent of everything else.

**State.** Open as a draft, [flutter/flutter#197963](https://github.com/flutter/flutter/pull/197963), which fixes [flutter/flutter#197962](https://github.com/flutter/flutter/issues/197962). That issue describes the bug for an app without text plugins. The branch `text-plugin-span-keep-selection` has it on top of master, with a test that fails without the change. On that branch it applies to every `RenderParagraph`. On the prototype it applied only to a text with plugins.

### PR 7: `Icon` opts out of ambient text plugins

**Priority: P1, a bug.**

**Contains.** `Icon` draws a glyph with a `RichText`. In this design every `RichText` is covered, so a plugin would be given the private-use character of every icon as a text. `Icon` passes an empty list of plugins to its `RichText`.

**Tests.** A plugin in a scope with an `Icon` and a `Text` is given the text only.

**State.** On the prototype since 2026-12-03.

### PR 8: Covered routes

**Priority: P1, a bug.**

**Contains.** `TextPluginSuspension` in `Overlay`: text in a route that is covered by an opaque route is not given to plugins.

### PR 9: Document order

**Priority: P1, for find-in-page.**

**Left for a follow-up.** The order is wrong under a parent that shows its children in reverse, such as `ListView(reverse: true)`. This PR records that in a test. The fix is a step of [Section 7](#7-after-stage-1).

**Contains.** `TextPlugin.sortInDocumentOrder`. The comparison of two texts that it uses is private: no plugin needs it, and sorting with it is the slow way (decided in the review of the RFC on 2026-12-04). On the prototype `compareDocumentOrder` is still public.

**Tests.** A list scrolled upward, a text inserted between siblings, the two agree for parents with and without a sibling list. The doc comment says that the order is valid once the frame is laid out, and not in a lifecycle callback.

### PR 10: `TextDelegate.ensureVisible`

**Priority: P1, for find-in-page.**

**Contains.** The plugin passes a range. The framework computes its rectangle and calls `showOnScreen`. A call during a frame scrolls at the end of that frame.

**Tests.** A range off screen in a list, nested scrollables, a call from a lifecycle callback.

### PR 11: `SearchInPagePlugin`

**Priority: P1, find-in-page.**

**Contains.** The plugin of the RFC, Section 3.9, and `SearchMatch`. A sample with a search bar. The search bar of the sample announces the position of the active match to a screen reader (D7), with the count as a live region.

**Depends on the decisions.** D4 decides what happens to the active match when a text arrives. D2 is the gate. By D3, `decorationsPerFrame`, which spreads new decorations over frames, is how the plugin handles more than 128 texts that would change in one frame.

**Tests.** Matches across texts, the count and the index after a frame, next and previous, a lazy list scrolled upward, a covered route, a semantics test of the announcement in the sample, `active_match_lag_test.dart` as the record of what D4 decided, and `animation_lag_test.dart` for typing, animation and a text that changes in every frame.

**A rule that the plugin follows, and that the description should state.** What does not need the order of the texts is decided at build time. The plugin keeps the active match in the same text when that text changes and still has a match. Without that, the active color did not show at all while such a text changed in every frame.

### PR 12: Offscreen content

**Priority: P2.**

**Contains.** `OffscreenRenderingPolicy`, `OffscreenContentRenderingStrategy`, and `Viewport` reading them. Independent of text plugins. The same as in the painter plan.

### PR 13: `TextPlugin.needsOffscreenContent` and scope wiring

**Priority: P2.**

**Contains.** A scope whose plugins ask for offscreen content installs the eager policy for its subtree.

**To say in the description.** With spans this is the main way to get many mounted texts, and so the main way to have more than 128 texts change in one frame (D3).

---

## 7. After stage 1

Not planned in detail. In the order in which they would make sense:

| Step | What | Notes |
| :-- | :-- | :-- |
| The framework paints paint-only decorations | A decoration that only sets a background color is drawn by the render object and not put into the span | Tried on the prototype before the engine fix: a change of many highlights was about six times faster. Not measured with the fix, which removes a part of the same cost. It also makes two backgrounds on one range draw over each other. It could come before PR 11 if D2 does not go well |
| Reading order for reversed parents | A method on `RenderObject` that visits its children in reading order, with overrides in the flex (a column that lays out upwards) and in the sliver list (a reversed list). `sortInDocumentOrder` walks with it | A follow-up to PR 9, which lands the order of the render tree and a test that records the reversed cases. It is a new method on `RenderObject`, so it needs a review of its own (RFC, Section 7.7 and question 15). Open: a horizontal parent. Hit-test order and paint order were looked at and do not carry the direction |
| Stage 2 | The fields `recognizer`, `mouseCursor`, `onEnter`, `onExit`, `semanticsLabel` | One PR for the fields and the merge, one for a recognizer that works in a `SelectionArea`. Open: focus, editable fields |
| Stage 3, inline widgets | The field `replacement`, the offset mapping, and the element of `RichText` making its children from the text that the render object lays out. The render object stays the one place that asks the plugins and merges | **Built as an experiment on 2026-12-04**, on the branch `text-plugin-span-stage3-element`, on top of the prototype: about 180 lines in four files, 15 tests, and no change to a plugin or to a stage 1 test (RFC, Section 3.7). A chip that replaces a range, an anchor and a spoiler widget work, also in a `RichText` that the app creates directly. Open: what the geometry methods of `RenderParagraph` take on a text with a replacement, selection by paragraph across a replacement, and the cost, which is not measured. It adds two protected members to `MultiChildRenderObjectElement`. The widget-layer builder of the prototype is not needed for this and does not land |
| Stage 3, a host | Widgets over a range, and in text fields | The prototype has a small version, in which the wrapper widget also builds the span. Not built: the wrapper on top of the render object. It needs a widget around the text in any design |
| The demo app and the benchmark | Where they live, and whether the benchmark becomes a devicelab test | |

---

## 8. Test migration map

| Prototype test file | Tests | Goes to |
| :-- | --: | :-- |
| `test/painting/text_span_decoration_test.dart` | 16 | PR 1. The tests of replacements and of stage 2 fields wait |
| `test/painting/text_span_decoration_shaping_test.dart` | 8 | PR 1, if they can run without macOS system fonts. Otherwise they stay with the report |
| `test/widgets/text_plugin_span_test.dart` | 47 with both options, about half when the switch is gone | PR 2 (lifecycle, static text), 3 (scope), 4 (text fields), 5 (obscured), 8 (covered routes) |
| `test/widgets/text_plugin_corner_cases_test.dart` | 21 | PR 2 (inline widgets, truncated text), 3 (plugin lists, the same type twice), 5 (obscured text that changes), 7 (`Icon`), 9 (document order), 10 (`ensureVisible`), 13 (offscreen content). The 5 tests that record a gap go with the PR that would close it |
| `examples/text_plugins/test/active_match_lag_test.dart` | 8 with both options | PR 11 |
| `examples/text_plugins/test/animation_lag_test.dart` | 12 with both options | PR 2 (the animated decoration), PR 11 (the rest) |
| `examples/text_plugins/test/widget_test.dart` | 4 | PR 11, as framework tests |
| `examples/text_plugins/test/stage2_test.dart`, `stage3_test.dart` | 33, 25 | After stage 1 |
| `test/widgets/text_plugin_framework_highlight_test.dart` | 10 | With the step "the framework paints paint-only decorations" |
| `examples/text_plugins/test/visual_test.dart`, `visual_span_only_test.dart` | 2 | Do not land. They write images for the report |

The tests of document order, `ensureVisible`, offscreen content and covered routes of the painter prototype apply to this design as they are.

---

## 9. Risk register

| Risk | Likelihood | What it would cost | What to do |
| :-- | :-- | :-- | :-- |
| The engine fix lands late, or differs from the backport that was measured | Medium | Without the fix, 100 paragraphs that change in one frame cost 24 ms and not 8.7 ms | Do not ship PR 11 before the fix is in Flutter. Measure again on the first Flutter build that has it |
| More than 128 texts change in one frame. That needs a long page that is fully mounted, or offscreen content, and a query that matches most of it | Medium for an app that turns on offscreen content | The fix does not help above 128, and frames are dropped: about 70 ms for 300 paragraphs | `decorationsPerFrame` in `SearchInPagePlugin` (D3). The framework-painted background of [Section 7](#7-after-stage-1) is a further step |
| A reviewer does not accept that a plugin can break the text of the app with a font change (RFC, Section 7.3) | Medium | A restriction of `style` in PR 1 (D6) | Decide D6 in the review of PR 1 |
| "The later one wins" surprises plugin authors | Medium | A change of the merge after it is public | Decide D5 before PR 1 lands |
| The stale frame of the active match is not accepted | Low | A change of `SearchInPagePlugin`, or a late step for some decorations | D4. It is left in two situations, and the tests record both |
| An opaque background of a decoration hides the selection highlight (RFC, Section 7.4) | Medium | A plugin with an opaque highlight makes selected text look unselected | The default colors of `SearchInPagePlugin` are translucent. Open question 7 of the RFC |
| The web engine shapes differently at a span boundary | Unknown | A decoration that is safe on native changes the text on the web | Run the shaping tests on the web engine before PR 2 |
| Selection, semantics or the caret depend on the identity of the span in a way the tests do not cover | Low | A regression in text that has decorations | PR 2 and 4 run the existing text tests with a plugin that decorates everything |
| The rebase finds more conflicts than the painter prototype did | Low | Time | Step 0, item 1. PR 1 and PR 6 are on current master already |

---

## 10. Against the plan for the painter design

| | Painter plan | This plan |
| :-- | :-- | :-- |
| PRs for stage 1 | 15, after the post-layout phase was removed | 13 |
| First PR | The plugin interface in the rendering layer | The merge, in the painting layer, with no plugin code |
| A change to the frame pipeline | None any more | None |
| Prep PRs in the render objects | Local geometry helpers in `RenderEditable` | Keeping the selection in `RenderParagraph` |
| What a render object does | Calls painters behind and in front of the text | Gives another span to its text painter |
| Gates outside of the framework | None | The engine fix |
| The same in both | `TextPluginScope`, document order, `ensureVisible`, covered routes, the obscured-text rule, offscreen content | |

The framework code of stage 1 is smaller here, because there is no painter type, no layout object and no painting pass. The risk is in other places: in the merge, which touches the span of the app, and in the engine, which this plan does not control.
