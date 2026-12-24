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

  function render() {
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
    $("#board-summary").textContent = `${board.rows.length} participants · 10 questions · 3 minutes · results published after ${new Date(board.endsAt).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })}`;
    $("#board-rows").innerHTML = board.rows.length ? board.rows.map((row) => `<tr><td><span class="rank-badge ${row.rank === 1 ? "first" : ""}">${row.rank}</span></td><th scope="row">${escape(row.name)}</th><td class="score-cell">${row.score} / ${row.total}</td><td>${row.answered} / 10</td><td><span class="finish-badge">${row.submitted ? "Submitted" : "Time expired"}</span></td></tr>`).join("") : `<tr><td colspan="5">No participants registered for this round.</td></tr>`;
    $("#board-status").textContent = "Scores are calculated on the server from answers saved before the deadline. Equal scores share a rank.";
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
    const mine = await api.rpc("quiz_my_result", { p_member_token: token });
    $("#my-review-items").innerHTML = mine.questions.map((q, index) => {
      const chosen = mine.answers[q.id];
      const correct = chosen === q.answer;
      return `<details class="review-item"><summary><span class="review-badge ${correct ? "" : "wrong"}" aria-label="${correct ? "Correct" : chosen === undefined ? "Unanswered" : "Incorrect"}">${correct ? "✓" : "·"}</span><span>${index + 1}. ${escape(q.prompt)}</span></summary><p>Your pick: ${chosen === undefined ? "Not answered" : escape(q.options[chosen])}</p><p class="correct-answer">Correct answer: ${escape(q.options[q.answer])}</p><p>${escape(q.explanation)}</p></details>`;
    }).join("");
    $("#my-review").hidden = false;
    reviewLoaded = true;
  }
  async function refresh() {
    if (busy) return;
    busy = true;
    try {
      board = await api.rpc("quiz_leaderboard", { p_round_id: roundId });
      render();
      await loadReview();
    } catch (error) {
      $("#board-status").textContent = `Leaderboard connection: ${error.message}`;
      if (!board) {
        $("#waiting-title").textContent = "The shared leaderboard needs a connection.";
        $("#waiting-message").textContent = api.configured() ? error.message : "The project owner must connect the free Supabase project first. No shared scores are being collected yet.";
        $("#board-countdown").textContent = "—";
      }
    } finally { busy = false; }
  }
  $("#download-board").addEventListener("click", () => {
    if (!board?.published) return;
    const cell = (value) => {
      let text = String(value);
      if (/^\s*[=+\-@]/.test(text)) text = "'" + text;
      return `"${text.replaceAll('"', '""')}"`;
    };
    const rows = [["Rank", "Display name", "Score", "Total", "Answered", "Status"], ...board.rows.map((row) => [row.rank, row.name, row.score, row.total, row.answered, row.submitted ? "Submitted" : "Time expired"])];
    const url = URL.createObjectURL(new Blob(["\ufeff" + rows.map((row) => row.map(cell).join(",")).join("\r\n")], { type: "text/csv;charset=utf-8" }));
    const link = document.createElement("a");
    link.href = url;
    link.download = `patch-party-leaderboard-${board.roundId.slice(0, 8)}.csv`;
    document.body.append(link);
    link.click();
    link.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  });
  refresh();
  setInterval(() => { if (!document.hidden && !board?.published) refresh(); }, 2000);
  setInterval(updateClock, 250);
})();
