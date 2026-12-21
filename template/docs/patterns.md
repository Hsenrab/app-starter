# Shared page patterns

Follow the [shared style guide](shared/style-guide.md) for the look and page rules.
See `/dev/patterns/` in development for examples. Use the shared stylesheet;
do not copy the CSS into an app.

## Choice groups

**Use this when:** choosing from related options. Groups stack; use the default
row for short names, or add `choice-options--list` for long names, more than
about six options, or options people need to compare.

```html
<fieldset class="choice-group">
  <legend>Choose activities</legend>
  <div class="choice-options">
    <label><input type="checkbox" name="activity" value="walk"> Walk</label>
    <label><input type="checkbox" name="activity" value="read"> Read</label>
  </div>
</fieldset>
```

**Setting:** add `choice-options--list` to `choice-options` for one option per
line; omit it for a wrapping row. The same markup works with radio buttons.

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
