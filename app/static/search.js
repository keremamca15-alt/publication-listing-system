(() => {
  const form = document.querySelector(".search-form");
  const { kind, term } = form.elements;
  const list = document.getElementById("suggestions");
  const choices = JSON.parse(document.getElementById("search-data").textContent);
  const placeholders = { keyword: "", author: "e.g. Ada Yilmaz", institution: "e.g. Cedar Valley University" };
  let active = -1;

  function normalize(text) {
    return text.trim().toLowerCase().replace(/ı/g, "i").normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "").replace(/\s+/g, " ");
  }

  function closeList() {
    active = -1;
    list.hidden = true;
    term.setAttribute("aria-expanded", "false");
    term.removeAttribute("aria-activedescendant");
  }

  function showMatches() {
    closeList();
    const query = normalize(term.value);
    const names = choices[kind.value] || [];
    const matches = names.filter(name => normalize(name).includes(query));
    const rank = name => normalize(name) === query ? 0 : normalize(name).startsWith(query) ? 1 : 2;
    matches.sort((a, b) => rank(a) - rank(b));
    list.replaceChildren();
    matches.forEach((name, i) => {
      const option = document.createElement("li");
      option.id = "suggestion-" + i;
      option.setAttribute("role", "option");
      option.setAttribute("aria-selected", "false");
      option.textContent = name;
      list.append(option);
    });
    if (matches.length) {
      list.hidden = false;
      list.scrollTop = 0;
      term.setAttribute("aria-expanded", "true");
    }
  }

  function choose(option) {
    term.value = option.textContent;
    term.setCustomValidity("");
    closeList();
    form.requestSubmit();
  }

  function setPlaceholder() {
    term.placeholder = placeholders[kind.value];
  }

  setPlaceholder();
  kind.addEventListener("change", async () => {
    closeList();
    term.value = "";
    setPlaceholder();
    term.focus();
    const key = kind.value;
    if (!choices[key]) {
      // Load each category once per page. Typing never makes a request.
      try {
        const response = await fetch(kind.selectedOptions[0].dataset.url);
        if (!response.ok) return;
        choices[key] = await response.json();
      } catch {
        return; // The search form still works if suggestions are unavailable.
      }
      if (key === kind.value && document.activeElement === term) showMatches();
    }
  });

  term.addEventListener("input", showMatches);
  term.addEventListener("focus", () => { term.select(); showMatches(); });
  term.addEventListener("click", () => { if (list.hidden) showMatches(); });
  term.addEventListener("blur", closeList);
  list.addEventListener("mousedown", event => event.preventDefault());
  list.addEventListener("click", event => {
    const option = event.target.closest('[role="option"]');
    if (option) choose(option);
  });
  term.addEventListener("keydown", event => {
    if (event.isComposing) return;
    if (event.key === "Escape" && !list.hidden) {
      event.preventDefault();
      closeList();
    } else if (event.key === "Enter" && active >= 0) {
      event.preventDefault();
      choose(list.children[active]);
    } else if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      if (list.hidden) showMatches();
      const count = list.children.length;
      if (!count) return;
      event.preventDefault();
      if (active >= 0) list.children[active].setAttribute("aria-selected", "false");
      if (event.key === "ArrowDown") active = (active + 1) % count;
      else active = active <= 0 ? count - 1 : active - 1;
      const option = list.children[active];
      option.setAttribute("aria-selected", "true");
      term.setAttribute("aria-activedescendant", option.id);
      option.scrollIntoView({ block: "nearest" });
    }
  });
})();
