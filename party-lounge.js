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
  const managerScenes = [
    { title: "Samosa ka sawaal", lines: ["Sudheendra, sab itne serious kyun baithe hain?", "Sabke chehre pe ek hi sawaal hai, bhai.", "Kaunsa? ConfigMgr wala?", "Nahi. Quiz ke baad samosa ek milega ya do?"] },
    { title: "Dimaag conference pe hai", lines: ["Quiz mein chaar options kyun hain?", "Taaki dimaag ka bhi conference call ho sake.", "Aur final answer kaun deta hai?", "Mouse. Dimaag toh abhi 'aap mute pe ho' bol raha hai."] },
    { title: "Mouse ki bhi feelings hain", lines: ["Team ko bolo soch-samajh ke click kare.", "Bol diya. Ab mouse bhi ruk-ruk ke chal raha hai.", "Mouse ko kya hua?", "Har click se pehle pooch raha hai: 'Pakka na? Baad mein mujhe mat bolna.'"] },
    { title: "Meeting bach gayi", lines: ["Sirf 15 second? Thoda kam nahi hai?", "Overthinking ko entry hi nahi deni, bhai.", "Phir toh fatafat khatam ho jayega.", "Haan. Meeting hoti toh abhi tak 'meri screen dikh rahi hai?' chal raha hota."] },
    { title: "Historical announcement", lines: ["Aaj koi meeting nahi. Bas quiz.", "Ruko, team aapka message frame karwa rahi hai.", "Itni khushi?", "Ek banda toh screenshot lekar 'achhe din' folder mein rakh aaya."] },
    { title: "Refresh se sab nahi hota", lines: ["Sudheendra, lobby refresh kar do.", "Kar di. Naye sawaal, nayi umeedein.", "Aur dimaag bhi refresh hua?", "Mera toh chai ke bina login hi nahi hota."] },
    { title: "Option B ka interview", lines: ["Mujhe lagta hai option B sahi hai.", "Sawaal padh liya aapne?", "Nahi, B ki personality achhi lag rahi hai.", "Theek hai. Phir option C ko bhi HR round de dete hain."] },
    { title: "Morale ka package", lines: ["Team ka morale badhana hai. Koi idea?", "Har sahi answer pe ek samosa.", "Aur galat answer pe?", "Do. Emotional support bhi koi cheez hoti hai."] },
    { title: "Asli competition", lines: ["Winner ko kya dena chahiye?", "Trophy aur ek garam chai.", "Aur baaki sabko?", "Chai sabko dena. Warna quiz se bada competition pantry mein hoga."] },
    { title: "Camera on wala scene", lines: ["Sabko bolo camera on karein.", "Bhai, ye quiz hai. Call nahi.", "Achha? Phir main kisko haath hila raha hoon?", "Apni hi profile photo ko. Woh bhi soch rahi hai: ab bas kar."] },
    { title: "Ek zaroori doubt", lines: ["Kisi ko koi doubt ho toh pooch lo.", "Haan, ek bahut zaroori sawaal hai.", "Bolo, bilkul poochho.", "Chai ka timer bhi 15 second ka hai ya use araam se pee sakte hain?"] },
    { title: "Next cup please", lines: ["Itni jaldi Next kyun daba rahe ho?", "Main toh chai wale ko bula raha tha.", "Quiz ke button se?", "Button pe Next likha tha. Mujhe laga agla cup aa jayega."] },
    { title: "Screenshot sambhal ke", lines: ["Aaj team ke liye surprise hai.", "Bina meeting invite ke kuch bol diya?", "Haan. Quiz khatam, tension khatam.", "Rukiye, iska screenshot le loon. Monday ko evidence kaam aayega."] },
    { title: "Friday ka refresh", lines: ["Refresh dabate hi sab itne khush kyun ho gaye?", "Sabko laga Monday bhi refresh hoke Friday ho jayega.", "Hua kya?", "Nahi. Bas meri chai thandi se aur thandi ho gayi."] },
    { title: "Corporate chai", lines: ["Thoda professional lagna chahiye.", "Bilkul. Chai ko liquid productivity solution bol dete hain.", "Aur samosa?", "Triangular performance booster. Ab toh budget approve kar do."] },
    { title: "Testing chal rahi hai", lines: ["Agar mera hi answer galat ho gaya toh?", "Bol dena testing kar raha tha.", "Aur tumhara galat hua toh?", "Main bol dunga aapki testing validate kar raha tha."] }
  ];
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
  let cloudChannel = "team";
  let managerScene = null;
  let managerPart = 1;
  const variants = cast.map(() => Math.floor(castTurn / cast.length));
  const motion = matchMedia("(prefers-reduced-motion: reduce)");

  lounge.innerHTML = `
    <div class="party-lounge-copy">
      <span class="eyebrow">OFF DUTY. ON CLOUD NINE.</span>
      <h2 id="party-cloud-title">Today's forecast:<br><span>100% nonsense.</span></h2>
      <p id="party-lobby-status">A little team banter, a little brain buffering. Zero meeting invites.</p>
      <div class="party-channels" aria-label="Choose a joke channel"><button id="party-next" type="button" aria-pressed="true">Team banter</button><button id="party-meme-next" type="button" aria-pressed="false">Brain buffering</button></div>
      <div class="party-actions"><button id="party-chai" class="party-control" type="button">Deploy chai &#9749;</button><button id="party-pause" class="party-control" type="button" aria-pressed="false">Pause the clouds</button></div>
      <p id="party-chai-status" class="party-logline" role="status">Fictional jokes. Real chai cravings.</p>
    </div>
    <div class="party-cloud-stage" role="region" aria-roledescription="carousel" aria-labelledby="party-cloud-title">
      <span class="party-weather-sticker" aria-hidden="true">&#10022; chance of samosas</span>
      <div class="party-cloud-drift"><article id="party-cloud" class="party-cloud">
        <div class="party-cloud-top"><span class="party-channel"><i class="party-status-dot" aria-hidden="true"></i><span id="party-channel-label">LIVE FROM THE CHAI SERVER</span></span><span class="party-cloud-face" aria-hidden="true">&#9685; &#8255; &#9685;</span></div>
        <div id="party-cloud-content">
          <div id="party-team-slide"><p id="party-crew-joke" class="party-crew-joke"></p><span class="party-cloud-caption">Imaginary office sitcom. Real Friday energy.</span></div>
          <div id="party-meme-slide" hidden><span id="party-meme-language" class="party-cloud-language"></span><p id="party-meme-setup"></p><p id="party-meme-punch"></p><span id="party-meme-caption" class="party-cloud-caption"></span></div>
        </div>
        <button id="party-cloud-next" class="party-cloud-next" type="button">Another cloud <span aria-hidden="true">&#8594;</span></button>
      </article></div>
      <span class="party-cloud-signoff" aria-hidden="true">sent from my last brain cell &#8599;</span>
    </div>
    <p id="party-announcement" class="sr-only" role="status" aria-atomic="true"></p>`;
  const terminal = document.createElement("details");
  terminal.id = "party-console";
  terminal.className = "party-console";
  terminal.innerHTML = `
    <summary><span class="party-console-lights" aria-hidden="true"><i></i><i></i><i></i></span><span class="party-console-title">Keyur + Sudheendra<small>tiny window. big bakbak.</small></span><span class="party-console-toggle" aria-hidden="true">+</span></summary>
    <div class="party-console-body">
      <div class="party-console-status"><span id="party-manager-scene"></span><span id="party-manager-part"></span></div>
      <div id="party-manager-dialogue" class="party-dialogue" lang="hi-Latn">
        <article><span class="party-console-name">Keyur</span><p id="party-keyur-joke"></p></article>
        <article><span class="party-console-name">Sudheendra</span><p id="party-sudheendra-joke"></p></article>
      </div>
      <div class="party-console-actions"><button id="party-manager-pause" type="button" aria-pressed="false">Ruko zara</button><button id="party-manager-next" type="button">Aage bolo &#8594;</button></div>
      <p class="party-console-footnote">// fictional Hindi banter. hover to stop the dance.</p>
    </div>`;
  terminal.open = read("patchparty-comedy-mini-console") !== "closed";
  document.querySelector("[data-party-managers]").append(terminal);
  terminal.addEventListener("toggle", () => write("patchparty-comedy-mini-console", terminal.open ? "open" : "closed"));
  const $ = (selector) => document.querySelector(selector);
  function showCloud(channel, announce = false) {
    cloudChannel = channel;
    $("#party-team-slide").hidden = channel !== "team";
    $("#party-meme-slide").hidden = channel !== "meme";
    $("#party-next").setAttribute("aria-pressed", String(channel === "team"));
    $("#party-meme-next").setAttribute("aria-pressed", String(channel === "meme"));
    $("#party-channel-label").textContent = channel === "team" ? "LIVE FROM THE CHAI SERVER" : "THE MEME DEPARTMENT";
    const content = $("#party-cloud-content");
    content.getAnimations().forEach((animation) => animation.cancel());
    if (!paused && !motion.matches) content.animate([{ opacity: 0, transform: "translateX(26px)" }, { opacity: 1, transform: "translateX(0)" }], { duration: 500, easing: "ease-out" });
    if (announce) {
      $("#party-announcement").lang = channel === "team" ? "en" : $("#party-meme-punch").lang;
      $("#party-announcement").textContent = channel === "team" ? $("#party-crew-joke").textContent : `${$("#party-meme-setup").textContent} ${$("#party-meme-punch").textContent}`;
    }
  }
  function showPerson(index, announce = false) {
    const person = cast[index];
    selected = index;
    const line = person.lines[variants[index]++ % person.lines.length];
    $("#party-crew-joke").textContent = line;
    showCloud("team", announce);
  }
  function nextPerson(announce = false) {
    let index = castTurn++ % cast.length;
    if (index === selected) index = castTurn++ % cast.length;
    showPerson(index, announce);
    write("patchparty-comedy-cast", castTurn);
  }
  function nextManagers(announce = false) {
    if (!managerScene || managerPart === 1) {
      managerScene = managerScenes[managerTurn++ % managerScenes.length];
      managerPart = 0;
      write("patchparty-comedy-managers", managerTurn);
    } else managerPart = 1;
    $("#party-manager-scene").textContent = `// ${managerScene.title}`;
    $("#party-manager-part").textContent = `${managerPart + 1} / 2`;
    $("#party-keyur-joke").textContent = managerScene.lines[managerPart * 2];
    $("#party-sudheendra-joke").textContent = managerScene.lines[managerPart * 2 + 1];
    if (announce) {
      $("#party-announcement").lang = "hi-Latn";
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
    write("patchparty-comedy-memes", memeTurn);
    showCloud("meme", announce);
  }
  function syncPause() {
    const stopped = paused || motion.matches;
    document.body.classList.toggle("party-paused", stopped);
    $("#party-pause").setAttribute("aria-pressed", String(stopped));
    $("#party-pause").textContent = motion.matches ? "Reduced motion: on" : paused ? "Resume the clouds" : "Pause the clouds";
    $("#party-pause").disabled = motion.matches;
    $("#party-manager-pause").setAttribute("aria-pressed", String(stopped));
    $("#party-manager-pause").textContent = motion.matches ? "Motion off" : paused ? "Banter chalu karo" : "Ruko zara";
    $("#party-manager-pause").disabled = motion.matches;
    if (stopped) $("#party-cloud-content").getAnimations().forEach((animation) => animation.cancel());
  }
  function togglePause() {
    paused = !paused;
    write("patchparty-comedy-paused", paused ? "1" : "0");
    syncPause();
  }
  $("#party-pause").addEventListener("click", togglePause);
  $("#party-manager-pause").addEventListener("click", togglePause);
  motion.addEventListener("change", syncPause);
  $("#party-next").addEventListener("click", () => nextPerson(true));
  $("#party-manager-next").addEventListener("click", () => nextManagers(true));
  $("#party-meme-next").addEventListener("click", () => nextMeme(true));
  $("#party-cloud-next").addEventListener("click", () => cloudChannel === "team" ? nextPerson(true) : nextMeme(true));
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
    managerScene = null;
    nextManagers();
    $("#party-lobby-status").textContent = "Fresh lobby. Comedy cache cleared. New nonsense deployed.";
  });
  nextMeme();
  nextPerson();
  nextManagers();
  syncPause();
  document.body.classList.add("party-ready");
  setInterval(() => {
    if (paused || motion.matches || document.hidden || document.querySelector("dialog[open]") ||
      document.body.classList.contains("finish-still") || document.activeElement?.matches("input, textarea, select") ||
      lounge.matches(":hover, :focus-within") || terminal.matches(":hover, :focus-within")) return;
    if (cloudChannel === "team") nextMeme(); else nextPerson();
    nextManagers();
  }, 9000);
})();
