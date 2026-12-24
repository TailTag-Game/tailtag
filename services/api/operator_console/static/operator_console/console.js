// Small enhancements for the operator console pages (#576). Every page and
// every action also works without this script.
(() => {
  "use strict";

  document.documentElement.classList.add("js");

  const toggleMenu = (button) => {
    const open = button.getAttribute("aria-expanded") !== "true";
    button.setAttribute("aria-expanded", String(open));
    document.querySelector(".nav").classList.toggle("nav--open", open);
    document.querySelector(".top").classList.toggle("top--open", open);
  };

  // Show the confirmation page of an action as a dialog on the current page.
  let opening = false;
  const confirmInDialog = async (link) => {
    if (opening || document.querySelector("dialog")) return;
    opening = true;
    try {
      const response = await fetch(link.href);
      if (!response.ok || response.redirected) throw new Error("No confirmation");
      const page = new DOMParser().parseFromString(await response.text(), "text/html");
      const panel = page.querySelector(".confirm");
      if (!panel) throw new Error("No confirmation");
      const dialog = document.createElement("dialog");
      dialog.setAttribute("aria-labelledby", "confirm-title");
      dialog.append(panel);
      dialog.addEventListener("close", () => {
        dialog.remove();
        link.focus();
      });
      document.body.append(dialog);
      dialog.showModal();
    } catch {
      window.location.assign(link.href);
    } finally {
      opening = false;
    }
  };

  document.addEventListener("click", (event) => {
    const button = event.target.closest("[data-menu]");
    if (button) {
      toggleMenu(button);
      return;
    }
    const cancel = event.target.closest("dialog [data-cancel]");
    if (cancel) {
      event.preventDefault();
      cancel.closest("dialog").close();
      return;
    }
    const link = event.target.closest("a[data-confirm]");
    const plain =
      event.button === 0 && !(event.metaKey || event.ctrlKey || event.shiftKey || event.altKey);
    if (link && plain && window.HTMLDialogElement) {
      event.preventDefault();
      confirmInDialog(link);
    }
  });

  // Stop a tag token or a catch credential before a search sends it. The
  // server also removes one from the address.
  const secret = /[A-Za-z0-9_-]{43}/;
  document.addEventListener("submit", (event) => {
    const field = event.target.querySelector('input[type="search"]');
    if (!field) return;
    document.getElementById("search-warning")?.remove();
    if (!secret.test(field.value)) return;
    event.preventDefault();
    const warning = document.createElement("p");
    warning.id = "search-warning";
    warning.className = "errorlist";
    warning.setAttribute("role", "alert");
    warning.textContent = "Do not search for a tag or a catch code. Use a name or an ID.";
    field.value = "";
    field.closest("form").append(warning);
    field.focus();
  });

  // A second click must not send the same action twice.
  document.addEventListener("submit", (event) => {
    if (event.target.method !== "post") return;
    if (event.target.dataset.sent) event.preventDefault();
    event.target.dataset.sent = "true";
  });
  window.addEventListener("pageshow", () => {
    for (const form of document.querySelectorAll("form[data-sent]")) delete form.dataset.sent;
  });
})();
