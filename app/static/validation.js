(() => {
  const messages = {
    id: "Please enter a publication ID.",
    title: "Please enter a publication title.",
    year: "Please enter a year between 1 and 9999.",
    venue: "Please enter a venue ID.",
    author: "Please select an author.",
    confirm: "Please confirm that you want to delete this publication.",
    term: "Please enter a keyword, title or name."
  };

  // Capture invalid events because they don't bubble, including on new author rows.
  document.addEventListener("invalid", ({ target }) => {
    if (target.validity.customError) return;
    let message = messages[target.name];
    if (!message) return;
    if (target.type === "number" && !target.validity.valueMissing) {
      message = target.name === "year"
        ? "The year must be a whole number between 1 and 9999."
        : "The ID must be a whole number greater than zero.";
    }
    target.setCustomValidity(message);
  }, true);

  function clearMessage({ target }) {
    if (messages[target.name]) target.setCustomValidity("");
  }
  document.addEventListener("input", clearMessage);
  document.addEventListener("change", clearMessage);

  const update = document.querySelector(".update .operation-form");
  update?.addEventListener("submit", event => {
    const { title, year } = update.elements;
    if (title.value.trim() || year.value) return;
    event.preventDefault();
    title.setCustomValidity("Enter a new title, a new year, or both.");
    title.reportValidity();
    title.setCustomValidity("");
  });
})();
