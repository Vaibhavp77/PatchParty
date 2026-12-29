import { createHandler } from "./handler.ts";

Deno.serve(createHandler({
  dispatchToken: Deno.env.get("RESULTS_DISPATCH_TOKEN") || "",
  serviceUrl: Deno.env.get("SUPABASE_URL") || "",
  serviceKey: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "",
  emailKey: Deno.env.get("BREVO_API_KEY") || "",
  senderEmail: Deno.env.get("RESULTS_SENDER_EMAIL") || "",
}));
