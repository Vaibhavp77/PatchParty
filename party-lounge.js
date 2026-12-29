"use strict";

(() => {
  const lounge = document.querySelector("[data-party-lounge]");
  if (!lounge) return;
  const cast = [
    { name: "Rameshwar", lines: ["Rameshwar opened the lobby. Even the loading spinner sat up straight.", "Rameshwar: 'Bas ek quick quiz.' The samosa has requested a project plan."] },
    { name: "Cheran", lines: ["Cheran's last brain cell is typing. Please do not close this window.", "Cheran pressed Next. Overthinking pressed Undo. Nice try, buddy."] },
    { name: "Ansari", lines: ["Ansari brought a backup plan. It is also chai.", "Ansari: 'Final answer.' Brain: 'Bhai, ek baar options toh padh le.'"] },
    { name: "Shrikant", lines: ["Shrikant opened four options and accidentally started a panel discussion.", "Shrikant ki strategy: confidence full, Ctrl+Z unavailable."] },
    { name: "Dhanashri", lines: ["Dhanashri selected an answer. The other three options have requested feedback.", "Dhanashri brought main-character energy. The timer asked for an autograph."] },
    { name: "Praveen", lines: ["Praveen has a deployment plan for everything. Including the samosa chutney.", "Praveen: 'It works on my machine.' Quiz: 'Bhai, answer A, B, C ya D?'"] },
    { name: "Prachi", lines: ["Prachi's thinking face has its own cinematic background music.", "Prachi said 'easy'. Somewhere, option C started sweating."] },
    { name: "Aradhana", lines: ["Aradhana clicked with such confidence that the mouse updated its resume.", "Aradhana: 'Bas good vibes.' Timer: 'And 15 seconds, please.'"] },
    { name: "Shruti", lines: ["Shruti's brain opened 47 tabs. One of them is playing quiz music.", "Shruti ne answer lock kiya. Ab overthinking ko lobby mein wait karna padega."] },
    { name: "Shefali", lines: ["Shefali has entered the quiz. The loading screen is fixing its hair.", "Shefali: 'One quick round.' Chai: 'I thought WE had plans.'"] },
    { name: "Raja", lines: ["Raja arrived with royal confidence. Option B is requesting an audience.", "Raja ka final answer? Pehle chai ko royal approval milne do."] },
    { name: "Shivam", lines: ["Shivam's mouse is in sports mode. The brain is still looking for parking.", "Shivam pressed Next so dramatically that the timer needed a tea break."] },
    { name: "Keyur", lines: ["Keyur asked for high availability. The team made the snacks highly unavailable.", "Keyur: 'Any blockers?' Team: 'Samosa supply chain, sir.'"], manager: true },
    { name: "Anuj", lines: ["Anuj has a strategy document. Page one just says 'trust the vibes'.", "Anuj: 'I'm ready.' Last brain cell: 'Humse poocha kisi ne?'"] },
    { name: "Ravuri", lines: ["Ravuri is treating option D like a suspicious production alert.", "Ravuri ne bola 'let's investigate'. Biscuit chai mein gir gaya. Priority one."] },
    { name: "Yogesh", lines: ["Yogesh's answer is loading with the confidence of hotel Wi-Fi.", "Yogesh: 'I have a system.' The system: pick, pray, sip chai."] },
    { name: "John", lines: ["John came for a quick quiz. His inner commentator came for the World Cup.", "John read all four options. Now they are all claiming to be the correct one."] },
    { name: "Deepak", lines: ["Deepak clicked an answer and gave the mouse a motivational speech.", "Deepak's last brain cell just asked whether this meeting has snacks."] },
    { name: "Vaibhav", lines: ["Vaibhav built a quiz and accidentally deployed a full-time comedy department.", "Vaibhav: 'One small UI change.' The UI: now operating a chai franchise."] },
    { name: "Surabhi", lines: ["Surabhi brought calm energy. The countdown is taking notes.", "Surabhi: 'No stress.' Brain: 'Correct. Sirf thoda cinematic suspense.'"] },
    { name: "Rahul", lines: ["Rahul is one confident click away from narrating his own victory montage.", "Rahul opened the quiz. His chai immediately applied for co-pilot status."] },
    { name: "Rohit", lines: ["Rohit has put the quiz in fast-forward. Unfortunately, thoughts have buffering enabled.", "Rohit: 'Bas last question.' Timer: 'Bhai, main bhi yahin kaam karta hoon.'"] },
    { name: "Rishabh", lines: ["Rishabh's thinking pose deserves its own dramatic camera zoom.", "Rishabh has requested a fifth option: 'Chai ke baad bataun?'"] },
    { name: "Piyush", lines: ["Piyush is debugging an answer that has not even been selected yet.", "Piyush: 'Quick question.' Every option: 'Please raise a separate ticket.'"] },
    { name: "Nagesh", lines: ["Nagesh brought backup confidence. The primary confidence is on a chai break.", "Nagesh's quiz strategy has passed testing on exactly one biscuit."] },
    { name: "Sudheendra", lines: ["Sudheendra requested zero downtime. Chai breaks are now maintenance windows.", "Sudheendra ne bola 'ship it'. Team ne samose dispatch kar diye."], manager: true }
  ];
  const managerLines = {
    Keyur: [
      "'Just a quick sync.' Chai.exe has stopped responding.",
      "'Any blockers?' Team: 'Samosa supply chain, sir.'",
      "Asked for high availability. Snacks became highly unavailable.",
      "Approved the vibes. The confetti has raised a purchase request.",
      "'Be proactive.' Team already scheduled the chai break.",
      "Marked fun as mandatory. Even the calendar wore party shoes.",
      "'Can we take this offline?' Team started walking to the chai counter.",
      "Requested a status update. The biscuit says: critically dunked."
    ],
    Sudheendra: [
      "'Any updates?' Team: 'Haan, mood ka patch installed.'",
      "Requested zero downtime. Chai breaks are now maintenance windows.",
      "'Let's circle back.' Brain cell: 'Sir, main already gol gol hoon.'",
      "Asked for a rollout plan. Team rolled toward the snack counter.",
      "'Ship it.' Team ne samose dispatch kar diye.",
      "Opened the dashboard. The dashboard asked for a wellness break.",
      "'One final thing.' The chai ordered a refill for emotional support.",
      "Approved the release. Last brain cell submitted its holiday calendar."
    ]
  };
  const memes = [
    { setup: "ME: I'll wait patiently.", punch: "Meanwhile me, still waiting.", caption: "Patience.exe is buffering.", lang: "en", mood: "waiting" },
    { setup: "दिमाग: थोड़ा सोच लेते हैं।", punch: "टाइमर: मेरे पास इतना टाइम नहीं है।", caption: "15 seconds. Full Bollywood suspense.", lang: "hi", mood: "panic" },
    { setup: "BRAIN: Let me explain my logic.", punch: "ME: Bhai, pehle chai.", caption: "Priorities successfully deployed.", lang: "hi-Latn", mood: "chai" },
    { setup: "ME: I definitely know this.", punch: "ALSO ME: reading option B for the 8th time.", caption: "Confidence: wireless. Logic: reconnecting.", lang: "en", mood: "panic" },
    { setup: "क्विज़ खत्म। टेंशन खत्म।", punch: "अब समोसे का deployment कब है?", caption: "The only release that really matters.", lang: "hi", mood: "chai" },
    { setup: "ORGANIZER: Fresh lobby!", punch: "LAST BRAIN CELL: Naya lobby, same struggle.", caption: "Cache cleared. Drama restored.", lang: "hi-Latn", mood: "waiting" },
    { setup: "ME: Just one little team quiz.", punch: "MY BRAIN: opening 47 unnecessary tabs.", caption: "One of them is playing music.", lang: "en", mood: "panic" },
    { setup: "MANAGER: Any questions?", punch: "TEAM: Chai budget approved hai na?", caption: "Asking for the entire dependency tree.", lang: "hi-Latn", mood: "chai" }
  ];
  function read(key) {
    try { return localStorage.getItem(key); } catch { return null; }
  }
  function write(key, value) {
    try { localStorage.setItem(key, String(value)); } catch { /* Comedy still works without browser storage. */ }
  }
  function counter(key) {
    const value = Number(read(key));
    return Number.isSafeInteger(value) && value >= 0 ? value : 0;
  }
  let castTurn = counter("patchparty-comedy-cast");
  let managerTurn = counter("patchparty-comedy-managers");
  let memeTurn = counter("patchparty-comedy-memes");
  let paused = read("patchparty-comedy-paused") === "1";
  let selected = -1;
  let lastLobby = null;
  let cups = 0;
  const variants = cast.map(() => Math.floor(castTurn / cast.length));
  const motion = matchMedia("(prefers-reduced-motion: reduce)");

  lounge.innerHTML = `
    <header class="party-lounge-heading">
      <div><span class="eyebrow">THE TEAM'S VERY UNOFFICIAL GROUP CHAT</span><h2>Same team. Zero seriousness.</h2><p id="party-lobby-status">New jokes on every lobby reboot. Chai not included.</p></div>
      <button id="party-pause" class="party-control" type="button" aria-pressed="false">Pause the madness</button>
    </header>
    <div class="party-lounge-grid">
      <article class="party-spotlight" aria-labelledby="party-person">
        <div class="party-card-top"><span class="party-channel"><i class="party-status-dot" aria-hidden="true"></i> LIVE FROM THE CHAI SERVER</span><span id="party-cast-count" class="party-count"></span></div>
        <div class="party-person-row"><span id="party-initials" class="party-avatar" aria-hidden="true"></span><div><span id="party-person-role" class="party-micro"></span><h3 id="party-person"></h3></div><span class="party-spark" aria-hidden="true">&#10038;</span></div>
        <p id="party-crew-joke" class="party-crew-joke"></p>
        <div class="party-actions"><button id="party-next" class="button button-purple" type="button">Next teammate &#8635;</button><button id="party-chai" class="party-control" type="button">Deploy chai &#9749;</button></div>
        <p id="party-chai-status" class="party-logline" role="status">Imaginary office sitcom. Very real team energy.</p>
      </article>
      <article class="party-meme" aria-label="English, Hindi and Hinglish meme channel">
        <div class="party-meme-tag"><span>THE MEME DEPARTMENT</span><span id="party-meme-language"></span></div>
        <p id="party-meme-setup"></p>
        <div class="party-meme-scene" aria-hidden="true"><span class="party-scene-star">&#10022;</span><span class="party-face"><i></i><i></i><b></b></span><span class="party-scene-bubble">...</span></div>
        <p id="party-meme-punch"></p>
        <div class="party-meme-footer"><span id="party-meme-caption"></span><button id="party-meme-next" class="party-control" type="button" aria-label="Show another meme">Next meme &#8599;</button></div>
      </article>
    </div>
    <details class="party-cast"${document.querySelector("#play-open") ? " open" : ""}>
      <summary><span>Meet the comedy cast <b>${cast.length} familiar faces</b></span><small>Tap a name. Start some harmless chaos.</small></summary>
      <div id="party-cast-buttons" class="party-cast-buttons" aria-label="Choose a teammate for a joke"></div>
      <p class="party-cast-note">This is the comedy cast, not the registered-player list. Only your organizer sees actual team results.</p>
    </details>
    <p id="party-announcement" class="sr-only" role="status" aria-atomic="true"></p>`;
  const terminal = document.createElement("details");
  terminal.id = "party-console";
  terminal.className = "party-console";
  terminal.innerHTML = `
    <summary><span class="party-console-lights" aria-hidden="true"><i></i><i></i><i></i></span><span class="party-console-title">Keyur + Sudheendra<small>management.comedy.js</small></span><span class="party-console-toggle" aria-hidden="true">+</span></summary>
    <div class="party-console-body">
      <div class="party-console-status"><span class="party-status-dot" aria-hidden="true"></span> TWO MANAGERS. ZERO SERIOUS LOGS.</div>
      <article><span class="party-console-name">const Keyur =</span><p id="party-keyur-joke"></p></article>
      <article><span class="party-console-name">const Sudheendra =</span><p id="party-sudheendra-joke"></p></article>
      <p class="party-console-command">&gt; deploy --chai --no-meetings<span class="party-console-cursor" aria-hidden="true">_</span></p>
      <button id="party-manager-next" type="button">Run more nonsense &#8635;</button>
      <p class="party-console-footnote">// imaginary dialogue. actual Friday energy.</p>
    </div>`;
  terminal.open = matchMedia("(min-width: 1100px)").matches && read("patchparty-comedy-console") !== "closed";
  document.body.append(terminal);
  terminal.addEventListener("toggle", () => write("patchparty-comedy-console", terminal.open ? "open" : "closed"));
  const $ = (selector) => document.querySelector(selector);
  const roster = $("#party-cast-buttons");
  cast.forEach((person, index) => {
    const button = document.createElement("button");
    button.type = "button";
    button.className = `party-name${person.manager ? " party-name-manager" : ""}`;
    button.textContent = person.name;
    button.setAttribute("aria-pressed", "false");
    if (person.manager) button.setAttribute("aria-label", `${person.name}, manager`);
    button.addEventListener("click", () => showPerson(index, true));
    roster.append(button);
  });
  function showPerson(index, announce = false) {
    const person = cast[index];
    selected = index;
    const line = person.lines[variants[index]++ % person.lines.length];
    $("#party-person").textContent = person.name;
    $("#party-person-role").textContent = person.manager ? "MANAGEMENT CAMEO. CHAI-APPROVED." : "TODAY'S IMAGINARY OFFICE SITCOM";
    $("#party-initials").textContent = person.name.slice(0, 2).toUpperCase();
    $("#party-cast-count").textContent = `${String(index + 1).padStart(2, "0")} / ${cast.length}`;
    $("#party-crew-joke").textContent = line;
    [...roster.children].forEach((button, i) => button.setAttribute("aria-pressed", String(i === index)));
    if (announce) {
      $("#party-announcement").lang = "en";
      $("#party-announcement").textContent = line;
    }
  }
  function nextPerson(announce = false) {
    let index = castTurn++ % cast.length;
    if (index === selected) index = castTurn++ % cast.length;
    showPerson(index, announce);
    write("patchparty-comedy-cast", castTurn);
  }
  function nextManagers(announce = false) {
    $("#party-keyur-joke").textContent = managerLines.Keyur[managerTurn % managerLines.Keyur.length];
    $("#party-sudheendra-joke").textContent = managerLines.Sudheendra[managerTurn % managerLines.Sudheendra.length];
    managerTurn++;
    write("patchparty-comedy-managers", managerTurn);
    if (announce) {
      $("#party-announcement").lang = "en";
      $("#party-announcement").textContent = `Keyur: ${$("#party-keyur-joke").textContent} Sudheendra: ${$("#party-sudheendra-joke").textContent}`;
    }
  }
  function nextMeme(announce = false) {
    const meme = memes[memeTurn++ % memes.length];
    $("#party-meme-setup").textContent = meme.setup;
    $("#party-meme-punch").textContent = meme.punch;
    $("#party-meme-setup").lang = $("#party-meme-punch").lang = meme.lang;
    $("#party-meme-caption").textContent = meme.caption;
    $("#party-meme-language").textContent = { en: "ENGLISH", hi: "हिन्दी", "hi-Latn": "HINGLISH" }[meme.lang];
    $(".party-meme").dataset.mood = meme.mood;
    write("patchparty-comedy-memes", memeTurn);
    if (announce) {
      $("#party-announcement").lang = meme.lang;
      $("#party-announcement").textContent = `${meme.setup} ${meme.punch}`;
    }
  }
  function syncPause() {
    const stopped = paused || motion.matches;
    document.body.classList.toggle("party-paused", stopped);
    $("#party-pause").setAttribute("aria-pressed", String(stopped));
    $("#party-pause").textContent = motion.matches ? "Autoplay off: reduced motion" : paused ? "Resume the madness" : "Pause the madness";
    $("#party-pause").disabled = motion.matches;
  }
  $("#party-pause").addEventListener("click", () => {
    paused = !paused;
    write("patchparty-comedy-paused", paused ? "1" : "0");
    syncPause();
  });
  motion.addEventListener("change", syncPause);
  $("#party-next").addEventListener("click", () => nextPerson(true));
  $("#party-manager-next").addEventListener("click", () => nextManagers(true));
  $("#party-meme-next").addEventListener("click", () => nextMeme(true));
  $("#party-chai").addEventListener("click", () => {
    cups++;
    const reports = ["Chai deployed. Samosa dependency missing.", "Build succeeded. Biscuit integration in progress.", "Morale patched. Kettle requesting a promotion.", "Chai autoscaling enabled. Cups entering the chat."];
    $("#party-chai-status").textContent = `Virtual chai #${cups}: ${reports[(cups - 1) % reports.length]}`;
    if (!paused && !motion.matches && !document.body.classList.contains("finish-still")) window.PatchPartyCelebrate?.();
  });
  document.addEventListener("patchparty:lobby", (event) => {
    const id = event.detail?.id;
    if (typeof id !== "string" || id === lastLobby) return;
    lastLobby = id;
    nextPerson();
    nextManagers();
    nextMeme();
    $("#party-lobby-status").textContent = "Fresh lobby. Comedy cache cleared. New nonsense deployed.";
  });
  nextPerson();
  nextManagers();
  nextMeme();
  syncPause();
  document.body.classList.add("party-ready");
  setInterval(() => {
    if (paused || motion.matches || document.hidden || document.querySelector("dialog[open]") ||
      document.body.classList.contains("finish-still") || document.activeElement?.matches("input, textarea, select") ||
      lounge.matches(":hover, :focus-within") || terminal.matches(":hover, :focus-within")) return;
    nextPerson();
    nextManagers();
    nextMeme();
  }, 9000);
})();
