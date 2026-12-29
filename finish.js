"use strict";

(() => {
  const api = window.PatchPartyApi;
  const requested = new URL(location.href).searchParams.get("round");
  const roundId = /^[a-f0-9-]{36}$/i.test(requested || "") ? requested : null;
  let endsAt;
  let busy = false;
  let published = false;

  function tick() {
    if (published || !endsAt) return;
    const seconds = api.remaining(endsAt);
    document.querySelector("#finish-countdown").textContent = api.clock(seconds);
    if (!seconds) document.querySelector("#finish-note").textContent = "Time's up. Checking the shared finish line…";
  }
  async function refresh() {
    if (busy || published) return;
    busy = true;
    try {
      if (!roundId) throw new Error("Open this page from your quiz round to see its countdown.");
      const board = await api.rpc("quiz_round_status", { p_round_id: roundId });
      if (!board.roundId) throw new Error("This round could not be found.");
      endsAt = board.endsAt;
      document.querySelector("#finish-error").textContent = "";
      if (!board.published) {
        if (!endsAt) document.querySelector("#finish-note").textContent = "The organizer hasn't started this round yet.";
        tick();
        return;
      }
      published = true;
      document.querySelector("#finish-waiting").hidden = true;
      document.querySelector("#finish-thanks").hidden = false;
      const image = document.querySelector("#thank-you-image");
      image.src = image.dataset.src;
      const token = api.adminToken();
      if (token) {
        try {
          await api.rpc("quiz_admin_status", { p_admin_token: token });
          const link = document.querySelector("#finish-leaderboard");
          link.href = `./leaderboard.html?round=${encodeURIComponent(board.roundId)}`;
          link.hidden = false;
        } catch { /* Participants do not have organizer access. */ }
      }
      document.querySelector("#finish-title").focus();
      window.PatchPartyCelebrate?.();
    } catch (error) {
      document.querySelector("#finish-error").textContent = `Can't confirm the shared timer yet: ${error.message}`;
    } finally { busy = false; }
  }
  refresh();
  setInterval(() => { if (!document.hidden) refresh(); }, 2000);
  setInterval(tick, 250);
  document.addEventListener("visibilitychange", () => { if (!document.hidden) refresh(); });
})();
