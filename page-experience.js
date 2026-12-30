"use strict";

(() => {
  const $ = (selector) => document.querySelector(selector);
  const motion = matchMedia("(prefers-reduced-motion: reduce)");
  if (document.body.classList.contains("home-page")) {
    const moods = ["smile", "wow", "wink", "laugh"];
    const scene = document.createElement("div");
    scene.className = "corner-buddies";
    scene.dataset.action = "hangout";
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
            <ellipse class="buddy-body" cx="60" cy="49" rx="46" ry="42"/>
            <ellipse class="buddy-face" cx="60" cy="57" rx="37" ry="32"/>
            <path class="buddy-whiskers" d="m31 58-19-4m20 12-21 4m78-12 19-4m-20 12 21 4"/>
            <ellipse class="buddy-cheek" cx="36" cy="65" rx="6" ry="4"/><ellipse class="buddy-cheek" cx="84" cy="65" rx="6" ry="4"/>
            <ellipse class="buddy-eye-white" cx="49" cy="36" rx="11" ry="14"/><ellipse class="buddy-eye-white" cx="71" cy="36" rx="11" ry="14"/>
            <ellipse class="buddy-eye buddy-eye-left" cx="53" cy="39" rx="3" ry="5"/><ellipse class="buddy-eye buddy-eye-right" cx="67" cy="39" rx="3" ry="5"/>
            <circle class="buddy-nose" cx="60" cy="54" r="6"/>
            <path class="buddy-smile" d="M60 60v10M38 66q22 30 44 0"/><ellipse class="buddy-wow" cx="60" cy="76" rx="7" ry="9"/>
            <path class="buddy-laugh" d="M46 71h28q-2 18-14 18T46 71Z"/>
            <path class="buddy-tears" d="M33 44q-12 10-5 13t5-13m54 0q12 10 5 13t-5-13"/>
            <path class="buddy-brow" d="m39 39 12-3m18 0 12 3"/>
            <path class="buddy-arm buddy-arm-left" d="M32 98q-12 5-12 16"/>
            <path class="buddy-arm buddy-arm-right" d="M88 98q12 5 12 16"/>
            <path class="buddy-collar" d="M39 88h42"/>
            <circle class="buddy-badge" cx="60" cy="93" r="7"/>
            <path class="buddy-bell" d="M55 92h10m-5 2v5"/>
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
    let beat = 0;
    setInterval(() => {
      if (motion.matches || document.hidden || document.body.classList.contains("party-paused") || document.querySelector("dialog[open]")) return;
      if (scene.matches(":hover, :focus-within")) return;
      beat = (beat + 1) % 8;
      const action = ["hangout", "giggle", "laugh", "cheer"][Math.floor(beat / 2)];
      scene.dataset.action = action;
      mascots.forEach(({ buddy, react }, index) => {
        react();
        if (action === "laugh") buddy.dataset.mood = "laugh";
        if (action === "cheer") buddy.dataset.mood = index === beat % 2 ? "laugh" : "wink";
        if (action === "giggle") buddy.dataset.mood = index === beat % 2 ? "laugh" : "smile";
      });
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
