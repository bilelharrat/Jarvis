// The engine's cards as native sheets on Ask Eden's window (Steer my Mac's start and per-app
// cards, a browser task's, the send card…). Before this, Ask Eden only counted them on the Dock:
// nothing in the app could answer them. They're answered here, in the app's main process, never
// in the askeden.com page, so the website can't say yes to its own requests.
//
// - One sheet at a time, in the order the cards came; a card answered elsewhere (the iPhone, the
//   J.A.R.V.I.S. app) or timed out takes its sheet down.
// - Return answers no: the "no" choice is the default button, so a keystroke meant for another
//   app (Steer my Mac types) can never say yes. The person clicks the yes.
// - When Ask Eden wasn't in front before the sheet came up, it steps back after the answer, so the
//   app the task works in is in front again.
// - Only while Ask Eden runs its own engine (enabled()): a shared one belongs to the J.A.R.V.I.S.
//   app, whose window shows the same cards.

const NO = /^(deny|no|cancel|decline|dont|don't|not_now|later)$/i;

function createApprovalSheets({ dialog, window: getWin, show, hide, focused, send, enabled = () => true, log = () => {} }) {
  const queue = []; // cards waiting for their sheet, oldest first
  const known = new Set(); // every card id seen (shown, waiting or gone), so a repeat isn't shown twice
  let current = null; // { card, abort }

  const valid = (c) => c && typeof c.id === 'string' && c.id && typeof c.question === 'string' && Array.isArray(c.choices) && c.choices.length > 0
    && c.choices.every((x) => x && typeof x.id === 'string' && typeof x.label === 'string');

  function noIndex(choices) {
    const i = choices.findIndex((c) => NO.test(c.id));
    return i >= 0 ? i : choices.length - 1;
  }

  async function next() {
    if (current || !queue.length) return;
    const card = queue.shift();
    const abort = new AbortController();
    current = { card, abort };
    const wasFront = focused();
    try {
      const parent = show();
      const choices = card.choices.slice(0, 6);
      const no = noIndex(choices);
      const { response } = await dialog.showMessageBox(parent, {
        type: 'question',
        message: String(card.question).slice(0, 300),
        detail: String(card.detail || '').slice(0, 2000),
        buttons: choices.map((c) => String(c.label).slice(0, 60)),
        defaultId: no,
        cancelId: no,
        noLink: true,
        signal: abort.signal,
      });
      if (!abort.signal.aborted && choices[response]) {
        await send({ type: 'approve', id: card.id, choice: choices[response].id });
        if (!wasFront) hide();
      }
    } catch (e) {
      log(`approval sheet: ${e && e.message}`);
    } finally {
      current = null;
      next();
    }
  }

  return {
    /** A card came up (the engine's "approval" event). */
    add(card) {
      if (!enabled() || !valid(card) || known.has(card.id)) return false;
      known.add(card.id);
      if (known.size > 500) known.delete(known.values().next().value);
      queue.push(card);
      next();
      return true;
    },
    /** A card was answered or ran out (the engine's "approval_resolved"). */
    gone(id) {
      const i = queue.findIndex((c) => c.id === id);
      if (i >= 0) queue.splice(i, 1);
      if (current && current.card.id === id) current.abort.abort();
    },
    /** The engine's whole list (its state message): new ones shown, missing ones taken down. */
    sync(list) {
      if (!Array.isArray(list)) return;
      const ids = new Set(list.filter(valid).map((c) => c.id));
      for (const c of [...queue]) if (!ids.has(c.id)) this.gone(c.id);
      if (current && !ids.has(current.card.id)) this.gone(current.card.id);
      for (const c of list) this.add(c);
    },
    /** The engine went away: every sheet comes down (its cards went with it). */
    reset() {
      queue.length = 0;
      if (current) current.abort.abort();
    },
    get showing() { return current ? current.card.id : ''; },
    get waiting() { return queue.map((c) => c.id); },
  };
}

module.exports = { createApprovalSheets };
