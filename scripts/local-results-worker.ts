import { createHandler } from "../supabase/functions/send-results/handler.ts";

type Options = Omit<Parameters<typeof createHandler>[0], "dispatchToken">;

export async function runLocalWorker(options: Options, checkOnly = false) {
  const fetcher = options.fetcher || fetch;
  if (
    !options.emailKey || !options.senderEmail || !options.serviceKey ||
    !/^https:\/\/[a-z0-9]{20}\.supabase\.co$/.test(options.serviceUrl)
  ) {
    return { status: "configuration-error" };
  }
  try {
    const account = await fetcher("https://api.brevo.com/v3/account", {
      headers: { "api-key": options.emailKey },
      signal: AbortSignal.timeout(15000),
    });
    if (!account.ok) {
      return {
        status: account.status === 401
          ? "brevo-access-blocked"
          : "brevo-unavailable",
      };
    }
    const details = await account.json();
    if (details.relay && !details.relay.enabled) {
      return { status: "transactional-sending-disabled" };
    }
    const senders = await fetcher("https://api.brevo.com/v3/senders", {
      headers: { "api-key": options.emailKey },
      signal: AbortSignal.timeout(15000),
    });
    if (!senders.ok) return { status: "sender-verification-unavailable" };
    const verified = await senders.json();
    if (
      !verified.senders?.some((sender: { email: string; active: boolean }) =>
        sender.active &&
        sender.email.toLowerCase() === options.senderEmail.toLowerCase()
      )
    ) {
      return { status: "sender-not-verified" };
    }
    if (checkOnly) return { status: "ready" };
    const dispatchToken = crypto.randomUUID();
    const handler = createHandler({ ...options, fetcher, dispatchToken });
    const response = await handler(
      new Request("https://localhost.invalid/send-results", {
        method: "POST",
        headers: { "X-Dispatch-Token": dispatchToken },
      }),
    );
    if (!response.ok) return { status: "dispatch-error" };
    const result = await response.json();
    return {
      status: ["idle", "sent", "retry", "failed"].includes(result.status)
        ? result.status as string
        : "dispatch-error",
    };
  } catch {
    return { status: "connection-error" };
  }
}

if (import.meta.main) {
  try {
    const input = await new Response(Deno.stdin.readable).json();
    const result = await runLocalWorker(
      input.options,
      input.checkOnly === true,
    );
    console.log(JSON.stringify(result));
    if (!["ready", "idle", "sent"].includes(result.status)) Deno.exit(1);
  } catch {
    console.log(JSON.stringify({ status: "configuration-error" }));
    Deno.exit(1);
  }
}
