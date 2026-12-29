import { runOutlookWorker } from "../scripts/outlook-results-worker.ts";

function assert(condition: unknown, message: string) {
  if (!condition) throw new Error(message);
}
const options = {
  serviceUrl: "https://abcdefghijklmnopqrst.supabase.co",
  serviceKey: "private-service-fixture",
  senderEmail: "sender@example.com",
};
const job = {
  roundId: "11111111-1111-4111-8111-111111111111",
  claimToken: "private-claim-fixture",
  recipient: "organizer@example.com",
  board: { published: true, endsAt: "2026-12-29T05:00:00Z", rows: [] },
  questions: [],
  players: [],
};

for (const state of ["offline", "unavailable", "ready"]) {
  Deno.test(`Outlook ${state} preflight never claims a report`, async () => {
    const result = await runOutlookWorker(
      options,
      () => Promise.resolve({ status: state }),
      true,
      (() => {
        throw new Error("Preflight must not access the database");
      }) as typeof fetch,
    );
    assert(
      result.status ===
        (state === "ready"
          ? "ready"
          : state === "offline"
          ? "outlook-offline"
          : "outlook-account-unavailable"),
      "Unexpected Outlook preflight state",
    );
  });
}

for (const outcome of ["accepted", "unavailable", "idle"]) {
  Deno.test(`Outlook ${outcome} uses the private queue without calling Brevo`, async () => {
    let submissions = 0;
    let completion: Record<string, unknown> | null = null;
    const fetcher: typeof fetch = (input, init) => {
      const url = String(input);
      assert(
        url.startsWith(options.serviceUrl),
        "Called an external email API",
      );
      if (url.endsWith("/quiz_email_claim")) {
        return Promise.resolve(
          Response.json(outcome === "idle" ? null : job),
        );
      }
      assert(url.endsWith("/quiz_email_complete"), "Unexpected database call");
      completion = JSON.parse(String(init?.body));
      return Promise.resolve(Response.json(null));
    };
    const result = await runOutlookWorker(
      options,
      (email) => {
        if (!email) return Promise.resolve({ status: "ready" });
        submissions++;
        assert(
          email.to[0].email === job.recipient &&
            email.headers.idempotencyKey === job.roundId &&
            email.attachment.length === 1,
          "Changed the report recipient, identity, or CSV",
        );
        assert(
          !JSON.stringify(email).includes(options.serviceKey) &&
            !JSON.stringify(email).includes(job.claimToken),
          "Private backend credentials reached the Outlook bridge",
        );
        return Promise.resolve({
          status: outcome,
          messageId: outcome === "accepted" ? "outlook:fixture" : undefined,
        });
      },
      false,
      fetcher,
    );
    const expected = outcome === "accepted"
      ? "sent"
      : outcome === "unavailable"
      ? "retry"
      : "idle";
    assert(result.status === expected, "Incorrect dispatch outcome");
    assert(
      submissions === (outcome === "idle" ? 0 : 1),
      "Incorrect send count",
    );
    if (outcome !== "idle") {
      assert(
        (completion as Record<string, unknown> | null)?.p_state === expected,
        "Queue acknowledgement did not match Outlook acceptance",
      );
    }
  });
}
