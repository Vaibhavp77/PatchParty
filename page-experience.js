"use strict";

(() => {
  const $ = (selector) => document.querySelector(selector);
  const motion = matchMedia("(prefers-reduced-motion: reduce)");
  if (document.body.classList.contains("home-page")) {
    const moods = ["smile", "wow", "wink", "laugh"];
    const scene = document.createElement("div");
    scene.className = "corner-buddies";
    scene.setAttribute("role", "group");
    scene.setAttribute("aria-label", "Playful robot-cat buddies");
    const mascots = ["Blue robot cat", "Red robot cat"].map((name, index) => {
      const buddy = document.createElement("button");
      buddy.type = "button";
      buddy.className = `corner-buddy corner-buddy-${index ? "right" : "left"}`;
      buddy.dataset.mood = moods[index * 2];
      buddy.setAttribute("aria-label", `${name}: change expression`);
      buddy.innerHTML = `<svg viewBox="0 0 120 150" aria-hidden="true" focusable="false">
          <ellipse class="buddy-shadow" cx="60" cy="142" rx="34" ry="5"/>
          <g class="buddy-dancer">
            <ellipse class="buddy-foot" cx="43" cy="133" rx="15" ry="8"/><ellipse class="buddy-foot" cx="77" cy="133" rx="15" ry="8"/>
            <ellipse class="buddy-body" cx="60" cy="103" rx="32" ry="31"/>
            <ellipse class="buddy-face" cx="60" cy="108" rx="22" ry="21"/>
            <path class="buddy-pocket" d="M47 109h26q-1 19-13 19t-13-19Z"/>
            <path class="buddy-ear" d="M27 37 25 12 47 27m26 0 22-15-2 25"/>
            <ellipse class="buddy-body" cx="60" cy="53" rx="43" ry="37"/>
            <ellipse class="buddy-face" cx="60" cy="61" rx="33" ry="27"/>
            <path class="buddy-whiskers" d="m31 58-19-4m20 12-21 4m78-12 19-4m-20 12 21 4"/>
            <ellipse class="buddy-cheek" cx="36" cy="65" rx="6" ry="4"/><ellipse class="buddy-cheek" cx="84" cy="65" rx="6" ry="4"/>
            <ellipse class="buddy-eye buddy-eye-left" cx="46" cy="50" rx="4" ry="6"/><ellipse class="buddy-eye buddy-eye-right" cx="74" cy="50" rx="4" ry="6"/>
            <path class="buddy-nose" d="m55 61 5 5 5-5Z"/>
            <path class="buddy-smile" d="M47 71q13 16 26 0"/><ellipse class="buddy-wow" cx="60" cy="76" rx="7" ry="9"/>
            <path class="buddy-laugh" d="M46 71h28q-2 18-14 18T46 71Z"/>
            <path class="buddy-brow" d="m39 39 12-3m18 0 12 3"/>
            <path class="buddy-arm buddy-arm-left" d="M32 98 18 88 12 78"/>
            <path class="buddy-arm buddy-arm-right" d="m88 98 14-10 6-10"/>
            <path class="buddy-collar" d="M39 88h42"/>
            <path class="buddy-badge" d="m60 87 5 6-5 6-5-6Z"/>
          </g>
        </svg>`;
      let mood = index * 2;
      function react() {
        mood = (mood + 1) % moods.length;
        buddy.dataset.mood = moods[mood];
      }
      buddy.addEventListener("click", react);
      scene.append(buddy);
      return { buddy, react };
    });
    document.body.append(scene);
    setInterval(() => {
      if (motion.matches || document.hidden || document.body.classList.contains("party-paused") || document.querySelector("dialog[open]")) return;
      mascots.forEach(({ buddy, react }) => { if (!buddy.matches(":hover, :focus-within")) react(); });
    }, 1800);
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
