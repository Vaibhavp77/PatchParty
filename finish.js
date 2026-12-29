"use strict";

(() => {
  const api = window.PatchPartyApi;
  const requested = new URL(location.href).searchParams.get("round");
  const roundId = /^[a-f0-9-]{36}$/i.test(requested || "") ? requested : null;
  let endsAt;
  let busy = false;
  let published = false;
  const motionPreference = matchMedia("(prefers-reduced-motion: reduce)");
  const motionButton = document.querySelector("#finish-motion");
  const thoughts = [
    "My brain has submitted a leave request. Approval pending.",
    "Please do not refresh your confidence. It is running on chai.",
    "I came. I clicked. I confidently reconsidered everything.",
    "Brain status: connected to Wi-Fi, disconnected from responsibilities.",
    "No thoughts. Just vibes and a suspicious need for samosas.",
    "Overthinking has been uninstalled. A restart is NOT required.",
    "If waiting were a task sequence, this would be the chai step.",
    "Your last brain cell says: let's take this offline. Literally."
  ];
  let thoughtIndex = 0;
  function syncMotionPreference() {
    document.body.classList.toggle("finish-still", motionPreference.matches);
    motionButton.hidden = motionPreference.matches;
    motionButton.setAttribute("aria-pressed", String(motionPreference.matches));
    motionButton.textContent = motionPreference.matches ? "Resume the wiggles" : "Pause the wiggles";
  }
  syncMotionPreference();
  motionPreference.addEventListener("change", syncMotionPreference);
  motionButton.addEventListener("click", () => {
    const paused = document.body.classList.toggle("finish-still");
    motionButton.setAttribute("aria-pressed", String(paused));
    motionButton.textContent = paused ? "Resume the wiggles" : "Pause the wiggles";
  });
  document.querySelector("#finish-next-thought").addEventListener("click", () => {
    thoughtIndex = (thoughtIndex + 1) % thoughts.length;
    document.querySelector("#finish-banter").textContent = thoughts[thoughtIndex];
  });
  document.querySelector("#finish-encore").addEventListener("click", () => {
    if (!published) return;
    const still = motionPreference.matches || document.body.classList.contains("finish-still");
    if (!still) window.PatchPartyCelebrate?.();
    document.querySelector("#finish-encore-note").textContent = still
      ? "Celebration approved. Your screen stays chill."
      : "Confetti deployed. No restart required.";
  });

  function tick() {
    if (published || !endsAt) return;
    const seconds = api.remaining(endsAt);
    document.querySelector("#finish-countdown").textContent = api.clock(seconds);
    document.querySelector("#finish-time-fill").style.setProperty("--remaining", `${Math.min(100, seconds / 180 * 100)}%`);
    document.querySelector("#finish-clock-card").classList.toggle("is-urgent", seconds > 0 && seconds <= 30);
    document.querySelector("#finish-clock-caption").textContent = !seconds
      ? "Clock says zero. Waiting for the server's cue."
      : seconds <= 30 ? "Final countdown. Chai committee, assemble!" : "Time until the grand chai break";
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
      if (!motionPreference.matches && !document.body.classList.contains("finish-still")) window.PatchPartyCelebrate?.();
    } catch (error) {
      document.querySelector("#finish-error").textContent = `Can't confirm the shared timer yet: ${error.message}`;
    } finally { busy = false; }
  }
  refresh();
  setInterval(() => { if (!document.hidden) refresh(); }, 2000);
  setInterval(tick, 250);
  document.addEventListener("visibilitychange", () => { if (!document.hidden) refresh(); });
})();
