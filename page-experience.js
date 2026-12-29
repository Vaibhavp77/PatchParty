"use strict";

(() => {
  const $ = (selector) => document.querySelector(selector);
  const motion = matchMedia("(prefers-reduced-motion: reduce)");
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
