"use strict";

(() => {
  const $ = (selector) => document.querySelector(selector);
  const api = window.PatchPartyApi;
  const escape = api.escape;
  const requested = new URL(location.href).searchParams.get("round");
  const roundId = /^[a-f0-9-]{36}$/i.test(requested || "") ? requested : null;
  let board;
  let busy = false;
  let reviewLoaded = false;
  let celebrated = false;
  let organizerToken = api.adminToken();
  let renderedResults = "";
  const medals = ["", "Gold", "Silver", "Bronze"];
  const motionPreference = matchMedia("(prefers-reduced-motion: reduce)");

  function duration(row) {
    const ms = Number.isFinite(row.elapsedMs) ? row.elapsedMs : Number.isFinite(row.seconds) ? row.seconds * 1000 : null;
    return ms === null ? "Not recorded" : `${(ms / 1000).toFixed(3).replace(/\.?0+$/, "")}s`;
  }
  function medalArt(rank) {
    return `<svg class="medal-emblem" viewBox="0 0 140 160" aria-hidden="true" focusable="false"><path class="medal-ribbon" d="M37 9h27l12 52-24 10ZM76 9h27L89 71l-25-10Z"/><circle class="medal-edge" cx="70" cy="94" r="51"/><circle class="medal-face" cx="70" cy="94" r="42"/><path class="medal-star" d="m70 59 9 19 21 3-15 15 3 21-18-10-18 10 3-21-15-15 21-3Z"/><text x="70" y="103" text-anchor="middle">${rank}</text></svg>`;
  }
  function filterResults() {
    const query = $("#board-search").value.trim().toLocaleLowerCase();
    const rows = [...$("#board-rows").rows].filter((row) => row.querySelector("th"));
    let visible = 0;
    rows.forEach((row) => {
      row.hidden = !row.querySelector("th").textContent.toLocaleLowerCase().includes(query);
      if (!row.hidden) visible++;
    });
    $("#board-filter-count").textContent = `Showing ${visible} of ${rows.length} teammates`;
    $("#board-search-empty").hidden = !rows.length || visible > 0;
  }
  $("#board-search").addEventListener("input", filterResults);
  $("#board-density").addEventListener("click", () => {
    const compact = $("#board-table-wrap").classList.toggle("is-compact");
    $("#board-density").setAttribute("aria-pressed", String(compact));
    $("#board-density").textContent = compact ? "Roomy rows" : "Compact rows";
  });
  function renderResults() {
    const signature = JSON.stringify({ roundId: board.roundId, rows: board.rows });
    if (signature === renderedResults) return;
    renderedResults = signature;
    const winners = [1, 2, 3].map((rank) => {
      const people = board.rows.filter((row) => row.rank === rank);
      if (!people.length) return "";
      const medal = medals[rank];
      return `<article class="winner-card medal-${medal.toLowerCase()}" aria-label="${people.length > 1 ? "Shared " : ""}${medal} medal">${medalArt(rank)}<span class="medal-label">${people.length > 1 ? "Shared " : ""}${medal}</span><ul class="winner-people">${people.map((row) => `<li><strong>${escape(row.name)}</strong><span>${row.score}/${row.total} <b aria-hidden="true">&middot;</b> ${duration(row)}</span></li>`).join("")}</ul><p class="winner-cheer">${["", "Main character energy.", "Quick clicks. Big respect.", "Podium secured. Chai earned."][rank]}</p></article>`;
    }).join("");
    $("#winner-podium").innerHTML = winners;
    $("#board-winners").hidden = !winners;
    $("#board-rows").innerHTML = board.rows.length ? board.rows.map((row) => `<tr><td><span class="rank-badge ${medals[row.rank] ? `medal-${medals[row.rank].toLowerCase()}` : ""}"${medals[row.rank] ? ` aria-label="${medals[row.rank]} medal, rank ${row.rank}"` : ""}>${row.rank}</span></td><th scope="row">${escape(row.name)}</th><td class="score-cell">${row.score} / ${row.total}</td><td class="time-cell">${duration(row)}</td><td>${row.answered} / 10</td><td><span class="finish-badge">${row.submitted ? "Submitted" : "Time expired"}</span></td></tr>`).join("") : `<tr><td colspan="6">No participants registered for this round.</td></tr>`;
    filterResults();
  }
  function syncMotionPreference() {
    $("#medal-motion").hidden = motionPreference.matches;
  }
  syncMotionPreference();
  motionPreference.addEventListener("change", syncMotionPreference);
  $("#medal-motion").addEventListener("click", () => {
    const paused = $("#board-winners").classList.toggle("medals-still");
    $("#medal-motion").setAttribute("aria-pressed", String(paused));
    $("#medal-motion").textContent = paused ? "Resume medal glow" : "Pause medal glow";
  });

  function lock(message = "") {
    board = null;
    reviewLoaded = false;
    $("#board-access").hidden = false;
    $("#board-waiting").hidden = true;
    $("#board-published").hidden = true;
    $("#board-logout").hidden = true;
    $("#board-rows").replaceChildren();
    $("#winner-podium").replaceChildren();
    $("#board-winners").hidden = true;
    renderedResults = "";
    $("#board-summary").textContent = "";
    $("#board-search").value = "";
    $("#board-filter-count").textContent = "";
    $("#board-search-empty").hidden = true;
    $("#my-review").hidden = true;
    $("#my-review-items").replaceChildren();
    $("#board-login-error").textContent = message;
    $("#board-status").textContent = "Organizer authentication is required to view or download team results.";
  }

  function render() {
    $("#board-access").hidden = true;
    $("#board-logout").hidden = false;
    if (!board?.published) {
      $("#board-waiting").hidden = false;
      $("#board-published").hidden = true;
      $("#waiting-title").textContent = !board?.roundId ? "No round available" : !board.endsAt ? "Waiting for the round to start" : "Results will be available after the deadline";
      $("#waiting-message").textContent = !board?.roundId ? "Your organizer will open a lobby soon." : !board.endsAt ? `${board.joined} participants registered. The organizer hasn't started the shared clock yet.` : `${board.joined} participants in this round. Scores stay hidden until the shared timer ends.`;
      updateClock();
      return;
    }
    $("#board-waiting").hidden = true;
    $("#board-published").hidden = false;
    $("#board-summary").textContent = `${board.rows.length} participants · 10 questions${board.questionSeconds ? ` · ${board.questionSeconds}s per question` : ""} · results published after ${new Date(board.endsAt).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })}`;
    renderResults();
    $("#board-status").textContent = "Server-verified scores, then fastest server-measured time from the shared start. Exact score-and-time ties share a rank and medal.";
    if (!celebrated && board.rows.length) {
      celebrated = true;
      window.PatchPartyCelebrate?.();
    }
  }
  function updateClock() {
    $("#board-countdown").textContent = board?.endsAt ? api.clock(api.remaining(board.endsAt)) : "Soon";
  }
  async function loadReview() {
    if (reviewLoaded || !board?.published) return;
    const token = api.memberToken(board.roundId);
    if (!token) return;
    const admin = organizerToken;
    const mine = await api.rpc("quiz_my_result", { p_member_token: token });
    if (!board?.published || admin !== organizerToken) return;
    $("#my-review-items").innerHTML = mine.questions.map((q, index) => {
      const chosen = mine.answers[q.id];
      const correct = chosen === q.answer;
      return `<details class="review-item"><summary><span class="review-badge ${correct ? "" : "wrong"}" aria-label="${correct ? "Correct" : chosen === undefined ? "Unanswered" : "Incorrect"}">${correct ? "✓" : "·"}</span><span>${index + 1}. ${escape(q.prompt)}</span></summary><p>Your pick: ${chosen === undefined ? "Not answered" : escape(q.options[chosen])}</p><p class="correct-answer">Correct answer: ${escape(q.options[q.answer])}</p><p>${escape(q.explanation)}</p></details>`;
    }).join("");
    $("#my-review").hidden = false;
    reviewLoaded = true;
  }
  async function refresh() {
    if (busy || !organizerToken) return;
    busy = true;
    const admin = organizerToken;
    try {
      const result = await api.rpc("quiz_leaderboard", { p_round_id: roundId, p_admin_token: admin });
      if (admin !== organizerToken) return;
      board = result;
      render();
      await loadReview();
    } catch (error) {
      if (admin !== organizerToken) return;
      if (/session expired/i.test(error.message)) { organizerToken = null; api.storeAdmin(null); }
      lock(error.message);
    } finally { busy = false; }
  }
  $("#download-board").addEventListener("click", () => {
    if (!board?.published || !organizerToken) return;
    const cell = (value) => {
      let text = String(value);
      if (/^\s*[=+\-@]/.test(text)) text = "'" + text;
      return `"${text.replaceAll('"', '""')}"`;
    };
    const rows = [["Rank", "Medal", "Display name", "Score", "Total", "Time taken", "Answered", "Status"], ...board.rows.map((row) => [row.rank, medals[row.rank] || "", row.name, row.score, row.total, duration(row), row.answered, row.submitted ? "Submitted" : "Time expired"])];
    const url = URL.createObjectURL(new Blob(["\ufeff" + rows.map((row) => row.map(cell).join(",")).join("\r\n")], { type: "text/csv;charset=utf-8" }));
    const link = document.createElement("a");
    link.href = url;
    link.download = `patch-party-leaderboard-${board.roundId.slice(0, 8)}.csv`;
    document.body.append(link);
    link.click();
    link.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  });
  $("#board-login-form").addEventListener("submit", async (event) => {
    event.preventDefault();
    event.submitter.disabled = true;
    $("#board-login-error").textContent = "";
    try {
      const result = await api.rpc("quiz_admin_login", { p_password: $("#board-password").value });
      organizerToken = result.token;
      api.storeAdmin(organizerToken);
      await refresh();
    } catch (error) { lock(error.message); }
    finally { $("#board-password").value = ""; event.submitter.disabled = false; }
  });
  $("#board-logout").addEventListener("click", async () => {
    const admin = organizerToken;
    organizerToken = null;
    api.storeAdmin(null);
    lock();
    try { await api.rpc("quiz_admin_logout", { p_admin_token: admin }); }
    catch (error) { $("#board-login-error").textContent = `Signed out in this tab. ${error.message}`; }
  });
  if (organizerToken) refresh(); else lock();
  setInterval(() => { if (!document.hidden) refresh(); }, 2000);
  setInterval(updateClock, 250);
  document.addEventListener("visibilitychange", () => { if (!document.hidden) refresh(); });
})();
