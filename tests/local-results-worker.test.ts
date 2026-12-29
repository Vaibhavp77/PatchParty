import { runLocalWorker } from "../scripts/local-results-worker.ts";

function assert(condition: unknown, message: string) {
  if (!condition) throw new Error(message);
}

const options = {
  serviceUrl: "https://abcdefghijklmnopqrst.supabase.co",
  serviceKey: "test-service-secret",
  senderEmail: "sender@example.com",
  emailKey: "test-brevo-secret",
};

for (
  const scenario of [
    "blocked",
    "unavailable",
    "disabled",
    "unverified",
    "sender-check-failed",
    "ready",
    "idle",
  ]
) {
  Deno.test(`Local sender checks access before claiming results: ${scenario}`, async () => {
    let claims = 0;
    const fetcher: typeof fetch = (input) => {
      const url = String(input);
      if (url.endsWith("/account")) {
        if (scenario === "blocked") {
          return Promise.resolve(new Response("", { status: 401 }));
        }
        if (scenario === "unavailable") {
          return Promise.reject(new Error("Network unavailable"));
        }
        return Promise.resolve(
          Response.json({ relay: { enabled: scenario !== "disabled" } }),
        );
      }
      if (url.endsWith("/senders")) {
        if (scenario === "sender-check-failed") {
          return Promise.resolve(new Response("", { status: 503 }));
        }
        return Promise.resolve(
          Response.json({
            senders: [{
              email: options.senderEmail.toUpperCase(),
              active: scenario !== "unverified",
            }],
          }),
        );
      }
      assert(
        url.endsWith("/quiz_email_claim"),
        "Unexpected network destination",
      );
      claims++;
      return Promise.resolve(Response.json(null));
    };
    const result = await runLocalWorker(
      { ...options, fetcher },
      scenario === "ready",
    );
    const expected: Record<string, string> = {
      blocked: "brevo-access-blocked",
      unavailable: "connection-error",
      disabled: "transactional-sending-disabled",
      unverified: "sender-not-verified",
      "sender-check-failed": "sender-verification-unavailable",
      ready: "ready",
      idle: "idle",
    };
    assert(result.status === expected[scenario], "Unexpected preflight result");
    assert(
      claims === (scenario === "idle" ? 1 : 0),
      "Claimed before verification",
    );
    assert(
      !JSON.stringify(result).includes(options.emailKey) &&
        !JSON.stringify(result).includes(options.serviceKey),
      "Worker status leaked a credential",
    );
  });
}

Deno.test("Local sender rejects invalid service configuration without network access", async () => {
  const result = await runLocalWorker({
    ...options,
    serviceUrl: "https://untrusted.example",
    fetcher: (() => {
      throw new Error("Unexpected request");
    }) as typeof fetch,
  });
  assert(
    result.status === "configuration-error",
    "Invalid service URL accepted",
  );
});

Deno.test("Local sender delivers through the existing private queue and acknowledges once", async () => {
  const roundId = "11111111-1111-4111-8111-111111111111";
  let deliveries = 0;
  let acknowledgements = 0;
  const fetcher: typeof fetch = (input, init) => {
    const url = String(input);
    if (url.endsWith("/account")) {
      return Promise.resolve(Response.json({ relay: { enabled: true } }));
    }
    if (url.endsWith("/senders")) {
      return Promise.resolve(
        Response.json({
          senders: [{ email: options.senderEmail, active: true }],
        }),
      );
    }
    if (url.endsWith("/quiz_email_claim")) {
      assert(
        new Headers(init?.headers).get("apikey") === options.serviceKey,
        "Missing private queue authorization",
      );
      return Promise.resolve(
        Response.json({
          roundId,
          claimToken: "private-claim",
          recipient: "organizer@example.com",
          board: { published: true, endsAt: "2026-12-29T05:00:00Z", rows: [] },
          questions: [],
          players: [],
        }),
      );
    }
    if (url === "https://api.brevo.com/v3/smtp/email") {
      deliveries++;
      const body = JSON.parse(String(init?.body));
      assert(
        body.to[0].email === "organizer@example.com" &&
          body.headers.idempotencyKey === roundId,
        "Report destination or duplicate protection changed",
      );
      assert(
        !new Headers(init?.headers).has("Authorization"),
        "Database service authorization leaked to the email provider",
      );
      return Promise.resolve(
        Response.json({ messageId: "accepted-local-report" }, { status: 201 }),
      );
    }
    assert(url.endsWith("/quiz_email_complete"), "Unexpected request");
    const completion = JSON.parse(String(init?.body));
    assert(completion.p_state === "sent", "Delivery was not acknowledged");
    acknowledgements++;
    return Promise.resolve(Response.json(null));
  };
  const result = await runLocalWorker({ ...options, fetcher });
  assert(
    result.status === "sent" && deliveries === 1 && acknowledgements === 1,
    "Local report was not delivered exactly once",
  );
});
