"use strict";
function tr(text) { return typeof window !== "undefined" && window.StartAppI18n ? window.StartAppI18n.t(text) : text; }

/*
 * CTW Launcher prototype download pointer reader (WIRED by download-wire.js).
 *
 * This module is the website side of .github/release/pick_release_pointer.py.
 * It validates a pointer document (schema 1) emitted by that selector and
 * renders the download state for both CTAs.
 *
 * Contract:
 *  - The module makes NO network call by itself. download-wire.js passes the
 *    same-origin pointer.json URL (deployed atomically with the site).
 *  - The page CSP is connect-src 'self': the same-origin fetch is allowed and
 *    no external origin is needed.
 *  - validate() never invents a URL: every field must come from the document,
 *    and the download URL must come from the published release (the selector
 *    already enforces that).
 *  - The disabled, honest default state is preserved for every outcome that is
 *    not a fully valid pointer (no candidate, invalid document, fetch failure).
 *
 * Integration contract (for the activation change and for any CTA redesign):
 *   StartAppPointer.validate(doc) -> {state:"ok", pointer} | {state:"none", reason}
 *                                    | {state:"invalid", reason}
 *   StartAppPointer.render(els, result) - els: {button, note} (button is a
 *     <button>; render only rewires its click handler and text, so the CTA
 *     markup/styling stays owned by the page design).
 *   StartAppPointer.load(url) -> Promise<result> (fetch + validate; https only).
 */
(function (global) {
  const VERSION_RE = /^[0-9]+\.[0-9]+\.[0-9]+-proto\.[0-9]+$/;
  const SHA_RE = /^[0-9a-f]{40}$/;
  const SHA256_RE = /^[0-9a-f]{64}$/;
  const ASSET = "StartApp-win-x64.zip";
  // Installer layout (beta): the download is the installer itself. Its file name
  // carries the version, so the expected asset is derived from the version and
  // nothing else in the pointer can choose it.
  const INSTALLER_VERSION_RE = /^[0-9]+\.[0-9]+\.[0-9]+-(proto|beta)\.[0-9]+$/;
  const installerAsset = function (version) { return "CTW-Launcher-Setup-" + version + ".exe"; };
  // The only origin a download URL may point at: this repo's Releases. A pointer
  // naming any other host, repo path, tag or filename fails validation - the
  // site never sends the user somewhere the pipeline did not publish.
  const REPO = "my-sochen/Start-app";

  function invalid(reason) {
    return { state: "invalid", reason: reason };
  }

  function validate(doc) {
    if (!doc || typeof doc !== "object" || Array.isArray(doc)) {
      return invalid("pointer document is not a JSON object");
    }
    if (doc.schema !== 1) return invalid("unsupported pointer schema");
    const isInstaller = doc.layout === "installer-v1";
    if (doc.channel !== "prototype" && !(isInstaller && doc.channel === "beta")) {
      return invalid("pointer channel is not prototype");
    }
    // The selector emits {candidate: null, reason} when nothing qualifies:
    // "no published prerelease with ui_gate=passed exists" is a normal result.
    if (doc.candidate === null) {
      return {
        state: "none",
        reason: typeof doc.reason === "string" ? doc.reason : "no qualifying candidate",
      };
    }
    if (typeof doc.version !== "string" || !(isInstaller ? INSTALLER_VERSION_RE : VERSION_RE).test(doc.version)) {
      return invalid("version is not X.Y.Z-proto.N");
    }
    const asset = isInstaller ? installerAsset(doc.version) : ASSET;
    if (doc.tag !== "v" + doc.version) return invalid("tag does not match version");
    if (typeof doc.commit !== "string" || !SHA_RE.test(doc.commit)) {
      return invalid("commit is not a full 40-char sha");
    }
    if (doc.asset !== asset) return invalid("asset is not " + asset);
    if (typeof doc.url !== "string" || !doc.url.startsWith("https://")) {
      return invalid("download URL missing or not https");
    }
    const expected =
      "https://github.com/" + REPO + "/releases/download/" + doc.tag + "/" + asset;
    if (doc.url !== expected) {
      return invalid("download URL is not this repo's release asset for the tag");
    }
    if (typeof doc.label !== "string" || doc.label.length === 0) {
      return invalid("prototype label missing");
    }
    if (doc.sha256 !== null && (typeof doc.sha256 !== "string" || !SHA256_RE.test(doc.sha256))) {
      return invalid("sha256 is not 64 lowercase hex");
    }
    if (doc.size !== null && (!Number.isInteger(doc.size) || doc.size <= 0)) {
      return invalid("size is not a positive integer");
    }
    if (doc.layout !== undefined && !["legacy-flat-v1", "portable-v1", "installer-v1", "unknown"].includes(doc.layout)) {
      return invalid("unsupported package layout");
    }
    return {
      state: "ok",
      pointer: {
        layout: doc.layout === undefined ? "unknown" : doc.layout,
        version: doc.version,
        tag: doc.tag,
        commit: doc.commit,
        url: doc.url,
        label: doc.label,
        sha256: doc.sha256,
        size: doc.size,
      },
    };
  }

  // Left-to-right data (tags, versions, sizes, hashes) embedded in the RTL
  // Hebrew copy is wrapped in Unicode isolates so the bidi algorithm keeps it
  // in logical order instead of scrambling mixed runs.
  const LRI = "\u2066";
  const PDI = "\u2069";
  const ltr = function (text) {
    return LRI + text + PDI;
  };

  function formatSize(bytes) {
    if (bytes === null) return null;
    return (bytes / (1024 * 1024)).toFixed(1) + " MB";
  }

  // render only mutates the elements it is given. On any non-ok result it keeps
  // the button disabled and writes an honest note; it never renders a URL that
  // did not pass validate(). els.label is optional: a rich CTA (icons, nested
  // markup) passes the specific element whose text may change, so the CTA's own
  // markup is never flattened; without it the button's textContent is set.
  function render(els, result) {
    const button = els.button;
    const note = els.note;
    if (!button) return;
    const setLabel = function (text) {
      if (els.label) els.label.textContent = text;
      else button.textContent = text;
    };
    if (result.state === "ok") {
      const p = result.pointer;
      button.disabled = false;
      // Keep the primary action simple; the exact actual version stays visible
      // in the button's version element and in the technical details.
      setLabel(tr("הורדה חינם"));
      // onclick assignment, not addEventListener: repeated renders replace the
      // binding instead of accumulating handlers, and a later non-ok render can
      // clear it (no stale URL stays clickable).
      button.onclick = function () {
        global.location.assign(p.url);
      };
      // Rich CTAs pass els.detail (the body of a collapsed verification
      // panel): the full metadata goes there and the visible note stays short.
      const metaTarget = els.detail || note;
      if (els.detail && note) {
        note.textContent = tr(p.layout === "installer-v1" ? "Windows x64 · קובץ התקנה (EXE)" : "Windows x64 · קובץ ZIP");
      }
      if (els.detail && els.detail.parentNode) els.detail.parentNode.hidden = false;
      if (metaTarget) {
        const size = formatSize(p.size);
        if (typeof metaTarget.replaceChildren === "function" && typeof document !== "undefined") {
          // Real DOM: scoped elements keep LTR data readable and unbreakable
          // (tags/versions never split on narrow screens); only the long hash
          // token is allowed to wrap.
          const mk = function (cls, text) {
            const span = document.createElement("span");
            span.className = cls;
            span.textContent = text;
            return span;
          };
          const nodes = [mk("ptr-row", tr("גרסה: ")), mk("ptr-ltr", p.version)];
          if (size) nodes.push(mk("ptr-row", tr("גודל הקובץ: ")), mk("ptr-ltr", size));
          if (p.sha256) {
            nodes.push(mk("ptr-row", tr("קוד אימות (SHA-256):")));
            nodes.push(mk("ptr-sha", p.sha256));
          }
          metaTarget.replaceChildren.apply(metaTarget, nodes);
        } else {
          // Text-only fallback (offline tests): Unicode isolates carry the
          // same bidi protection without markup.
          const parts = [tr("גרסה: ") + ltr(p.version)];
          if (size) parts.push(ltr(size));
          if (p.sha256) parts.push(ltr("sha256: " + p.sha256));
          metaTarget.textContent = parts.join("\n");
        }
      }
      return;
    }
    button.disabled = true;
    button.onclick = null;
    if (els.detail && els.detail.parentNode) {
      els.detail.textContent = "";
      els.detail.parentNode.hidden = true;
    }
    setLabel(
      result.state === "none" ? tr("אין הורדה זמינה כרגע") : tr("הורדה לא זמינה")
    );
    if (note) {
      note.textContent =
        result.state === "none"
          ? tr("אין עדיין גרסת אב-טיפוס שעברה את כל הבדיקות ואושרה להורדה.")
          : tr("לא ניתן לאמת כרגע גרסה להורדה. ההורדה נשארת כבויה.");
    }
  }

  function load(pointerUrl) {
    if (typeof pointerUrl !== "string" || !pointerUrl.startsWith("https://")) {
      return Promise.resolve(invalid("pointer URL is not https"));
    }
    return fetch(pointerUrl, { cache: "no-store", credentials: "omit" })
      .then(function (res) {
        if (!res.ok) return invalid("pointer fetch failed: HTTP " + res.status);
        return res.json().then(validate, function () {
          return invalid("pointer response is not JSON");
        });
      })
      .catch(function () {
        return invalid("pointer fetch failed");
      });
  }

  global.StartAppPointer = { validate: validate, render: render, load: load };
  if (typeof module !== "undefined" && module.exports) {
    module.exports = global.StartAppPointer;
  }
})(typeof window !== "undefined" ? window : globalThis);
