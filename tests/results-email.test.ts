import {
  composeEmail,
  createHandler,
} from "../supabase/functions/send-results/handler.ts";

function assert(condition: unknown, message: string) {
  if (!condition) throw new Error(message);
}
const job: Parameters<typeof composeEmail>[0] = {
  roundId: "11111111-1111-4111-8111-111111111111",
  claimToken: "22222222-2222-4222-8222-222222222222",
  recipient: "manager@example.com",
  board: {
    published: true,
    endsAt: "2026-12-29T05:00:00Z",
    rows: [
      {
        rank: 1,
        name: "<b>Test Pal</b>",
        score: 1,
        total: 10,
        answered: 1,
        submitted: true,
        elapsedMs: 39452,
      },
      {
        rank: 2,
        name: "=Spreadsheet",
        score: 0,
        total: 10,
        answered: 0,
        submitted: false,
        elapsedMs: 180000,
      },
    ],
  },
  questions: [{
    id: "q01",
    category: "ConfigMgr",
    prompt: "Chai or policy?",
    options: ["Policy café", "Chai", "Both", "None"],
    answer: 0,
  }],
  players: [
    {
      name: "<b>Test Pal</b>",
      answers: { q01: 0 },
    },
    { name: "=Spreadsheet", answers: {} },
  ],
};
const options = {
  dispatchToken: "private-test-dispatch",
  serviceUrl: "https://fixture.supabase.co",
  serviceKey: "private-test-service",
  emailKey: "private-test-email",
  senderEmail: "sender@example.com",
};
const request = () =>
  new Request("https://fixture.example/send-results", {
    method: "POST",
    headers: { "X-Dispatch-Token": options.dispatchToken },
  });

Deno.test("Results email contains a professional summary and all recorded answers in a Unicode CSV", () => {
  const mail = composeEmail(job, options.senderEmail);
  assert(mail.to[0].email === job.recipient, "Wrong recipient");
  assert(
    mail.htmlContent.includes("Average score: 0.5/10") &&
      mail.textContent.includes("Time expired"),
    "Missing real summary",
  );
  assert(
    mail.htmlContent.includes("&lt;b&gt;Test Pal&lt;/b&gt;") &&
      !mail.htmlContent.includes("<b>Test Pal</b>"),
    "Unescaped participant name",
  );
  const csv = new TextDecoder().decode(
    Uint8Array.from(atob(mail.attachment[0].content), (c) => c.charCodeAt(0)),
  );
  assert(
    csv.includes("Test Pal") && csv.includes("Policy café") &&
      csv.includes("Not answered"),
    "Missing answer records or Unicode",
  );
  assert(csv.includes('"\'=Spreadsheet"'), "CSV formula was not escaped");
  assert(
    mail.headers.idempotencyKey === job.roundId,
    "Retries need a stable idempotency key",
  );
  assert(
    !mail.htmlContent.includes(job.claimToken),
    "Internal capability leaked",
  );
  assert(
    mail.textContent.includes("Gold |") &&
      mail.htmlContent.includes("39.452s") &&
      mail.htmlContent.includes("180s") &&
      csv.includes('"Medal"') && csv.includes('"Time taken"') &&
      csv.includes('"Gold"') && csv.includes('"39.452s"') &&
      mail.textContent.includes("Exact score-and-time ties share a rank"),
    "Medals, precise times, or score-first ranking rules are missing",
  );
});

Deno.test("Email and its CSV never expose workplace IDs from legacy payloads", () => {
  const legacy = {
    ...job,
    board: {
      ...job.board,
      rows: job.board.rows.map((row) => ({
        ...row,
        redmondId: "REDMOND\\sc-legacy-hidden",
      })),
    },
    players: job.players.map((player) => ({
      ...player,
      redmondId: "REDMOND\\sc-legacy-hidden",
    })),
  };
  const mail = composeEmail(legacy, options.senderEmail);
  const csv = new TextDecoder().decode(
    Uint8Array.from(atob(mail.attachment[0].content), (c) => c.charCodeAt(0)),
  );
  assert(
    !/REDMOND|sc-legacy-hidden/.test(
      mail.htmlContent + mail.textContent + csv,
    ),
    "Removed workplace IDs reached an email or CSV",
  );
});

Deno.test("Email keeps shared medals and uses leaderboard order in its answer CSV", () => {
  const mail = composeEmail({
    ...job,
    board: {
      ...job.board,
      rows: job.board.rows.map((row) => ({
        ...row,
        rank: 1,
        elapsedMs: 39000,
      })),
    },
    players: [...job.players].reverse(),
  }, options.senderEmail);
  const csv = new TextDecoder().decode(
    Uint8Array.from(atob(mail.attachment[0].content), (c) => c.charCodeAt(0)),
  );
  assert(
    mail.textContent.match(/Gold \|/g)?.length === 2 &&
      csv.indexOf("<b>Test Pal</b>") < csv.indexOf("=Spreadsheet"),
    "Exact ties must retain shared medals and server leaderboard order",
  );
});

Deno.test("Legacy email payloads report missing timing honestly and retain seconds when available", () => {
  const mail = composeEmail({
    ...job,
    board: {
      ...job.board,
      rows: job.board.rows.map((row, i) => ({
        ...row,
        elapsedMs: undefined,
        ...(i === 0 ? { seconds: 39 } : {}),
      })),
    },
  }, options.senderEmail);
  assert(
    mail.htmlContent.includes("39s") &&
      mail.htmlContent.includes("Not recorded"),
    "Legacy timing must not invent a zero-second finish",
  );
});

Deno.test("An unpublished round cannot be composed into an email", () => {
  let rejected = false;
  try {
    composeEmail(
      { ...job, board: { ...job.board, published: false } },
      options.senderEmail,
    );
  } catch {
    rejected = true;
  }
  assert(rejected, "Email drafted before the deadline");
});

Deno.test("Public or forged dispatch requests cannot read results or send mail", async () => {
  let calls = 0;
  const handler = createHandler({
    ...options,
    fetcher: (() => {
      calls++;
      throw new Error("Unexpected network");
    }) as typeof fetch,
  });
  const response = await handler(
    new Request("https://fixture.example/send-results", { method: "POST" }),
  );
  assert(
    response.status === 401 && calls === 0,
    "Unauthenticated dispatch was accepted",
  );
});

Deno.test("Missing mail configuration does not claim a delivery or pretend mail was sent", async () => {
  let calls = 0;
  const handler = createHandler({
    ...options,
    emailKey: "",
    fetcher: (() => {
      calls++;
      throw new Error("Unexpected network");
    }) as typeof fetch,
  });
  const response = await handler(request());
  assert(
    response.status === 503 && calls === 0,
    "Unconfigured email claimed a job",
  );
});

for (
  const outcome of [
    "sent",
    "duplicate",
    "retry",
    "failed",
    "interrupted",
    "idle",
  ] as const
) {
  Deno.test(`Email worker handles ${outcome} without exposing records`, async () => {
    let mailCalls = 0;
    let completion: Record<string, unknown> | null = null;
    const fetcher: typeof fetch = (input, init) => {
      const url = String(input);
      if (url.endsWith("/quiz_email_claim")) {
        return Promise.resolve(Response.json(outcome === "idle" ? null : job));
      }
      if (url.endsWith("/quiz_email_complete")) {
        completion = JSON.parse(String(init?.body));
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      assert(
        url === "https://api.brevo.com/v3/smtp/email",
        "Unexpected email destination",
      );
      mailCalls++;
      const body = JSON.parse(String(init?.body));
      assert(
        body.to[0].email === job.recipient &&
          body.headers.idempotencyKey === job.roundId,
        "Wrong recipient or idempotency",
      );
      if (outcome === "interrupted") {
        return Promise.reject(new Error("Connection interrupted"));
      }
      if (outcome === "duplicate") {
        return Promise.resolve(
          Response.json({ code: "duplicate_parameter" }, { status: 400 }),
        );
      }
      if (outcome === "retry") {
        return Promise.resolve(Response.json({}, { status: 429 }));
      }
      if (outcome === "failed") {
        return Promise.resolve(Response.json({}, { status: 400 }));
      }
      return Promise.resolve(
        Response.json({ messageId: "test-message" }, { status: 201 }),
      );
    };
    const response = await createHandler({ ...options, fetcher })(request());
    const body = await response.json();
    const expected = outcome === "duplicate"
      ? "sent"
      : outcome === "interrupted"
      ? "retry"
      : outcome;
    assert(
      body.status === expected && mailCalls === (outcome === "idle" ? 0 : 1),
      "Wrong worker outcome",
    );
    if (outcome !== "idle") {
      assert(
        (completion as Record<string, unknown> | null)?.p_state === expected,
        "Missing delivery acknowledgement",
      );
    }
    assert(
      !JSON.stringify(body).includes(job.recipient),
      "Dispatch endpoint exposed private results",
    );
  });
}

Deno.test("Retrying a database acknowledgement never resends the email", async () => {
  let mailCalls = 0;
  let acknowledgements = 0;
  const fetcher: typeof fetch = (input) => {
    const url = String(input);
    if (url.endsWith("/quiz_email_claim")) {
      return Promise.resolve(Response.json(job));
    }
    if (url.endsWith("/quiz_email_complete")) {
      acknowledgements++;
      return Promise.resolve(
        acknowledgements === 1
          ? new Response("", { status: 500 })
          : Response.json(null),
      );
    }
    mailCalls++;
    return Promise.resolve(
      Response.json({ messageId: "accepted-once" }, { status: 201 }),
    );
  };
  const response = await createHandler({ ...options, fetcher })(request());
  assert(
    (await response.json()).status === "sent" && mailCalls === 1 &&
      acknowledgements === 2,
    "Mail was resent during acknowledgement retry",
  );
});
