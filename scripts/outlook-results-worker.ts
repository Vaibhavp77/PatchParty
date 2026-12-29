import {
  composeEmail,
  createHandler,
} from "../supabase/functions/send-results/handler.ts";

type Email = ReturnType<typeof composeEmail>;
type OutlookResult = { status: string; messageId?: string };
type Options = {
  serviceUrl: string;
  serviceKey: string;
  senderEmail: string;
};
type Outlook = (email?: Email) => Promise<OutlookResult>;

export async function runOutlookWorker(
  options: Options,
  outlook: Outlook,
  checkOnly = false,
  fetcher: typeof fetch = fetch,
) {
  if (
    !options.senderEmail || !options.serviceKey ||
    !/^https:\/\/[a-z0-9]{20}\.supabase\.co$/.test(options.serviceUrl)
  ) return { status: "configuration-error" };
  try {
    const readiness = await outlook();
    if (readiness.status !== "ready") {
      return {
        status: readiness.status === "offline"
          ? "outlook-offline"
          : "outlook-account-unavailable",
      };
    }
    if (checkOnly) return { status: "ready" };
    const transport: typeof fetch = async (input, init) => {
      if (String(input) !== "https://api.brevo.com/v3/smtp/email") {
        return await fetcher(input, init);
      }
      const email = JSON.parse(String(init?.body)) as Email;
      const result = await outlook(email);
      return result.status === "accepted" && result.messageId
        ? Response.json({ messageId: result.messageId }, { status: 201 })
        : Response.json({}, { status: 503 });
    };
    const dispatchToken = crypto.randomUUID();
    const handler = createHandler({
      ...options,
      dispatchToken,
      emailKey: "local-outlook-transport",
      fetcher: transport,
    });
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
    return { status: "outlook-error" };
  }
}

if (import.meta.main) {
  try {
    const input = await new Response(Deno.stdin.readable).json();
    const outlook: Outlook = async (email) => {
      const child = new Deno.Command(input.powerShellPath, {
        args: [
          "-NoLogo",
          "-NoProfile",
          "-NonInteractive",
          "-ExecutionPolicy",
          "Bypass",
          "-File",
          input.outlookScript,
          "-SenderEmail",
          input.options.senderEmail,
        ],
        stdin: "piped",
        stdout: "piped",
        stderr: "null",
      }).spawn();
      const writer = child.stdin.getWriter();
      await writer.write(
        new TextEncoder().encode(JSON.stringify(email ?? null)),
      );
      await writer.close();
      const output = await child.output();
      if (!output.success) return { status: "unavailable" };
      return JSON.parse(new TextDecoder().decode(output.stdout));
    };
    const result = await runOutlookWorker(
      input.options,
      outlook,
      input.checkOnly === true,
    );
    console.log(JSON.stringify(result));
    if (!["ready", "idle", "sent"].includes(result.status)) Deno.exit(1);
  } catch {
    console.log(JSON.stringify({ status: "configuration-error" }));
    Deno.exit(1);
  }
}
