# Shared page patterns

See `/dev/patterns/` in development for examples. Use the shared stylesheet;
do not copy the CSS into an app.

## Card grid

**Use this when:** several related cards should fit the available space.
The grid keeps their markup order and stacks them when space is narrow.

```html
<div class="cards-container">
  <div class="cards">
    <article class="card">First card</article>
    <article class="card">Second card</article>
  </div>
</div>
```

**Setting:** `--card-min` sets the preferred minimum card width on the grid
(default `250px`); cards can shrink below it to fit a narrower container. The
`cards-container` makes the grid's gap and card padding respond to its width,
using `--card-gap`, `--card-gap-narrow`, `--card-padding`, and
`--card-padding-narrow` from `tokens.css`. A page containing a card uses the
warm page background rather than the usual white main box.

## Card

**Use this when:** content needs a distinct, scannable surface. The heading
is optional; choose a heading level that fits the page.

```html
<article class="card" style="--card-colour: #317153">
  <header class="card__heading"><h2>Heading</h2></header>
  <p>Card content.</p>
</article>
```

**Setting:** `--card-colour` sets the edge and heading tint for that card.
Omit it to use the app accent. Text stays the normal dark text; the tint is
deliberately light even when the chosen colour is dark. `--card-tint` controls
the tint strength for all cards (default `18%`).

## Folded card

**Use this when:** supporting content can be disclosed on demand. The native
`details` element opens and closes without JavaScript.

```html
<article class="card" style="--card-colour: #317153">
  <details>
    <summary class="card__heading">Heading</summary>
    <p>Card content.</p>
  </details>
</article>
```

**Setting:** `--card-colour` works exactly as on a card; omit it for the app
accent. Add `open` to `details` if the content should start expanded.

## Progress bar

Include `shared/patterns/bar.html` with either `done` and `needed` counts or
`flags`, an ordered list of booleans. A flag shows exactly which part is done:

```django
{% include "shared/patterns/bar.html" with flags=parts_done label="Skills" only %}
{% include "shared/patterns/bar.html" with done=minutes needed=goal unit="min" label="Time" only %}
```

An optional `size` is `auto` (the default), `full`, `compact`, or `mini`.
Full shows the count, bar and percentage, compact omits the percentage, and
mini shows only the count. Auto hides the percentage below 140px of track
space and shows just the count below 60px; these breakpoints are in
`tokens.css`. Segments switch to a smooth bar when they cannot each fit at
least 8px. Pass `show_percent=False` to hide the percentage.
Counts must be non-negative integers. More than 12 parts and all bars with a
`unit` use a smooth bar. The fill uses the enclosing `--card-colour`, or the
accent if there is none; pass `bar_colour` to set `--bar-colour` on one bar.
Bars stop growing at `--bar-max` (default `18rem`). Wrap related bars in
`<div class="bars">` to align their count, track, extra and percentage columns
within that group. A single bar needs no wrapper. Counts and percentages use
tabular numbers, with a thin space around the slash. Screen readers hear the
count and, for segmented bars, which parts are done.

## Status label

Include `shared/patterns/status.html` with `status="complete"`,
`status="in_progress"`, or `status="not_started"`. The text is always shown;
the colours use the status tokens in `tokens.css`.
