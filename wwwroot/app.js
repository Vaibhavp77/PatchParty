"use strict";

const $ = (selector) => document.querySelector(selector);
const escapeHtml = (value) => String(value).replace(/[&<>"']/g, (char) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[char]));
let round;
let invite = sessionStorage.getItem("patchparty-invite") || "";
let member;
let quiz;
let admin;
let timer;
let toastTimer;
let submitting = false;
let refreshing = false;
let activeTab = "roster";
const draftKey = "patchparty-draft";

async function api(path, body) {
  const response = await fetch(path, {
    method: body === undefined ? "GET" : "POST",
    headers: body === undefined ? {} : { "Content-Type": "application/json", "X-PatchParty": "1" },
    body: body === undefined ? undefined : JSON.stringify(body),
    credentials: "same-origin",
    cache: "no-store"
  });
  let data;
  try { data = await response.json(); } catch { data = {}; }
  if (!response.ok) {
    const error = new Error(data.error || (response.status === 401 ? "Please sign in again." : response.status === 429 ? "A few too many attempts. Try again in a minute." : "We couldn't reach the party. Please try again."));
    error.status = response.status;
    throw error;
  }
  return data;
}

function toast(message) {
  const box = $("#toast");
  const dialogs = [...document.querySelectorAll("dialog[open]")];
  (dialogs.at(-1) || document.body).append(box);
  box.textContent = message;
  box.classList.add("visible");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => box.classList.remove("visible"), 6000);
}

function dateLabel(value, options = { month: "short", day: "numeric" }) {
  return new Date(`${value}T12:00:00`).toLocaleDateString(undefined, options);
}

function paintRound() {
  $("#submitted-count").textContent = round.submitted;
  $(".crew-count>span:not(.crew-caption)").textContent = `/ ${round.totalMembers}`;
  $("#crew-progress").setAttribute("aria-valuenow", round.submitted);
  $("#crew-progress").setAttribute("aria-valuemax", round.totalMembers);
  $("#crew-fill").style.width = `${round.submitted / round.totalMembers * 100}%`;
  $("#crew-message").textContent = round.submitted === round.totalMembers
    ? "Full crew, full hearts. Your team report is ready!"
    : round.submitted === 0 ? "Be the first to bring a little Friday energy." : `${round.totalMembers - round.submitted} more brain breaks to complete the crew.`;
  $("#edition").textContent = `WEEK OF ${dateLabel(round.week).toUpperCase()}`;
  $("#next-day").textContent = Number(round.nextFriday.slice(-2));
  $("#next-date").textContent = dateLabel(round.nextFriday);
  $("#schedule-note").textContent = `Same link. New questions. ${round.timezone.replaceAll("_", " ")}.`;
}

async function loadRound() {
  const incoming = await api("/api/round");
  const changed = round && incoming.id !== round.id;
  round = incoming;
  paintRound();
  if (changed) {
    sessionStorage.removeItem(draftKey);
    member = undefined;
    if (quiz && !quiz.practice) {
      $("#quiz-dialog").close();
      clearInterval(timer);
      quiz = undefined;
    }
    toast("Fresh questions just landed for everyone! The previous round is archived; start again to play this one.");
  }
  return changed;
}

function closeDialog(id) {
  const dialog = $(`#${id}`);
  if (dialog.contains($("#toast"))) document.body.append($("#toast"));
  dialog.close();
}

document.querySelectorAll("[data-close]").forEach((button) => {
  button.addEventListener("click", () => closeDialog(button.dataset.close));
});

$("#join-open").addEventListener("click", async () => {
  if (!round) {
    try { await loadRound(); } catch (error) { toast(error.message); return; }
  }
  $("#join-error").textContent = "";
  if (invite) {
    try { await join(invite); return; } catch (error) { $("#join-error").textContent = error.message; }
  }
  $("#invite-code").value = invite;
  $("#join-dialog").showModal();
});

function cleanInvite(value) {
  const trimmed = value.trim();
  if (!trimmed.includes("#")) return trimmed;
  return new URLSearchParams(trimmed.split("#")[1]).get("invite") || trimmed;
}

async function join(code) {
  await loadRound();
  const joined = await api("/api/join", { code: cleanInvite(code) });
  if (joined.roundId !== round.id) await loadRound();
  invite = cleanInvite(code);
  member = joined;
  sessionStorage.setItem("patchparty-invite", invite);
  if ($("#join-dialog").open) closeDialog("join-dialog");
  if (joined.result) {
    quiz = { practice: false, questions: round.questions, roundId: joined.roundId };
    openQuizDialog();
    showResults(joined.result);
  } else {
    startQuiz(round.questions, false, joined.roundId);
  }
}

$("#join-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const button = event.submitter;
  button.disabled = true;
  $("#join-error").textContent = "";
  try { await join($("#invite-code").value); } catch (error) { $("#join-error").textContent = error.message; }
  finally { button.disabled = false; }
});

$("#practice-open").addEventListener("click", async (event) => {
  const button = event.currentTarget;
  button.disabled = true;
  try {
    const practice = await api("/api/practice");
    startQuiz(practice.questions, true, "practice");
  } catch (error) { toast(error.message); }
  finally { button.disabled = false; }
});

function startQuiz(questions, practice, roundId) {
  quiz = { questions, practice, roundId, answers: {}, index: 0, startedAt: Date.now() };
  if (!practice) {
    try {
      const saved = JSON.parse(sessionStorage.getItem(draftKey) || "null");
      if (saved && saved.roundId === roundId && saved.invite === invite) {
        quiz.answers = saved.answers;
        quiz.index = Math.min(Math.max(saved.index, 0), questions.length - 1);
        quiz.startedAt = saved.startedAt;
      }
    } catch { sessionStorage.removeItem(draftKey); }
  }
  $("#quiz-play").hidden = false;
  $("#quiz-results").hidden = true;
  $("#quiz-mode").textContent = practice ? "PRACTICE · NOT RECORDED" : `HEY, ${member.name.toUpperCase()}`;
  openQuizDialog();
  renderQuestion();
  clearInterval(timer);
  updateTimer();
  timer = setInterval(updateTimer, 1000);
}

function openQuizDialog() {
  if (!$("#quiz-dialog").open) $("#quiz-dialog").showModal();
}

function saveDraft() {
  if (!quiz.practice) sessionStorage.setItem(draftKey, JSON.stringify({
    roundId: quiz.roundId, invite, answers: quiz.answers, index: quiz.index, startedAt: quiz.startedAt
  }));
}

function updateTimer() {
  if (!quiz?.startedAt) return;
  const elapsed = Math.floor((Date.now() - quiz.startedAt) / 1000);
  $("#quiz-timer").textContent = `${Math.floor(elapsed / 60)}:${String(elapsed % 60).padStart(2, "0")}`;
  $("#quiz-help").textContent = elapsed >= 180 ? "Past three minutes? Still welcome. This is a brain break, not a race." : "Your best guess is welcome here.";
}

function renderQuestion() {
  const question = quiz.questions[quiz.index];
  $("#quiz-question-number").textContent = `QUESTION ${String(quiz.index + 1).padStart(2, "0")} / ${quiz.questions.length}`;
  $("#question-category").textContent = question.category;
  $("#quiz-title").textContent = question.prompt;
  $("#quiz-error").textContent = "";
  $("#question-dots").innerHTML = quiz.questions.map((q, index) =>
    `<button class="question-dot ${quiz.answers[q.id] !== undefined ? "answered" : ""} ${quiz.index === index ? "active" : ""}" data-index="${index}" aria-label="Question ${index + 1}${quiz.answers[q.id] !== undefined ? ", answered" : ""}" ${quiz.index === index ? 'aria-current="step"' : ""}></button>`).join("");
  $("#answer-options").innerHTML = `<legend class="sr-only">Choose one answer</legend>` + question.options.map((option, index) =>
    `<label class="answer-option"><input type="radio" name="answer" value="${index}" ${quiz.answers[question.id] === index ? "checked" : ""}><span class="answer-letter" aria-hidden="true">${"ABCD"[index]}</span><span>${escapeHtml(option)}</span><span class="check" aria-hidden="true">✓</span></label>`).join("");
  $("#quiz-back").disabled = quiz.index === 0;
  $("#quiz-next").disabled = false;
  $("#quiz-next").textContent = quiz.index === quiz.questions.length - 1 ? "Submit my answers ✓" : "Next question →";
  $("#answers-count").textContent = `${Object.keys(quiz.answers).length} of ${quiz.questions.length} answered`;
  saveDraft();
}

$("#answer-options").addEventListener("change", (event) => {
  if (submitting || event.target.name !== "answer") return;
  quiz.answers[quiz.questions[quiz.index].id] = Number(event.target.value);
  $("#answers-count").textContent = `${Object.keys(quiz.answers).length} of ${quiz.questions.length} answered`;
  const dots = $("#question-dots").children;
  dots[quiz.index].classList.add("answered");
  dots[quiz.index].setAttribute("aria-label", `Question ${quiz.index + 1}, answered`);
  $("#quiz-error").textContent = "";
  saveDraft();
});

$("#question-dots").addEventListener("click", (event) => {
  const button = event.target.closest("[data-index]");
  if (!button || submitting) return;
  quiz.index = Number(button.dataset.index);
  renderQuestion();
});
$("#quiz-back").addEventListener("click", () => {
  if (submitting) return;
  quiz.index = Math.max(0, quiz.index - 1);
  renderQuestion();
});

$("#quiz-next").addEventListener("click", async () => {
  if (submitting) return;
  if (quiz.answers[quiz.questions[quiz.index].id] === undefined) {
    $("#quiz-error").textContent = "Pick your best guess first. You've got this.";
    return;
  }
  if (quiz.index < quiz.questions.length - 1) {
    quiz.index++;
    renderQuestion();
    return;
  }
  const unanswered = quiz.questions.findIndex((q) => quiz.answers[q.id] === undefined);
  if (unanswered !== -1) {
    quiz.index = unanswered;
    renderQuestion();
    $("#quiz-error").textContent = "This tiny challenge still needs an answer.";
    return;
  }
  submitting = true;
  const submittedQuiz = quiz;
  $("#quiz-next").disabled = true;
  $("#quiz-next").textContent = "Sending good vibes…";
  $("#answer-options").disabled = true;
  try {
    const result = await api(quiz.practice ? "/api/practice" : "/api/submit", quiz.practice
      ? { answers: quiz.answers }
      : { code: invite, roundId: quiz.roundId, answers: quiz.answers, elapsedSeconds: Math.floor((Date.now() - quiz.startedAt) / 1000) });
    if (quiz === submittedQuiz) {
      if (!quiz.practice) sessionStorage.removeItem(draftKey);
      showResults(result);
      await loadRound();
    }
  } catch (error) {
    $("#quiz-error").textContent = error.message;
    if (error.status === 409) await loadRound().catch(() => {});
  } finally {
    submitting = false;
    $("#answer-options").disabled = false;
    $("#quiz-next").disabled = false;
    $("#quiz-next").textContent = "Submit my answers ✓";
  }
});

function showResults(result) {
  clearInterval(timer);
  $("#quiz-play").hidden = true;
  $("#quiz-results").hidden = false;
  $("#quiz-mode").textContent = quiz.practice ? "PRACTICE · NOT RECORDED" : "SIDE QUEST COMPLETE";
  const title = result.score >= 8 ? "Certified patch pal." : result.score >= 5 ? "Good vibes, growing skills." : "Curiosity looks good on you.";
  $("#quiz-results").innerHTML = `<div class="result-hero"><span class="result-star" aria-hidden="true">✦</span><span class="result-score">${result.score}<small> / ${result.total}</small></span><h2>${title}</h2><p>No production servers were rebooted in the making of this score.</p><p class="result-status">${quiz.practice ? "Practice complete. These answers were not recorded or sent to your manager." : "Answers saved! Your manager can view them now. The team email is triggered when all 27 finish."}</p></div><div class="review-heading"><strong>A little wisdom to take with you</strong><span>Tap a question to explore</span></div>${result.review.map((item, index) =>
    `<details class="review-item"><summary><span class="review-badge ${item.selected === item.correct ? "" : "wrong"}" aria-label="${item.selected === item.correct ? "Correct" : "Incorrect"}">${item.selected === item.correct ? "✓" : "·"}</span><span>${index + 1}. ${escapeHtml(item.prompt)}</span></summary><p>Your pick: ${escapeHtml(item.options[item.selected])}</p>${item.selected !== item.correct ? `<p class="correct-answer">Correct answer: ${escapeHtml(item.options[item.correct])}</p>` : ""}<p>${escapeHtml(item.explanation)}</p></details>`).join("")}<div class="results-footer"><button class="button button-purple" id="results-done">Back to Friday →</button></div>`;
  $("#results-done").addEventListener("click", () => closeDialog("quiz-dialog"));
  $("#quiz-dialog").scrollTop = 0;
}

function canCloseQuiz() {
  return !submitting && (!quiz?.answers || $("#quiz-play").hidden || confirm(quiz.practice
    ? "Leave this practice round? Practice answers won't be saved."
    : "Take a breather? Your answers will stay in this browser tab for this round. They aren't submitted yet."));
}

$("#quiz-close").addEventListener("click", () => {
  if (canCloseQuiz()) { clearInterval(timer); closeDialog("quiz-dialog"); }
});
$("#quiz-dialog").addEventListener("cancel", (event) => {
  if (!canCloseQuiz()) event.preventDefault(); else clearInterval(timer);
});

$("#organizer-open").addEventListener("click", async () => {
  try { await openAdmin(); }
  catch (error) {
    if (error.status === 401) {
      $("#login-error").textContent = "";
      $("#login-dialog").showModal();
    } else toast(error.message);
  }
});
$("#login-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  event.submitter.disabled = true;
  $("#login-error").textContent = "";
  try {
    await api("/api/login", { password: $("#organizer-password").value });
    $("#organizer-password").value = "";
    closeDialog("login-dialog");
    await openAdmin();
  } catch (error) {
    if (!$("#login-dialog").open) $("#login-dialog").showModal();
    $("#login-error").textContent = error.message;
  } finally { event.submitter.disabled = false; }
});

async function openAdmin() {
  admin = await api("/api/admin");
  round = admin.round;
  paintRound();
  renderAdmin();
  if (!$("#admin-dialog").open) $("#admin-dialog").showModal();
}

function renderAdmin() {
  $("#admin-summary").textContent = `${admin.round.submitted} of 27 submitted · Week of ${dateLabel(admin.round.week)}`;
  $("#bank-size").textContent = `${admin.bankSize} questions in the rotation · Fridays, ${round.timezone.replaceAll("_", " ")}`;
  $("#roster-list").innerHTML = admin.roster.map((person, index) =>
    `<div class="roster-row"><span class="roster-number">${String(index + 1).padStart(2, "0")}</span><input aria-label="Name for teammate ${index + 1}" maxlength="70" data-member-id="${escapeHtml(person.id)}" value="${escapeHtml(person.name)}"><span class="roster-status ${person.submitted ? "done" : ""}">${person.submitted ? "✓ done" : "waiting"}</span><button class="copy-button" data-copy-id="${escapeHtml(person.id)}" aria-label="Copy private invite for ${escapeHtml(person.name)}">Copy invite</button></div>`).join("");
  $("#mail-status").innerHTML = admin.mailConfigured
    ? `<strong>Email reporting is configured.</strong><br>Completed-round reports go to ${escapeHtml(admin.managerEmail)}. Delivery status appears below.`
    : `<strong>Email setup needed.</strong><br>Reports are saved here and available as CSV. To send them automatically after all 27 submit, your host must configure the SMTP server, sender, and manager email.`;
  const current = admin.rounds[0];
  if (admin.mailConfigured && current.submitted === current.totalMembers && !current.emailSentAt)
    $("#mail-status").innerHTML += `<br><button class="button button-outline button-small" id="retry-email">Retry report email</button>`;
  $("#round-history").innerHTML = admin.rounds.map((item, index) =>
    `<article class="round-report"><header><div><h3>${index === 0 ? "Current round" : "Archived round"} · ${escapeHtml(dateLabel(item.week))}</h3><p>${item.submitted} / ${item.totalMembers} submitted · Created ${escapeHtml(new Date(item.createdAt).toLocaleString())}</p></div><a class="button button-outline button-small" href="/api/admin/report/${encodeURIComponent(item.id)}" download>↓ Download answers CSV</a></header><span class="report-status">${escapeHtml(item.emailStatus)}</span>${item.submissions.length
      ? `<table class="results-table"><thead><tr><th scope="col">Teammate</th><th scope="col">Score</th><th scope="col">Time</th><th scope="col">Submitted</th></tr></thead><tbody>${item.submissions.map((submission) => `<tr><td>${escapeHtml(submission.name)}</td><td>${submission.score} / ${submission.total}</td><td>${Math.floor(submission.elapsedSeconds / 60)}:${String(submission.elapsedSeconds % 60).padStart(2, "0")}</td><td>${escapeHtml(new Date(submission.submittedAt).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }))}</td></tr>`).join("")}</tbody></table>`
      : `<div class="empty-results">The crew hasn't submitted this round yet. Share those invites!</div>`}</article>`).join("");
  $("#retry-email")?.addEventListener("click", async () => {
    try { await api("/api/admin/email", {}); await openAdmin(); toast("Report queued. The server will attempt delivery within 30 seconds."); }
    catch (error) { toast(error.message); }
  });
  setTab(activeTab);
}

function setTab(tab) {
  activeTab = tab;
  for (const name of ["roster", "reports"]) {
    const selected = name === tab;
    $(`#${name}-tab`).setAttribute("aria-selected", selected);
    $(`#${name}-tab`).tabIndex = selected ? 0 : -1;
    $(`#${name}-panel`).hidden = !selected;
  }
}
["roster", "reports"].forEach((tab) => {
  $(`#${tab}-tab`).addEventListener("click", () => setTab(tab));
  $(`#${tab}-tab`).addEventListener("keydown", (event) => {
    if (!["ArrowLeft", "ArrowRight", "Home", "End"].includes(event.key)) return;
    event.preventDefault();
    const next = event.key === "Home" ? "roster" : event.key === "End" ? "reports" : tab === "roster" ? "reports" : "roster";
    setTab(next);
    $(`#${next}-tab`).focus();
  });
});

$("#roster-list").addEventListener("click", async (event) => {
  const button = event.target.closest("[data-copy-id]");
  if (!button) return;
  const person = admin.roster.find((item) => item.id === button.dataset.copyId);
  const url = `${location.origin}${location.pathname}#invite=${encodeURIComponent(person.code)}`;
  try {
    await navigator.clipboard.writeText(url);
    toast(`Private invite copied for ${person.name}. Share it only with them.`);
  } catch {
    const field = document.createElement("textarea");
    field.value = url;
    $("#admin-dialog").append(field);
    field.select();
    const copied = document.execCommand("copy");
    field.remove();
    if (copied) toast(`Private invite copied for ${person.name}.`);
    else toast(`Copy manually: ${url}`);
  }
});
$("#save-roster").addEventListener("click", async (event) => {
  const button = event.currentTarget;
  button.disabled = true;
  const members = [...$("#roster-list").querySelectorAll("[data-member-id]")].map((input) => ({ id: input.dataset.memberId, name: input.value }));
  try {
    const result = await api("/api/admin/roster", { members });
    await openAdmin();
    toast(result.appliesNextRound ? "Names saved for the next round. This round keeps its original roster." : "Crew names saved. You're ready to share invites.");
  } catch (error) { toast(error.message); }
  finally { button.disabled = false; }
});
$("#refresh-round").addEventListener("click", () => {
  $("#refresh-error").textContent = "";
  $("#confirm-dialog").showModal();
});
$("#confirm-refresh").addEventListener("click", async (event) => {
  const button = event.currentTarget;
  button.disabled = true;
  refreshing = true;
  try {
    await api("/api/admin/refresh", { roundId: admin.round.id });
    await loadRound();
    closeDialog("confirm-dialog");
    await openAdmin();
    toast("Fresh round deployed! All 10 questions are new for everyone. Previous answers are archived.");
  } catch (error) { $("#refresh-error").textContent = error.message; }
  finally { button.disabled = false; refreshing = false; }
});
$("#logout").addEventListener("click", async () => {
  try {
    await api("/api/logout", {});
    closeDialog("admin-dialog");
    admin = undefined;
    toast("Signed out. Your organizer cape is safely stored.");
  } catch (error) { toast(error.message); }
});

async function boot() {
  try {
    await loadRound();
    const fragment = new URLSearchParams(location.hash.slice(1));
    if (fragment.has("invite")) {
      const code = fragment.get("invite");
      history.replaceState(null, "", location.pathname + location.search);
      try { await join(code); }
      catch (error) {
        $("#join-error").textContent = error.message;
        $("#join-dialog").showModal();
      }
    }
  } catch {
    $("#crew-message").textContent = "Can't reach the server yet. Reconnecting…";
    $("#next-date").textContent = "every Friday";
    toast("The party is reconnecting. Please keep this page open or reload.");
  }
}
boot();
setInterval(async () => {
  if (document.hidden || refreshing || submitting) return;
  try {
    const changed = await loadRound();
    if ($("#admin-dialog").open) {
      $("#admin-summary").textContent = `${round.submitted} of 27 submitted · Week of ${dateLabel(round.week)}`;
      if (changed) toast("Another organizer started a new round. Reopen the lounge to load its controls.");
    }
  } catch { /* Keep in-progress answers intact during temporary network failures. */ }
}, 8000);
