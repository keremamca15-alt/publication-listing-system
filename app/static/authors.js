(() => {
  const list = document.querySelector(".author-list");
  const add = document.querySelector(".add-author");
  const template = list.firstElementChild.cloneNode(true);

  // Form fields are submitted in DOM order. No separate order input is needed.
  function refresh() {
    const rows = Array.from(list.children);
    const selected = new Set(rows.map(row => row.querySelector("select").value));
    rows.forEach((row, index) => {
      const label = "Author " + (index + 1);
      const select = row.querySelector("select");
      row.querySelector(".author-position").textContent = label;
      select.setAttribute("aria-label", label);
      for (const option of select.options) {
        option.disabled = option.value !== "" && !option.selected && selected.has(option.value);
      }
      const up = row.querySelector('[data-action="up"]');
      const down = row.querySelector('[data-action="down"]');
      const remove = row.querySelector('[data-action="remove"]');
      up.disabled = index === 0;
      down.disabled = index === rows.length - 1;
      up.setAttribute("aria-label", "Move " + label + " up");
      down.setAttribute("aria-label", "Move " + label + " down");
      remove.setAttribute("aria-label", "Remove " + label);
    });
    add.disabled = selected.has("") || rows.length >= template.querySelector("select").options.length - 1;
  }

  add.addEventListener("click", () => {
    const row = template.cloneNode(true);
    list.append(row);
    refresh();
    row.querySelector("select").focus();
  });
  list.addEventListener("change", refresh);
  list.addEventListener("click", event => {
    const button = event.target.closest("button");
    if (!button || button.disabled) return;
    const row = button.closest(".author-row");
    let focusRow = row;
    if (button.dataset.action === "remove") {
      if (list.children.length === 1) return;
      focusRow = row.nextElementSibling || row.previousElementSibling;
      row.remove();
    } else if (button.dataset.action === "up") {
      list.insertBefore(row, row.previousElementSibling);
    } else if (button.dataset.action === "down") {
      list.insertBefore(row.nextElementSibling, row);
    }
    refresh();
    focusRow.querySelector("select").focus();
  });
  add.hidden = false;
  refresh();
})();
