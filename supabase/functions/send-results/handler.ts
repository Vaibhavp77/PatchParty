type Question = {
  id: string;
  category: string;
  prompt: string;
  options: string[];
  answer: number;
};
type Row = {
  rank: number;
  name: string;
  redmondId: string | null;
  score: number;
  total: number;
  answered: number;
  submitted: boolean;
  elapsedMs?: number;
  seconds?: number;
};
type Job = {
  roundId: string;
  claimToken: string;
  recipient: string;
  board: { published: boolean; endsAt: string; rows: Row[] };
  questions: Question[];
  players: {
    name: string;
    redmondId: string | null;
    answers: Record<string, number>;
  }[];
};
type Options = {
  dispatchToken: string;
  serviceUrl: string;
  serviceKey: string;
  emailKey: string;
  senderEmail: string;
  fetcher?: typeof fetch;
};

const escape = (value: unknown) =>
  String(value ?? "").replace(
    /[&<>"']/g,
    (c) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[
        c
      ]!,
  );
const csvCell = (value: unknown) => {
  let text = String(value ?? "");
  if (/^\s*[=+\-@]/.test(text)) text = "'" + text;
  return `"${text.replaceAll('"', '""')}"`;
};
const medal = (row: Row) => ["", "Gold", "Silver", "Bronze"][row.rank] || "";
const duration = (row: Row) => {
  const ms = Number.isFinite(row.elapsedMs)
    ? row.elapsedMs!
    : Number.isFinite(row.seconds)
    ? row.seconds! * 1000
    : null;
  return ms === null
    ? "Not recorded"
    : `${(ms / 1000).toFixed(3).replace(/\.?0+$/, "")}s`;
};
const rankingRule =
  "Ranked by highest score, then fastest time from the shared server start. Exact score-and-time ties share a rank and medal. Timeouts use the full 180 seconds.";

export function composeEmail(job: Job, senderEmail: string) {
  if (!job.board.published) throw new Error("Results are not ready.");
  const date = new Date(job.board.endsAt).toLocaleString("en-GB", {
    timeZone: "Asia/Kolkata",
  });
  const rows = job.board.rows;
  const average = rows.length
    ? (rows.reduce((sum, r) => sum + r.score, 0) / rows.length).toFixed(1)
    : "0.0";
  const completed = rows.filter((r) => r.submitted).length;
  const boardUrl =
    `https://vaibhavp77.github.io/PatchParty/leaderboard.html?round=${
      encodeURIComponent(job.roundId)
    }`;
  const summary =
    `${rows.length} participants | ${completed} final submissions | Average score: ${average}/10`;
  const textRows = rows.map((r) =>
    `${r.rank}. ${medal(r) ? medal(r) + " | " : ""}${r.name} (${
      r.redmondId || "ID not recorded"
    }) - ${r.score}/${r.total}; ${duration(r)}; ${r.answered}/10 answered; ${
      r.submitted ? "Submitted" : "Time expired"
    }`
  );
  const tableRows = rows.map((r) =>
    `<tr><td>${escape(r.rank)}</td><td>${medal(r)}</td><td>${
      escape(r.name)
    }</td><td>${escape(r.redmondId || "Not recorded")}</td><td>${
      escape(r.score)
    }/${escape(r.total)}</td><td>${duration(r)}</td><td>${
      escape(r.answered)
    }/10</td><td>${r.submitted ? "Submitted" : "Time expired"}</td></tr>`
  ).join("");
  const csvRows: unknown[][] = [[
    "Rank",
    "Medal",
    "Display name",
    "REDMOND ID",
    "Score",
    "Total",
    "Time taken",
    "Question",
    "Question ID",
    "Topic",
    "Question text",
    "Selected answer",
    "Correct answer",
    "Result",
  ]];
  for (const row of rows) {
    const player = job.players.find((p) => p.name === row.name);
    if (!player) continue;
    job.questions.forEach((q, index) => {
      const choice = player.answers[q.id];
      csvRows.push([
        row.rank,
        medal(row),
        player.name,
        player.redmondId || "Not recorded",
        row.score,
        row.total,
        duration(row),
        index + 1,
        q.id,
        q.category,
        q.prompt,
        choice === undefined ? "Not answered" : q.options[choice],
        q.options[q.answer],
        choice === undefined
          ? "Unanswered"
          : choice === q.answer
          ? "Correct"
          : "Incorrect",
      ]);
    });
  }
  const csv = "\ufeff" +
    csvRows.map((r) => r.map(csvCell).join(",")).join("\r\n");
  const content = btoa(
    Array.from(new TextEncoder().encode(csv), (b) => String.fromCharCode(b))
      .join(""),
  );
  return {
    sender: { email: senderEmail, name: "Patch Party" },
    to: [{ email: job.recipient }],
    subject: `Patch Party | ConfigMgr Quiz Results | ${date} IST`,
    textContent:
      `Hello,\n\nPlease find the results of our ConfigMgr/MECM team quiz, completed on ${date} IST.\n\n${summary}\n\n${
        textRows.join("\n") || "No participants registered."
      }\n\n${rankingRule}\n\nThe attached CSV includes every recorded answer, correct answer, and individual score. Saved answers from unfinished participants are included; unanswered questions score zero.\n\nOrganizer-only leaderboard: ${boardUrl}\nThe organizer password is required; participant IDs and results are not public.\n\nThank you,\nPatch Party`,
    htmlContent:
      `<!doctype html><html><body style="margin:0;background:#f5f3fb;font-family:Arial,sans-serif;color:#25223c"><div style="max-width:900px;margin:24px auto;background:white;padding:28px;border-radius:16px"><h1 style="color:#7356ed">Patch Party: Team Quiz Results</h1><p>Hello,</p><p>Please find the results of our <strong>ConfigMgr/MECM team quiz</strong>, completed on ${
        escape(date)
      } IST.</p><p style="padding:16px;background:#f1ecff;border-radius:10px"><strong>${
        escape(summary)
      }</strong></p><p>${rankingRule}</p><div style="overflow-x:auto"><table cellpadding="10" cellspacing="0" border="1" style="border-collapse:collapse;border-color:#e7e0f7;width:100%;text-align:left;font-size:13px"><thead style="background:#f1ecff"><tr><th>Rank</th><th>Medal</th><th>Teammate</th><th>REDMOND ID</th><th>Score</th><th>Time taken</th><th>Answered</th><th>Status</th></tr></thead><tbody>${
        tableRows || '<tr><td colspan="8">No participants registered.</td></tr>'
      }</tbody></table></div><p>The <strong>attached CSV</strong> includes every recorded answer, the correct answers, and individual scores. Saved answers from unfinished participants are included. Unanswered questions score zero.</p><p><a href="${
        escape(boardUrl)
      }" style="color:#7356ed">Open organizer-only leaderboard</a></p><p style="font-size:12px;color:#676378">The organizer password is required. Participant IDs and results are not public.</p><p>Thank you,<br><strong>Patch Party</strong></p></div></body></html>`,
    attachment: [{
      name: `patch-party-results-${job.roundId.slice(0, 8)}.csv`,
      content,
    }],
    headers: { idempotencyKey: job.roundId },
    tags: ["patch-party-results"],
  };
}

function matchesSecret(actual: string, expected: string) {
  if (!expected || actual.length !== expected.length) return false;
  let mismatch = 0;
  for (let i = 0; i < expected.length; i++) {
    mismatch |= actual.charCodeAt(i) ^ expected.charCodeAt(i);
  }
  return mismatch === 0;
}

export function createHandler(options: Options) {
  const fetcher = options.fetcher || fetch;
  async function rpc(name: string, args = {}) {
    const response = await fetcher(
      `${options.serviceUrl}/rest/v1/rpc/${name}`,
      {
        method: "POST",
        headers: {
          apikey: options.serviceKey,
          Authorization: `Bearer ${options.serviceKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(args),
        signal: AbortSignal.timeout(15000),
      },
    );
    if (!response.ok) {
      throw new Error(`Database operation failed (${response.status}).`);
    }
    return await response.json().catch(() => null);
  }
  async function complete(
    job: Job,
    state: string,
    messageId: string | null,
    error: string | null,
  ) {
    for (let attempt = 0; attempt < 3; attempt++) {
      try {
        await rpc("quiz_email_complete", {
          p_round_id: job.roundId,
          p_claim_token: job.claimToken,
          p_state: state,
          p_message_id: messageId,
          p_error: error,
        });
        return;
      } catch {
        if (attempt === 2) throw new Error("Delivery acknowledgement failed.");
      }
    }
  }
  return async (request: Request): Promise<Response> => {
    if (request.method !== "POST") {
      return new Response("Method not allowed", { status: 405 });
    }
    if (
      !matchesSecret(
        request.headers.get("X-Dispatch-Token") || "",
        options.dispatchToken,
      )
    ) {
      return new Response("Unauthorized", { status: 401 });
    }
    if (
      !options.emailKey || !options.senderEmail || !options.serviceUrl ||
      !options.serviceKey
    ) {
      return new Response("Email service is not connected", { status: 503 });
    }
    try {
      const job = await rpc("quiz_email_claim") as Job | null;
      if (!job) return Response.json({ status: "idle" });
      let response: Response;
      try {
        response = await fetcher("https://api.brevo.com/v3/smtp/email", {
          method: "POST",
          headers: {
            "api-key": options.emailKey,
            "Content-Type": "application/json",
          },
          body: JSON.stringify(composeEmail(job, options.senderEmail)),
          signal: AbortSignal.timeout(20000),
        });
      } catch {
        await complete(
          job,
          "retry",
          null,
          "Email service connection interrupted.",
        );
        return Response.json({ status: "retry" });
      }
      const result = await response.json().catch(() => ({}));
      if (
        (response.ok && result.messageId) ||
        result.code === "duplicate_parameter"
      ) {
        await complete(
          job,
          "sent",
          result.messageId || "provider-deduplicated",
          null,
        );
        return Response.json({ status: "sent" });
      }
      const state = response.status === 429 || response.status >= 500
        ? "retry"
        : "failed";
      await complete(
        job,
        state,
        null,
        `Email service rejected the request (${response.status}).`,
      );
      return Response.json({ status: state });
    } catch {
      return new Response("Email dispatch could not be completed", {
        status: 500,
      });
    }
  };
}
