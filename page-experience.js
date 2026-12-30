"use strict";

(() => {
  const $ = (selector) => document.querySelector(selector);
  const motion = matchMedia("(prefers-reduced-motion: reduce)");
  if (document.body.classList.contains("home-page")) {
    const moods = ["smile", "wow", "wink", "cheer"];
    const captions = ["Friday feet: ON!", "Oho! Kya scene hai!", "You got this!", "Chai pe dance!"];
    const mascots = ["Chai buddy", "Disco bot"].map((name, index) => {
      const buddy = document.createElement("button");
      buddy.type = "button";
      buddy.className = `corner-buddy corner-buddy-${index ? "right" : "left"}`;
      buddy.dataset.mood = moods[index * 2];
      buddy.setAttribute("aria-label", `${name}: change expression`);
      buddy.innerHTML = `<span class="buddy-caption" aria-hidden="true">${captions[index * 2]}</span>
        <svg viewBox="0 0 120 150" aria-hidden="true" focusable="false">
          <ellipse class="buddy-shadow" cx="60" cy="142" rx="31" ry="5"/>
          <g class="buddy-dancer">
            <path class="buddy-leg buddy-leg-left" d="M47 109v19l-13 6"/>
            <path class="buddy-leg buddy-leg-right" d="M73 109v19l13 6"/>
            <path class="buddy-arm buddy-arm-left" d="M31 70 17 58 11 42"/>
            <path class="buddy-arm buddy-arm-right" d="m89 70 14-12 6-16"/>
            ${index ? '<path class="buddy-antenna" d="M60 32V18"/><circle class="buddy-antenna-tip" cx="60" cy="14" r="6"/>' : '<path class="buddy-steam" d="M47 26c-11-9 10-12 0-22m20 22c-11-9 10-12 0-22"/><path class="buddy-handle" d="M90 53h8c22 0 22 33-1 33h-8"/>'}
            <rect class="buddy-body" x="27" y="34" width="66" height="80" rx="${index ? "22" : "16"}"/>
            <path class="buddy-shine" d="M38 52v13"/>
            <ellipse class="buddy-cheek" cx="40" cy="83" rx="7" ry="4"/><ellipse class="buddy-cheek" cx="80" cy="83" rx="7" ry="4"/>
            <ellipse class="buddy-eye buddy-eye-left" cx="46" cy="69" rx="4" ry="6"/><ellipse class="buddy-eye buddy-eye-right" cx="74" cy="69" rx="4" ry="6"/>
            <path class="buddy-smile" d="M48 87q12 16 24 0"/><ellipse class="buddy-wow" cx="60" cy="90" rx="7" ry="9"/>
            <path class="buddy-brow" d="m40 57 10-3m20 0 10 3"/>
            <path class="buddy-badge" d="m60 99 2 4 5 1-4 3 1 4-4-2-4 2 1-4-4-3 5-1Z"/>
          </g>
        </svg>`;
      let mood = index * 2;
      function react() {
        mood = (mood + 1) % moods.length;
        buddy.dataset.mood = moods[mood];
        buddy.querySelector(".buddy-caption").textContent = captions[mood];
      }
      buddy.addEventListener("click", react);
      document.body.append(buddy);
      return { buddy, react };
    });
    setInterval(() => {
      if (motion.matches || document.hidden || document.body.classList.contains("party-paused") || document.querySelector("dialog[open]")) return;
      mascots.forEach(({ buddy, react }) => { if (!buddy.matches(":hover, :focus-within")) react(); });
    }, 6000);
  }
  let hype = 25;
  $("#hype-boost")?.addEventListener("click", () => {
    hype = hype === 100 ? 25 : hype + 25;
    $("#hype-meter").setAttribute("aria-valuenow", String(hype));
    $("#hype-fill").style.width = `${hype}%`;
    $("#hype-note").textContent = { 25: "Warming up the good vibes.", 50: "The last brain cell has entered the chat.", 75: "Someone put the samosas on standby.", 100: "Maximum Friday. Absolutely no extra meetings." }[hype];
    if (hype === 100 && !motion.matches && !document.body.classList.contains("party-paused")) window.PatchPartyCelebrate?.();
  });
  document.querySelectorAll("[data-topic-note]").forEach((button) => {
    button.addEventListener("click", () => {
      document.querySelectorAll("[data-topic-note]").forEach((topic) => topic.setAttribute("aria-pressed", String(topic === button)));
      $("#topic-note").textContent = button.dataset.topicNote;
    });
  });
  const worries = [...document.querySelectorAll("[data-worry]")];
  worries.forEach((button) => {
    button.addEventListener("click", () => {
      button.disabled = true;
      button.setAttribute("aria-pressed", "true");
      button.textContent = "Poof!";
      const count = worries.filter((worry) => worry.disabled).length;
      $("#chill-status").textContent = count === worries.length ? "All worries released. Your brain is officially off duty." : `${count} of ${worries.length} worries released. Keep popping.`;
    });
  });
  $("#chill-reset")?.addEventListener("click", () => {
    worries.forEach((button) => {
      button.disabled = false;
      button.setAttribute("aria-pressed", "false");
      button.textContent = button.dataset.worry;
    });
    $("#chill-status").textContent = "Pop a worry. This does not change your answers or the timer.";
  });
  $("#break-stamp")?.addEventListener("click", () => {
    $("#break-pass").classList.add("is-stamped");
    $("#break-stamp").disabled = true;
    $("#break-stamp").textContent = "Break officially unofficial!";
    $("#break-stamp-mark").hidden = false;
    $("#break-pass-note").textContent = "Pass stamped. No scores revealed. Go give those brain cells a breather.";
  });
})();
