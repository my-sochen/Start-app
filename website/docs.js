"use strict";
/*
 * Guide behavior: local chapter search and deep-link reveal. init() is
 * idempotent and is called again by the client-side router after the guide is
 * swapped in. Window-level listeners are registered once and read the live DOM.
 */
(function () {
  function parts() {
    var input = document.querySelector("#doc-search");
    if (!input) return null;
    return {
      input: input,
      sections: Array.prototype.slice.call(document.querySelectorAll("[data-doc]")),
      status: document.querySelector("#search-status"),
    };
  }
  function applySearch() {
    var p = parts();
    if (!p) return;
    var query = p.input.value.trim().toLocaleLowerCase(document.documentElement.lang || "he");
    var count = 0;
    p.sections.forEach(function (section) {
      var visible =
        !query || section.textContent.toLocaleLowerCase(document.documentElement.lang || "he").includes(query);
      section.hidden = !visible;
      if (visible) count++;
      var link = document.querySelector('.sidebar a[href="#' + section.id + '"]');
      if (link) link.hidden = !visible;
    });
    document.querySelector("#no-results").hidden = count !== 0;
    queueCurrent();
    p.status.textContent = window.StartAppI18n
      ? window.StartAppI18n.t(query ? "{count} פרקים מתוך {total}" : "{total} פרקי מדריך", {count: count, total: p.sections.length})
      : query ? count + " פרקים מתוך " + p.sections.length : p.sections.length + " פרקי מדריך";
  }
  function showHash() {
    var p = parts();
    if (!p || !location.hash) return;
    var target = document.getElementById(decodeURIComponent(location.hash.slice(1)));
    if (target && target.hidden) {
      p.input.value = "";
      applySearch();
      target.scrollIntoView();
    }
  }
  // Current-chapter highlight in the chapter list: read-only, never scrolls or focuses.
  var spyQueued = false;
  function updateCurrent() {
    spyQueued = false;
    var p = parts();
    if (!p) return;
    var bar = document.querySelector(".pinned-top") || document.querySelector("header");
    var line = (bar ? bar.getBoundingClientRect().bottom : 85) + 40;
    var current = null;
    p.sections.forEach(function (s) {
      if (s.hidden) return;
      if (s.getBoundingClientRect().top <= line) current = s;
    });
    if (!current) current = p.sections.filter(function (s) { return !s.hidden; })[0] || null;
    Array.prototype.forEach.call(document.querySelectorAll(".sidebar nav a"), function (a) {
      var on = !!current && a.getAttribute("href") === "#" + current.id;
      if (on) a.setAttribute("aria-current", "location"); else a.removeAttribute("aria-current");
      a.classList.toggle("toc-current", on);
    });
  }
  function queueCurrent() {
    if (spyQueued) return;
    spyQueued = true;
    requestAnimationFrame(updateCurrent);
  }
  window.addEventListener("scroll", queueCurrent, {passive: true});
  window.addEventListener("resize", queueCurrent);
  function init() {
    var p = parts();
    if (!p) return;
    p.input.addEventListener("input", applySearch);
    applySearch();
    showHash();
    queueCurrent();
  }
  window.addEventListener("hashchange", showHash);
  window.addEventListener("beforeprint", function () {
    var p = parts();
    if (p) p.sections.forEach(function (s) { s.hidden = false; });
  });
  window.addEventListener("afterprint", applySearch);
  window.StartAppDocs = { init: init };
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();
