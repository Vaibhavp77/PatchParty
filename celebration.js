"use strict";

window.PatchPartyCelebrate = (host = document.body) => {
  if (matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  document.querySelectorAll(".celebration-burst").forEach((burst) => burst.remove());
  const burst = document.createElement("div");
  burst.className = "celebration-burst";
  burst.setAttribute("aria-hidden", "true");
  const colors = ["#7356ed", "#ed6e99", "#f0bf50", "#71c8b0", "#a695ed"];
  for (let i = 0; i < 36; i++) {
    const piece = document.createElement("span");
    piece.style.setProperty("--x", `${Math.random() * 100}%`);
    piece.style.setProperty("--color", colors[i % colors.length]);
    piece.style.setProperty("--spin", `${Math.random() * 720 - 360}deg`);
    piece.style.setProperty("--delay", `${Math.random() * 0.3}s`);
    burst.append(piece);
  }
  host.append(burst);
  setTimeout(() => burst.remove(), 2800);
};
