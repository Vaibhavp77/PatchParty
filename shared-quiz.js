"use strict";

(() => {
  const $ = (selector) => document.querySelector(selector);
  const api = window.PatchPartyApi;
  const escape = api.escape;
  const areas = ["Software Update Management", "OSD", "Application Management", "Core Infrastructure", "Endpoint Protection", "Device Compliance", "MECM Console", "Client and Content Management", "BitLocker Management", "ClientFX", "Task Sequences", "Microsoft 365 Apps", "Third-party Applications", "Co-management", "Reporting and Monitoring"];
  let bank = [];
  let round;
  let player;
  let token = null;
  let organizerToken = api.adminToken();
  let organizerVerified = false;
  let emailSettings = { recipient: null, enabled: false };
  let emailDelivery = null;
  let emailBusy = false;
  let lastEmailRefresh = 0;
  let quiz;
  let saving = false;
  let polling = false;
  let redirecting = false;
  let toastTimer;

  function toast(message) {
    const box = $("#toast");
    const dialogs = [...document.querySelectorAll("dialog[open]")];
    (dialogs.at(-1) || document.body).append(box);
    box.textContent = message;
    box.classList.add("visible");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => box.classList.remove("visible"), 6000);
  }
  function closeDialog(id) {
    const dialog = $(`#${id}`);
    if (dialog.contains($("#toast"))) document.body.append($("#toast"));
    dialog.close();
  }
  document.querySelectorAll("[data-close]").forEach((button) => button.addEventListener("click", () => closeDialog(button.dataset.close)));

  function boardUrl() {
    return `./leaderboard.html${round ? `?round=${encodeURIComponent(round.id)}` : ""}`;
  }
  function goToFinish() {
    if (redirecting) return;
    redirecting = true;
    location.assign(`./finish.html?round=${encodeURIComponent(round.id)}`);
  }
  function paintHome() {
    $("#joined-count").textContent = round?.joined ?? 0;
    $("#crew-progress").setAttribute("aria-valuenow", round?.joined ?? 0);
    $("#crew-fill").style.width = `${(round?.joined ?? 0) / 27 * 100}%`;
    $("#crew-message").textContent = round ? `${round.joined} ${round.joined === 1 ? "teammate" : "teammates"} ready to give Friday a little upgrade.` : "The organizer will open the next lobby. Your team break is on its way.";
    const button = $("#play-open");
    if (!round) {
      button.textContent = "Waiting for the lobby";
      button.disabled = true;
      $("#edition").textContent = "NEXT ROUND COMING SOON";
      return;
    }
    $("#edition").textContent = round.status === "lobby" ? "LOBBY OPEN" : round.status === "active" ? "ROUND IN PROGRESS" : "ROUND COMPLETE";
    if (round.status === "ended") {
      button.textContent = player ? "Your Friday finish →" : organizerVerified ? "See team results →" : "Round finished";
      button.disabled = !player && !organizerVerified;
      $("#round-note").textContent = "That's a wrap! Your organizer can view the team's results.";
    } else if (player && round.status === "lobby") {
      button.textContent = "You're in · waiting for start";
      button.disabled = true;
      $("#round-note").textContent = `You're registered, ${player.name}. The quiz opens when the organizer starts.`;
    } else if (player?.submittedAt) {
      button.textContent = "View results countdown →";
      button.disabled = false;
      $("#round-note").textContent = "Your answers are final. A thank-you awaits at the shared finish line.";
    } else {
      button.textContent = player ? "Continue my round →" : round.status === "active" ? "Join the live round →" : "Join round →";
      button.disabled = !player && round.joined >= round.capacity;
      $("#round-note").textContent = round.status === "active" ? "The clock is shared. Late arrivals only get the remaining time." : "Enter your display name and REDMOND ID before the organizer starts.";
    }
    updateClocks();
  }

  async function refreshRound() {
    if (polling || !api.configured()) return;
    polling = true;
    try {
      let snapshot = await api.rpc("quiz_get_round", { p_member_token: token });
      const previous = round;
      if (snapshot.round?.id !== round?.id) {
        token = snapshot.round ? api.memberToken(snapshot.round.id) : null;
        if (token) snapshot = await api.rpc("quiz_get_round", { p_member_token: token });
        if (quiz && !quiz.practice) {
          quiz = null;
          closeDialog("quiz-dialog");
          toast("A new lobby has opened. Register to join this round.");
        }
      }
      round = snapshot.round;
      player = snapshot.player;
      $("#site-status").textContent = "Shared round connected. Answers save to Supabase; only the organizer can view team results.";
      $("#site-status").classList.remove("is-error");
      paintHome();
      if (player && round?.status === "active" && !player.submittedAt && previous?.status === "lobby" && !quiz?.practice) {
        openQuiz(round.questions, false);
      }
      if (round?.status === "ended" && quiz && !quiz.practice) goToFinish();
      if ($("#organizer-controls").hidden === false) paintOrganizer();
      if (organizerVerified && $("#organizer-dialog").open && Date.now() - lastEmailRefresh > 5000) {
        lastEmailRefresh = Date.now();
        await organizerStatus();
      }
    } finally { polling = false; }
  }

  function updateClocks() {
    if (round?.status === "active") {
      const seconds = api.remaining(round.endsAt);
      $("#countdown-label").textContent = `${api.clock(seconds)} remaining in this round`;
      $("#countdown-note").textContent = "The database closes answers at the same deadline for everyone.";
      if (!seconds) {
        round.status = "ended";
        paintHome();
        if (quiz && !quiz.practice) goToFinish();
      }
    } else {
      $("#countdown-label").textContent = round?.status === "ended" ? "That's a wrap, team!" : "Waiting for the organizer";
      $("#countdown-note").textContent = round?.status === "ended" ? "Thank you for joining. Team results are organizer-only." : "Join the lobby first. The organizer starts the round.";
    }
    if (!quiz || $("#quiz-play").hidden) return;
    const seconds = quiz.practice ? Math.max(0, Math.floor((Date.now() - quiz.startedAt) / 1000)) : api.remaining(round.endsAt);
    $("#quiz-timer").textContent = api.clock(seconds);
    $(".timer").classList.toggle("urgent", !quiz.practice && seconds <= 30);
  }

  $("#play-open").addEventListener("click", async () => {
    try {
      await refreshRound();
      if (!round) return;
      if (player?.submittedAt || (player && round.status === "ended")) { goToFinish(); return; }
      if (round.status === "ended") { if (organizerVerified) location.assign(boardUrl()); return; }
      if (player && round.status === "active") { openQuiz(round.questions, false); return; }
      if (player) return;
      $("#join-error").textContent = "";
      $("#join-dialog").showModal();
    } catch (error) { toast(error.message); }
  });
  $("#join-form").addEventListener("submit", async (event) => {
    event.preventDefault();
    event.submitter.disabled = true;
    $("#join-error").textContent = "";
    try {
      const redmondId = $("#player-redmond-id").value.trim();
      if (!/^REDMOND\\sc-[a-z0-9][a-z0-9._-]*$/i.test(redmondId)) throw new Error("Enter your Microsoft REDMOND ID as REDMOND\\sc-youralias.");
      const joined = await api.rpc("quiz_join_round", { p_round_id: round.id, p_name: $("#player-name").value.trim(), p_redmond_id: redmondId });
      token = joined.memberToken;
      const stored = api.storeMember(round.id, token);
      closeDialog("join-dialog");
      await refreshRound();
      if (round.status === "active") openQuiz(round.questions, false);
      toast(stored ? "Registration complete. Keep this page open for the shared start." : "Registration complete. Keep this tab open: this browser can't save your resume token.");
    } catch (error) { $("#join-error").textContent = error.message; }
    finally { event.submitter.disabled = false; }
  });

  function openQuiz(questions, practice) {
    quiz = { practice, questions, answers: practice ? {} : { ...player.answers }, index: 0, startedAt: Date.now() };
    $("#quiz-mode").textContent = practice ? "PRACTICE · NOT ON THE LEADERBOARD" : "CONFIGMGR KNOWLEDGE CHECK";
    $("#timer-caption").textContent = practice ? "elapsed" : "shared timer";
    $("#quiz-play").hidden = false;
    $("#quiz-results").hidden = true;
    $("#quiz-help").textContent = practice ? "Select the best answer for each question." : "Every selected answer saves before you move on.";
    renderQuestion();
    if (!$("#quiz-dialog").open) $("#quiz-dialog").showModal();
    updateClocks();
  }
  function renderQuestion() {
    const q = quiz.questions[quiz.index];
    $("#quiz-question-number").textContent = `QUESTION ${String(quiz.index + 1).padStart(2, "0")} / ${quiz.questions.length}`;
    $("#question-category").textContent = q.category;
    $("#quiz-title").textContent = q.prompt;
    $("#quiz-error").textContent = "";
    $("#question-dots").innerHTML = quiz.questions.map((item, index) => `<button class="question-dot ${quiz.answers[item.id] !== undefined ? "answered" : ""} ${quiz.index === index ? "active" : ""}" data-index="${index}" aria-label="Question ${index + 1}" ${quiz.index === index ? 'aria-current="step"' : ""}></button>`).join("");
    $("#answer-options").innerHTML = `<legend class="sr-only">Choose one answer</legend>` + q.options.map((option, index) => `<label class="answer-option"><input type="radio" name="answer" value="${index}" ${quiz.answers[q.id] === index ? "checked" : ""}><span class="answer-letter" aria-hidden="true">${"ABCD"[index]}</span><span>${escape(option)}</span><span class="check" aria-hidden="true">✓</span></label>`).join("");
    setSaving(false);
    $("#quiz-next").textContent = quiz.index === quiz.questions.length - 1 ? quiz.practice ? "See practice score ✓" : "Finish my answers ✓" : "Next question →";
    $("#answers-count").textContent = `${Object.keys(quiz.answers).length} of 10 answered`;
  }
  function setSaving(value) {
    saving = value;
    $("#answer-options").disabled = value;
    $("#quiz-back").disabled = value || quiz?.index === 0;
    $("#quiz-next").disabled = value;
  }
  $("#answer-options").addEventListener("change", async (event) => {
    if (saving || event.target.name !== "answer") return;
    const currentQuiz = quiz;
    const q = quiz.questions[quiz.index];
    const choice = Number(event.target.value);
    setSaving(true);
    $("#quiz-error").textContent = "";
    try {
      if (!quiz.practice) {
        $("#quiz-help").textContent = "Saving your answer…";
        await api.rpc("quiz_save_answer", { p_member_token: token, p_question_id: q.id, p_choice: choice });
      }
      if (quiz !== currentQuiz) return;
      quiz.answers[q.id] = choice;
      if (player && !quiz.practice) player.answers[q.id] = choice;
      $("#answers-count").textContent = `${Object.keys(quiz.answers).length} of 10 answered`;
      $("#question-dots").children[quiz.index].classList.add("answered");
      $("#quiz-help").textContent = quiz.practice ? "Nice pick. Keep that momentum going." : "Saved! One less question between you and Friday glory.";
    } catch (error) {
      if (quiz === currentQuiz) {
        renderQuestion();
        $("#quiz-error").textContent = `Not saved: ${error.message}`;
        $("#quiz-help").textContent = "Select your answer again to retry.";
      }
    } finally { if (quiz === currentQuiz) setSaving(false); }
  });
  $("#question-dots").addEventListener("click", (event) => {
    const button = event.target.closest("[data-index]");
    if (button && !saving) { quiz.index = Number(button.dataset.index); renderQuestion(); }
  });
  $("#quiz-back").addEventListener("click", () => { if (!saving) { quiz.index = Math.max(0, quiz.index - 1); renderQuestion(); } });
  $("#quiz-next").addEventListener("click", async () => {
    if (saving) return;
    if (quiz.answers[quiz.questions[quiz.index].id] === undefined) { $("#quiz-error").textContent = "Select an answer before continuing."; return; }
    if (quiz.index < quiz.questions.length - 1) { quiz.index++; renderQuestion(); return; }
    const missing = quiz.questions.findIndex((q) => quiz.answers[q.id] === undefined);
    if (missing !== -1) { quiz.index = missing; renderQuestion(); $("#quiz-error").textContent = "Please answer this question before submitting."; return; }
    if (quiz.practice) { showPracticeResults(); return; }
    setSaving(true);
    try { await api.rpc("quiz_submit_round", { p_member_token: token }); goToFinish(); }
    catch (error) { $("#quiz-error").textContent = error.message; setSaving(false); }
  });
  $("#practice-open").addEventListener("click", () => {
    const sample = areas.map((category) => {
      const pool = bank.filter((q) => q.category === category);
      return pool[Math.floor(Math.random() * pool.length)];
    }).filter(Boolean);
    for (let i = sample.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      [sample[i], sample[j]] = [sample[j], sample[i]];
    }
    const ids = new Set(sample.map((q) => q.id));
    openQuiz([...sample, ...bank.filter((q) => !ids.has(q.id))].slice(0, 10), true);
  });
  function showPracticeResults() {
    const score = quiz.questions.filter((q) => quiz.answers[q.id] === q.answer).length;
    $("#quiz-play").hidden = true;
    $("#quiz-results").hidden = false;
    const cheer = score >= 8 ? "Console confidence: unlocked." : score >= 5 ? "Solid effort. Fresh knowledge acquired." : "A little wiser. A lot more ready.";
    $("#quiz-results").innerHTML = `<div class="result-hero"><span class="result-star" aria-hidden="true">✦</span><span class="result-score">${score}<small> / 10</small></span><h2>${cheer}</h2><p class="result-status local-only">Practice only. These answers are not part of the shared leaderboard.</p></div><div class="review-heading"><strong>Your little learning upgrades</strong><span>Expand for details</span></div>${quiz.questions.map((q) => `<details class="review-item"><summary><span class="review-badge ${quiz.answers[q.id] === q.answer ? "" : "wrong"}">${quiz.answers[q.id] === q.answer ? "✓" : "·"}</span><span>${escape(q.prompt)}</span></summary><p>Correct answer: ${escape(q.options[q.answer])}</p><p>${escape(q.explanation)}</p></details>`).join("")}<div class="results-footer"><button class="button button-purple" id="practice-done">Back to the party →</button></div>`;
    window.PatchPartyCelebrate?.($("#quiz-dialog"));
    $("#practice-done").addEventListener("click", () => { closeDialog("quiz-dialog"); quiz = null; });
  }
  $("#quiz-close").addEventListener("click", () => {
    if (saving) { toast("Please wait while your answer is saved."); return; }
    if (quiz?.practice && !$("#quiz-play").hidden && Object.keys(quiz.answers).length && !confirm("Leave this practice round? Practice answers aren't saved.")) return;
    closeDialog("quiz-dialog");
    quiz = null;
  });
  $("#quiz-dialog").addEventListener("cancel", (event) => {
    if (saving) { event.preventDefault(); return; }
    quiz = null;
  });

  async function organizerStatus() {
    const status = await api.rpc("quiz_admin_status", { p_admin_token: organizerToken });
    emailSettings = status.email || { recipient: null, enabled: false };
    emailDelivery = status.emailDelivery;
    organizerVerified = true;
    document.querySelectorAll("[data-organizer-only]").forEach((link) => { link.hidden = false; });
    $("#organizer-form").hidden = true;
    $("#organizer-controls").hidden = false;
    paintOrganizer();
    paintHome();
    return status;
  }
  function paintOrganizer() {
    $("#organizer-summary").textContent = round ? `${round.joined} of 27 participants registered · ${round.status === "lobby" ? "lobby open" : round.status === "active" ? "round running" : "round ended"}` : "Create a lobby for participants to join.";
    $("#new-round").disabled = !bank.length || round?.status === "active";
    $("#start-round").disabled = !round || round.status !== "lobby" || round.joined === 0;
    if (document.activeElement !== $("#results-email")) $("#results-email").value = emailSettings.recipient || "";
    const delivery = emailDelivery?.roundId === round?.id ? emailDelivery : null;
    $("#email-results").disabled = emailBusy || !emailSettings.enabled || !emailSettings.recipient || round?.status !== "ended" || Boolean(delivery);
    $("#results-email-status").textContent = !emailSettings.enabled
      ? "Email service setup pending. A saved recipient alone does not send mail."
      : !emailSettings.recipient ? "Save a recipient before starting the round."
      : delivery?.status === "sent" ? `Email accepted by the service at ${new Date(delivery.sentAt).toLocaleTimeString()}.`
      : delivery?.status === "failed" ? `Email needs attention: ${delivery.error || "Check the email service."}`
      : delivery?.status === "sending" ? "Sending the results email…"
      : delivery?.status === "pending" ? "Results email queued. It sends only after the shared deadline."
      : `Automatic email ready for ${emailSettings.recipient}. New rounds send after the deadline, even with this tab closed.`;
  }
  $("#organizer-open").addEventListener("click", async () => {
    $("#organizer-error").textContent = "";
    $("#organizer-dialog").showModal();
    if (organizerToken) {
      try { await organizerStatus(); }
      catch (error) { $("#organizer-error").textContent = error.message; clearOrganizer(); }
    }
  });
  $("#organizer-form").addEventListener("submit", async (event) => {
    event.preventDefault();
    event.submitter.disabled = true;
    $("#organizer-error").textContent = "";
    try {
      const result = await api.rpc("quiz_admin_login", { p_password: $("#organizer-password").value });
      $("#organizer-password").value = "";
      organizerToken = result.token;
      api.storeAdmin(organizerToken);
      await organizerStatus();
    } catch (error) { $("#organizer-error").textContent = error.message; }
    finally { event.submitter.disabled = false; }
  });
  $("#new-round").addEventListener("click", async (event) => {
    if (round?.status === "lobby" && !confirm("Replace this lobby? Current registrations will belong to the old lobby. Everyone will need to join the new one.")) return;
    const button = event.currentTarget;
    button.disabled = true;
    $("#organizer-error").textContent = "";
    try {
      const status = await organizerStatus();
      let pool = bank.filter((q) => !status.usedIds.includes(q.id) && !status.previousIds.includes(q.id));
      if (pool.length < 10) pool = bank.filter((q) => !status.previousIds.includes(q.id));
      for (let i = pool.length - 1; i > 0; i--) {
        const j = Math.floor(Math.random() * (i + 1));
        [pool[i], pool[j]] = [pool[j], pool[i]];
      }
      await api.rpc("quiz_admin_create_round", { p_admin_token: organizerToken, p_questions: pool.slice(0, 10) });
      await refreshRound();
      paintOrganizer();
      toast("The new lobby is open. Wait for participants to register before starting.");
    } catch (error) { $("#organizer-error").textContent = error.message; }
    finally { paintOrganizer(); }
  });
  $("#start-round").addEventListener("click", async (event) => {
    if (!confirm(`Start one shared three-minute round now for ${round.joined} registered participants? Late arrivals get only the remaining time.`)) return;
    event.currentTarget.disabled = true;
    $("#organizer-error").textContent = "";
    try {
      await api.rpc("quiz_admin_start_round", { p_admin_token: organizerToken, p_round_id: round.id });
      closeDialog("organizer-dialog");
      await refreshRound();
      toast("The clock is running. You've got this, team!");
    } catch (error) { $("#organizer-error").textContent = error.message; }
    finally { paintOrganizer(); }
  });
  $("#results-email-form").addEventListener("submit", async (event) => {
    event.preventDefault();
    emailBusy = true;
    event.submitter.disabled = true;
    $("#organizer-error").textContent = "";
    try {
      await api.rpc("quiz_admin_set_email", { p_admin_token: organizerToken, p_email: $("#results-email").value.trim() });
      await organizerStatus();
      toast("Results recipient saved privately.");
    } catch (error) { $("#organizer-error").textContent = error.message; }
    finally { emailBusy = false; event.submitter.disabled = false; paintOrganizer(); }
  });
  $("#email-results").addEventListener("click", async () => {
    emailBusy = true;
    paintOrganizer();
    $("#organizer-error").textContent = "";
    try {
      await api.rpc("quiz_admin_queue_email", { p_admin_token: organizerToken, p_round_id: round.id });
      await organizerStatus();
      toast("Results email queued for the server scheduler.");
    } catch (error) { $("#organizer-error").textContent = error.message; }
    finally { emailBusy = false; paintOrganizer(); }
  });
  $("#organizer-logout").addEventListener("click", async () => {
    try { await api.rpc("quiz_admin_logout", { p_admin_token: organizerToken }); }
    catch (error) { $("#organizer-error").textContent = error.message; return; }
    clearOrganizer();
    closeDialog("organizer-dialog");
  });
  function clearOrganizer() {
    organizerToken = null;
    organizerVerified = false;
    emailSettings = { recipient: null, enabled: false };
    emailDelivery = null;
    $("#results-email").value = "";
    $("#results-email-status").textContent = "";
    api.storeAdmin(null);
    document.querySelectorAll("[data-organizer-only]").forEach((link) => { link.hidden = true; });
    $("#organizer-form").hidden = false;
    $("#organizer-controls").hidden = true;
    paintHome();
  }

  async function boot() {
    try {
      const response = await fetch("./questions.json", { cache: "no-cache" });
      if (!response.ok) throw new Error("The question bank could not load.");
      const source = await response.json();
      if (!Array.isArray(source) || source.length < 20) throw new Error("The question bank is not valid.");
      bank = source.map((q) => {
        const shift = Number(q.id.slice(1)) % 4;
        return { ...q, options: q.options.map((_, i) => q.options[(i - shift + 4) % 4]), answer: (q.answer + shift) % 4 };
      });
      $("#bank-count").textContent = bank.length;
      $("#practice-open").disabled = false;
    } catch (error) { $("#site-status").textContent = error.message; $("#site-status").classList.add("is-error"); }
    setInterval(updateClocks, 250);
    if (!api.configured()) {
      $("#site-status").textContent = "Shared play needs your free Supabase project's connection settings and database setup. Practice works now; no shared results are being collected yet.";
      $("#site-status").classList.add("is-error");
      $("#edition").textContent = "PRACTICE IS READY";
      return;
    }
    try { await refreshRound(); }
    catch (error) { $("#site-status").textContent = `Shared round unavailable: ${error.message}`; $("#site-status").classList.add("is-error"); }
    if (organizerToken) { try { await organizerStatus(); } catch { clearOrganizer(); } }
    setInterval(() => { if (!document.hidden) refreshRound().catch(() => { $("#site-status").textContent = "Connection interrupted. Saved answers are safe; reconnecting to the shared round…"; }); }, 2000);
    document.addEventListener("visibilitychange", () => { if (!document.hidden) refreshRound().catch(() => {}); });
  }
  boot();
})();
