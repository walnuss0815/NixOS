# Check: web UI

With a running application, look at real screens through an `expert-...` session (`bash <skill-dir>/scripts/browser.sh --help`) and open every screenshot you cite. Use the code to find states you can't reach, not as a replacement for looking.

Go through your use cases first, then these points on the screens you passed:

**Finding the way**
- Labels use the audience's words, and one word per thing everywhere. Compare them with how the README or the customer would say it.
- The next action is visible without hovering, and icons without text are really universal.
- The current place is visible. Back, reload, a copied link and a second tab lead where one expects.

**Doing things**
- Every action shows what changed, at the place where the user looks, also with a filter active or when the new item lands on another page.
- Slow actions (over 1 s, see `events.jsonl`) show progress and can't be sent twice.
- Destructive actions name the object and the consequence, or offer undo. Harmless ones don't ask. Dangerous and everyday actions aren't neighbours of the same look.

**Forms**
- Labels stay visible while typing, format rules are known before sending, only needed fields are asked.
- Send empty, wrong and very long input: the message stands at the field, says what is wrong and how to fix it, and everything typed is still there. Also after Back.

**Finding things**
- Search with part of a name, other case, a typo and surrounding spaces. "Nothing found" says so and offers a way out.
- Empty, loading, failed and filtered-to-nothing look different. The first start without data explains what to do.
- Imagine the list with 500 entries: sorting, paging, bulk actions.

**Access**
- One main use case by keyboard only: focus visible, order sensible, dialogs close with Escape and return focus.
- `size 320x640` and `size 1280x800`, `scheme dark` if supported: nothing cut off, covered or only reachable by scrolling sideways.
- `axe` on each main screen. Report only what hinders someone in a use case, and sum up the rest in one finding. Axe finds a part of all barriers, so never write "accessible" or "WCAG compliant".
- Targets at least 24 × 24 px or well spaced.
