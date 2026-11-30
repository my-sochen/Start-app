# cycle1 UI flow: files and the checks each one runs

The former single file `cycle1-flow.ps1` (3,245 lines) was split mechanically into these files. They run in this order, in one process,
so the window, the store and the variables carry over exactly as before. `E2E_STOP_BEFORE` still ends the flow early.

Checks listed (Assert/Info calls with a literal name): 213. Names built from variables are not listed.

## harness.ps1 (225 lines, 1 named checks)
- manual type selected: $typeName

## 00-setup.ps1 (28 lines, 4 named checks)
- app window opened with no store
- automation window found
- test app positioned fully inside runner screen before pixel probes
- main window handle captured for owner-aware dialog discovery

## 01-overview-create.ps1 (19 lines, 9 named checks)
- overview shown at startup
- create form boxes found
- after create the app returns to the main screen
- main screen after create is not the details screen
- creation date persisted
- empty state message in Hebrew
- empty state has an add-item button
- category defaults to כללי
- create uses its displayed default blue and no image

## 02-manual-adds.ps1 (60 lines, 17 named checks)
- add form boxes found
- instance name shown instead of derived name
- empty message gone after first add
- file add form has an עיון button
- file add form labels the field נתיב קובץ
- file add form has the file-kind box
- folder add form labels the field נתיב תיקייה
- website add form has no עיון button
- file add form has the open-with dropdown
- site add form has the open-with dropdown
- program add form has no open-with dropdown
- three rows listed (targets visible)
- sites and files groups exposed by current UIA identity
- details category combo still shows כללי after adds
- picker shows the environments tab
- picker shows the full list tab
- full list marks items already in the environment

## 03-duplicate-add.ps1 (23 lines, 6 named checks)
- duplicate warning shown, nothing added yet
- cancel kept a single instance
- duplicate warning shown again
- confirm added a second independent instance
- store.json: two separate instances of the link, instance name persisted
- store.json: workspace description and creation date persisted

## 04-item-row-open.ps1 (13 lines, 2 named checks)
- item name click sent exactly its own open request
- single-item open really started notepad

## 05-item-actions-and-edit.ps1 (65 lines, 12 named checks)
- details viewport scroll before the first-row menu
- item menu offers the current nine actions
- full edit action is offered directly and in the item menu
- saved item add-to submenu is available even with one workspace
- saved item add-to offers all five destinations
- address popup opened
- address popup is address-only (no item name field)
- website address popup is titled עריכת כתובת
- path popup is titled עריכת נתיב
- edit form shows the address too
- edited instance name shown
- store.json: that instance renamed, target untouched

## 06-open-with-popup.ps1 (14 lines, 3 named checks)
- free program-path entry removed
- shared dropdown offers deferred Other action
- ESC collapses list without dismissing context dialog

## 07-details-editing.ps1 (9 lines, 2 named checks)
- any change shows a Save button
- saved name persisted to store.json

## 08-unsaved-changes-guard.ps1 (12 lines, 3 named checks)
- unsaved dialog shown with both spec buttons
- X returned to editing, changes kept
- back in overview, unsaved edit discarded

## 09-two-stage-open.ps1 (29 lines, 7 named checks)
- details reopened from card
- initial item selection is shown before checks
- no notepad started after preconfirmation cancel
- report honestly says request sent
- report includes missing target and skip reason
- notepad really started for ok.txt
- last opened recorded after a real open

## 10-empty-workspace.ps1 (14 lines, 4 named checks)
- empty workspace details show the Hebrew empty message
- empty workspace launch is present and disabled
- empty workspace has no launch-selection dialog
- empty workspace disabled launch leaves the store unchanged

## 11-card-actions-menu.ps1 (51 lines, 13 named checks)
- overview shows no stray delete button outside the card menu
- two cards available for the card-click check
- clicking empty card body opens details
- clicking the disabled שגר does not open details
- help menu offers the online guide
- help menu no longer offers About
- help menu closed
- menu shows the six actions including מחק סביבה
- delete confirmation opened and names the workspace
- delete confirmation closed
- cancelling the delete leaves the store unchanged
- details opened from the menu (הצג)
- details offers מחק סביבה

## 12-card-design-popup.ps1 (78 lines, 14 named checks)
- design popup opened
- baseline design object present and carries its identity
- baseline design property presence (store contract: absent means null)
- design persisted state before preview edits
- eligible app-owned dialogs before upload click
- first native picker readiness elapsed (not a performance gate)
- native picker opened on upload click
- picker discovered
- exactly one eligible app-owned picker after one upload click
- first native picker actually closed before the duplicate check
- no second native picker within 3s after the first closed (single VM subscription)
- card image path editor present after the cancelled picker
- card image path value readable after the cancelled picker
- image path unchanged after the cancelled picker

## 13-card-design-preview-unsaved.ps1 (116 lines, 14 named checks)
- persisted design unchanged after typing the color (preview is unsaved)
- preview shows the UNSAVED color before save (fresh element rect each poll)
- persisted design unchanged after typing the probe image path
- preview shows the UNSAVED image before save, frame-to-image transitions verified red
- frame bands match FrameThickness 1,8,1,1 scaled by DPI: thick top, thin sides, bottom edge shows the frame-tinted-over-red visible signature (bounded to the observed red-image scenario, 96 DPI), top clearly thickest
- missing preview probe file is actually absent
- persisted design unchanged after typing the missing image path
- preview falls back to the color for a missing image path, before save
- design popup closed after save
- design persisted to the store
- after save: persisted design is exactly the new color + missing image path
- design popup reopened with the saved color
- app survived a missing image path
- missing image path persisted as a reference

## 14-card-design-native-picker-and-saved-image.ps1 (2089 lines, 35 named checks)
- picker-accept probe image written to disk
- owned picker cleanup
- owned picker cleanup left no picker open
- design popup reopened for picker-accept upload
- card color readback succeeded and shows the persisted color before accept
- exactly one native picker opened for the accept flow
- owned picker revalidated before any drive
- owned picker dialog native child windows (bounded, before UIA walk)
- owned picker dialog UIA raw tree (bounded, dialog-only)
- exactly one unambiguous filename edit identity in the picker
- exactly one unambiguous filename edit identity in the picker
- native identity revalidated (full chain + unique fresh root) immediately before WM_SETTEXT
- picker identity strategy attempts (always logged)
- native picker accept drive path
- native picker closed after the accept attempt
- no picker remains open or queued behind the accepted one (3s bounded poll)
- store.json unchanged by the picker accept alone (strict raw before/after compare; persist happens only at the explicit Save)
- card image path readback succeeded after the accept (no fail-open empty)
- card image path filled by the ACCEPTED native picker (code-behind result, not typed)
- complete native acceptance gate before any downstream save (all pregates + exactly one attempted click + dialog gone + no queued picker + store unchanged + app path readback; transport recorded separately)
- preview shows the picker-accepted image before save
- design popup closed after accept-save
- after accept-save: persisted design is exactly the picker-accepted image + kept color
- GATE saved-card PrintWindow oracle ($tag): structure+capture+measure+evidence on the ONE actual capture (96 DPI model domain, painted-bounds anchored; unsupported DPI or missing evidence/audit refuses)
- saved card list item resolved from its named button
- saved card crop rect positive and contained in the app window and screen
- saved card frame measured px vs preview px (all candidate columns reported)
- LEGACY (non-gating; item-fraction sampling, painted-face anchor invalid in observed run 43553053012 - superseded by the GATE below) saved card face columns
- LEGACY (non-gating; item-fraction sampling, painted-face anchor invalid in observed run 43553053012 - superseded by the GATE below) saved card frame vs AGREED rule
- design popup reopened for remove image
- readback shows the picker-accepted image path before remove
- remove image clears the unsaved design path (editor present, read succeeded, value empty)
- preview falls back to the color after remove image (before save)
- after remove-save: persisted image cleared (explicit no-image), color kept
- LEGACY (non-gating; same-card center pixel, painted-face anchor invalid in observed run 43553053012 - superseded by the GATE below) saved card color background with NO image

## 15-category-popup.ps1 (19 lines, 4 named checks)
- category popup opened with כללי current
- custom category listed
- custom category persisted to the store
- details opened

## 16-item-menu-fits-window.ps1 (14 lines, 3 named checks)
- item rows present for the menu placement check
- last-row item menu opened
- every menu entry fully visible inside the window (all actions usable, none scroll-hidden or clipped)

## 17-four-group-view.ps1 (18 lines, 3 named checks)
- four-group add form boxes found
- four type groups exposed by current UIA identity
- four rows listed, one per type

## 18-saved-item-delete.ps1 (49 lines, 12 named checks)
- shared fixture: exactly one catalog item for ok.txt
- shared fixture: both workspaces hold a membership of the SAME itemId
- exactly one ok.txt target text in the four-group view
- unique same-row Item actions button by strict Y containment (fallback)
- Item actions button resolved inside the ok.txt row
- delete opens an environment confirmation before mutating
- single-identity delete confirmation names only the intended environment
- single-environment delete confirmation is enabled without selecting hidden rows
- deleted row gone from the list (bounded local disappear check)
- store: other workspace canonical snapshot identical (ids, itemIds, targets, names, descriptions, launch prefs)
- store: four-group workspace = before minus exactly the deleted membership, survivors field-identical
- store: shared catalog item survives with identical identity and target

## 19-create-form-optional-design.ps1 (227 lines, 30 named checks)
- palette remains a draft until explicit creation
- app-close guard shown for design-only create input (color only, no name)
- cancelled close keeps create screen and empty name
- name restored after the design-only guard cycle
- native picker opened from the create form
- cancel preserves create draft and saved store
- exactly one native picker opened for the create-form accept
- create-form picker revalidated before any drive
- exactly one unambiguous filename edit identity in the create picker
- exactly one unambiguous filename edit identity in the create picker
- create picker: native identity revalidated (full chain + unique fresh root) immediately before WM_SETTEXT
- create picker identity strategy attempts (always logged)
- create-form native picker accept drive path
- create native picker closed after the accept attempt
- no picker remains open or queued behind the create-accepted one (3s bounded poll)
- store.json unchanged by the create picker accept alone (strict raw before/after compare; persist happens only at the explicit Create)
- create image path readback succeeded after the accept (no fail-open empty)
- create image path filled by the ACCEPTED native picker (code-behind result, not typed)
- complete native acceptance gate before the Create (all pregates + exactly one attempted click + dialog gone + no queued picker + store unchanged + form path readback; transport recorded separately)
- after creating with a design the app returns to the main screen
- store: create-time color and picker-accepted image persisted on the new workspace
- create form name and description reset after creation
- create image path reset after creation
- create screen has no cancel button
- staged site row shown on the create screen
- staged item is not in the store before creation
- staged file row shown
- create screen picker lists environments
- store: staged items saved with the new environment
- home after creating with items

## 20-view-menu-captures.ps1 (28 lines, 5 named checks)
- view menu shows the four approved rows
- a category filter option is offered
- filtered counter is visible in the chips bar
- chosen category appears with a clear-filters action
- clearing filters hides the filter bar

## 21-global-environment-captures.ps1 (29 lines, 10 named checks)
- global environment page shows the three groups
- whitelist row shows the new entry
- overview shown after the home tab from the global environment
- home tab sits in the title bar
- no back-to-workspaces button remains on the overview
- settings screen shown
- settings has no back-to-workspaces button
- home tab closes settings
- overview shown after the home tab from settings
- FLOW-COMPLETE
