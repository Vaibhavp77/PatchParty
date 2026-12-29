// Browser-only transport fixture, injected by CDP; never loaded by the website.
(() => {
  const nativeFetch = window.fetch.bind(window);
  window.fixtureCalls = [];
  const id = "11111111-1111-4111-8111-111111111111";
  Object.defineProperty(window, "PATCHPARTY_CONFIG", {
    get: () => ({ supabaseUrl: "https://browser-fixture.supabase.co", supabaseKey: "sb_publishable_browser_fixture" }),
    set: () => {}
  });
  window.confirm = () => true;
  window.fetch = async (input, options) => {
    if (!String(input).includes("/rest/v1/rpc/")) return nativeFetch(input, options);
    const name = String(input).split("/").at(-1);
    window.fixtureCalls.push(name);
    const args = JSON.parse(options.body);
    const state = JSON.parse(localStorage.getItem("test-shared-state") || '{"phase":"lobby","answers":{},"joined":false,"emailRecipient":"manager@example.com"}');
    const questions = (await (await nativeFetch("./questions.json")).json()).slice(0, 10);
    const ended = state.endsAt && Date.now() >= Date.parse(state.endsAt);
    let result;
    if (name === "quiz_get_round") {
      result = {
        round: { id, status: ended ? "ended" : state.phase, joined: state.joined ? 1 : 0, capacity: 27, endsAt: state.endsAt, questions: state.phase === "lobby" ? [] : questions },
        player: state.joined && args.p_member_token ? { name: state.name, answers: state.answers, submittedAt: state.submittedAt } : null
      };
    } else if (name === "quiz_join_round") {
      if (!/^REDMOND\\sc-[a-z0-9][a-z0-9._-]*$/i.test(args.p_redmond_id || "")) {
        return new Response(JSON.stringify({ message: "Enter your Microsoft REDMOND ID." }), { status: 400 });
      }
      state.joined = true;
      state.name = args.p_name;
      state.redmondId = args.p_redmond_id;
      result = { memberToken: "22222222-2222-4222-8222-222222222222" };
    } else if (name === "quiz_admin_login") {
      if (args.p_password === "wrong") return new Response(JSON.stringify({ error: "That organizer password is not correct." }));
      state.adminValid = true;
      result = { token: "33333333-3333-4333-8333-333333333333" };
    } else if (name === "quiz_admin_status") {
      if (!state.adminValid || args.p_admin_token !== "33333333-3333-4333-8333-333333333333") {
        return new Response(JSON.stringify({ message: "Organizer session expired. Please sign in again." }), { status: 400 });
      }
      result = { usedIds: [], previousIds: [], rounds: [],
        email: { recipient: state.emailRecipient || null, enabled: Boolean(state.emailEnabled) },
        emailDelivery: state.emailDelivery || null };
    } else if (name === "quiz_admin_set_email" || name === "quiz_admin_queue_email") {
      if (!state.adminValid || args.p_admin_token !== "33333333-3333-4333-8333-333333333333") {
        return new Response(JSON.stringify({ message: "Organizer session expired. Please sign in again." }), { status: 400 });
      }
      if (name === "quiz_admin_set_email") state.emailRecipient = args.p_email;
      else state.emailDelivery = { roundId: id, status: "pending" };
      result = { status: state.emailDelivery?.status };
    } else if (name === "quiz_admin_logout") {
      state.adminValid = false;
      result = null;
    } else if (name === "quiz_admin_start_round") {
      state.phase = "active";
      state.endsAt = new Date(Date.now() + 180000).toISOString();
      result = { endsAt: state.endsAt };
    } else if (name === "quiz_save_answer") {
      await new Promise((resolve) => setTimeout(resolve, 200));
      state.answers[args.p_question_id] = args.p_choice;
      result = { saved: true };
    } else if (name === "quiz_submit_round") {
      state.submittedAt = new Date().toISOString();
      result = { submitted: true };
    } else if (name === "quiz_round_status") {
      result = { published: Boolean(ended), roundId: id, endsAt: state.endsAt };
    } else if (name === "quiz_leaderboard") {
      if (!state.adminValid || args.p_admin_token !== "33333333-3333-4333-8333-333333333333") {
        return new Response(JSON.stringify({ message: "Organizer session expired. Please sign in again." }), { status: 400 });
      }
      const rows = state.rows || [
        { rank: 1, name: state.name, redmondId: state.redmondId, score: 10, total: 10, answered: 10, submitted: true, elapsedMs: 39000 },
        { rank: 2, name: "=Spreadsheet Pal", redmondId: "REDMOND\\sc-sheet", score: 10, total: 10, answered: 10, submitted: true, elapsedMs: 51000 },
        { rank: 3, name: "Bronze Pal", redmondId: "REDMOND\\sc-bronze", score: 9, total: 10, answered: 9, submitted: true, elapsedMs: 20000 }
      ];
      result = {
        published: Boolean(ended), roundId: id, endsAt: state.endsAt, joined: rows.length,
        ...(ended ? { rows } : {})
      };
    } else if (name === "quiz_my_result") {
      result = { questions, answers: state.answers };
    } else {
      throw new Error(`Unexpected fixture RPC: ${name}`);
    }
    localStorage.setItem("test-shared-state", JSON.stringify(state));
    return new Response(JSON.stringify({ ...result, serverNow: new Date().toISOString() }), { status: 200 });
  };
})();
