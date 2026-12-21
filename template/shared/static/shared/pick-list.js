document.addEventListener("htmx:beforeSwap", (event) => {
  const input = event.detail.requestConfig?.elt;
  if (input?.name !== "chosen" || !input.closest(".pick-list")) return;
  const results = event.detail.target;
  results.pickListSelection = {
    value: input.value,
    focused: document.activeElement === input,
    scroll: results.querySelector(".pick-list__choices").scrollTop,
  };
});

document.addEventListener("htmx:afterSwap", (event) => {
  const previous = event.detail.requestConfig?.target?.pickListSelection;
  if (!previous) return;
  const results = event.target;
  const choices = results.querySelector(".pick-list__choices");
  if (previous.focused) {
    const input = Array.from(choices.querySelectorAll('input[name="chosen"]'))
      .find((choice) => choice.value === previous.value);
    if (input) input.focus({ preventScroll: true });
  }
  choices.scrollTop = previous.scroll;
  delete event.detail.requestConfig.target.pickListSelection;
});
