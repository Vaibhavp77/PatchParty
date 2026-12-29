# Patch Party

A lively ConfigMgr/MECM team quiz: **480 easy questions**, ten per round, one shared three-minute countdown, and a separate team leaderboard. Colorful visuals and brief celebrations keep it light. A supplied thank-you meme appears only on the finish page after the shared deadline. Celebrations respect reduced-motion preferences.

The website is static HTML/CSS/JavaScript on **GitHub Pages**. Shared answers and authoritative deadlines use **Supabase Free** PostgreSQL. No Azure subscription, paid workers, Edge Functions, or scheduled jobs are required. Shared play does not work until a Supabase project is connected.

## Connect Supabase

1. Create a **Free** project in your own [Supabase dashboard](https://supabase.com/dashboard). Do not choose a paid plan.
2. In its SQL Editor, run the contents of `supabase/setup.sql`. Running it again preserves existing rounds.
3. In a separate SQL Editor query, choose your private organizer password:

   ```sql
   select public.quiz_set_organizer_password('REPLACE-WITH-YOUR-OWN-PRIVATE-PASSWORD');
   ```

   Use at least 16 characters, at most 72 UTF-8 bytes. Do not commit the password or share that query. Changing the password revokes existing organizer sessions.

4. From the project's Connect/API settings, copy its **Project URL** and **publishable key** (or legacy **anon** key) into `supabase-config.js`:

   ```javascript
   window.PATCHPARTY_CONFIG = {
     supabaseUrl: "https://YOUR-PROJECT.supabase.co",
     supabaseKey: "YOUR-PUBLIC-PUBLISHABLE-OR-ANON-KEY"
   };
   ```

   These two browser-facing values are intended to be public. **Never use a service-role key, secret key, database password, or personal access token.** The app rejects service-role/secret configuration.

5. Commit that public configuration and deploy the static site. Practice is available even without a connection; the page explicitly states when shared results are not being collected.

The SQL exposes only the quiz RPCs. Tables live in a private schema with RLS enabled and no anonymous/authenticated direct access. Do not add that schema to the exposed API schemas or grant clients direct table access.

## Deploy with GitHub Pages

Push to GitHub, then select **Settings > Pages > Deploy from a branch > main > / (root)**. `.nojekyll` serves the root website without a build. GitHub supplies the deployed URL.

GitHub Pages is free for public repositories on GitHub Free. Private-repository availability and website visibility depend on the account's plan and enterprise policies. Supabase Free has usage limits and inactive projects can pause; check the dashboard before a session. No paid upgrade is needed for this implementation.

Use an HTTP server such as VS Code Live Server to preview locally. Opening the HTML directly as a file can block question-bank loading.

## Friday playbook

1. Open **Organizer controls**, sign in, and select **Create a new lobby**. It replaces all ten prior questions for everyone, avoiding previously used IDs until the bank is exhausted.
2. Share the main page link. Up to 27 people join with a display name followed by a **required Microsoft REDMOND ID**, such as `REDMOND\sc-youralias`. The gray `REDMOND\sc-*******` placeholder is only an example, not a default value. IDs are format-checked, recorded privately, and unique per round (case-insensitive).
3. Once the crew joins, select **Start the 3-minute round**. There is one server deadline; late arrivals receive only the remaining time. A running round cannot be replaced.
4. Every selected answer saves before navigation is enabled. **Finish my answers** freezes that player's picks and opens `finish.html?round=ROUND-ID`: only a waiting countdown, with no scores, answers, or meme before the deadline. Reloading preserves the round-specific waiting screen.
5. At the deadline, the database stops accepting answers. Open quizzes also redirect to the finish page. It shows a funny thank-you and the organizer-supplied picture only after the server confirms completion. The public finish-status RPC returns only the round ID, deadline, completion flag, and server time: no names, IDs, scores, or answers.
6. **Only a password-authenticated organizer** can open the leaderboard, view names, REDMOND IDs, ranks, scores, number answered and finish status, or download the CSV. A direct leaderboard URL shows organizer sign-in. The backend checks the organizer session on every results request, including archived rounds. Signing out or session expiry removes displayed results. Equal scores share a rank; unanswered questions score zero. Closed tabs contribute their already-saved answers.

Create a new lobby each Friday; starting a round is deliberately an organizer action, not an unattended weekly timer. Old round-specific leaderboards remain available to authenticated organizers after refresh. Nothing automatically emails a manager; the manager signs in to use the leaderboard or CSV.

Display names and REDMOND IDs are self-entered, not Microsoft single sign-on or directory-verified identities. Historical registrations made before the ID requirement remain intact and show **Not recorded** to the organizer. New registrations cannot omit the ID. Participant resume tokens are stored in that browser's local storage; clearing storage or changing browsers loses self-service resume/review. Organizer sessions last eight hours and are stored only in the tab's session storage. This is a friendly learning game, not a secure examination: the static question bank includes learning answer keys.

## Question coverage

The original 360 questions are preserved. They include the following eight areas, with 35 questions each added to the original 80:

| Area | Examples |
|---|---|
| Software Update Management | ADRs, update groups/packages, scan cycles, deadlines, logs |
| OSD | PXE, Windows PE, images, task sequences, drivers, USMT |
| Application Management | Deployment types, requirements, dependencies, detection, supersedence |
| Core Infrastructure | Site roles, discovery, boundaries, SQL Server, recovery |
| Endpoint Protection | Antimalware policies, Defender, scans, firewall, protection status |
| Device Compliance | Configuration items, baselines, rules, evaluation, remediation |
| MECM Console | Workspaces, reports, RBAC, CMPivot, remote support, co-management |
| Client and Content Management | Client health/settings, inventory, distribution points, logs |

Another 120 questions add BitLocker Management, ClientFX (client installation, uninstallation, health, policy, and troubleshooting), Task Sequences, Microsoft 365 Apps (Office 365), and Third-party Applications with 20 questions each, plus Co-management and Reporting/Monitoring with 10 each. Practice randomly samples ten distinct topic areas from all 15. Answer choices are rotated consistently before shared rounds are created.

## Files and verification

| File | Purpose |
|---|---|
| `index.html`, `shared-quiz.js` | Lobby, organizer controls, shared quiz, practice |
| `leaderboard.html`, `leaderboard.js` | Organizer sign-in, private team results and REDMOND IDs, CSV |
| `finish.html`, `finish.js` | Timer-only wait followed by a server-confirmed thank-you |
| `assets/thank-you/thank-you-dog.jpg` | Thank-you dog meme selected by the organizer, hosted locally |
| `shared-api.js`, `supabase-config.js` | PostgREST RPC transport and public project settings |
| `supabase/setup.sql` | Private tables, server deadline, scoring, organizer/player RPCs |
| `questions.json` | All 480 authored questions |
| `styles.css`, `wwwroot/styles.css`, `wwwroot/favicon.svg` | Responsive visual design |

```powershell
.\tests\question-bank.ps1
.\tests\shared-browser.ps1
.\tests\shared-database.ps1 -PostgresBin 'C:\path\to\pgsql\bin'
```

Browser tests use installed Chrome/Edge, a temporary loopback static server under `/PatchParty/`, and a test-only transport fixture injected through CDP. They exercise practice without configuration, required-ID registration, organizer start, save-before-navigation, timer-only finish, private leaderboard authentication/revocation, escaped names, CSV, and mobile layouts. Database tests also verify anonymous and forged-token denial, ID validation, and removal of the legacy public-results API. No fake scores are loaded by production pages.

Database tests require PostgreSQL with `pgcrypto`. They start an isolated loopback test cluster, apply the schema twice, and verify 27-player capacity, server-enforced timing, hidden early results, late-write rejection, scoring, saved incomplete answers, restricted table access, session revocation, and archived leaderboards. They do not connect to your Supabase project.

## Optional original server edition

The earlier ASP.NET Core edition remains in `Program.cs`, `PatchParty.csproj`, and `wwwroot`. It uses invite codes, local data, and optional SMTP reporting; it is **not** executed by GitHub Pages and does not implement the newer Supabase leaderboard.

With the .NET 9 SDK:

```powershell
dotnet run --urls http://localhost:5187
dotnet publish -c Release -o .\publish
```

The project publishes `questions.json` and deployable `data` files, excluding generated organizer passwords, data-protection keys, and temporary files. Actual runtime data is ignored by Git; only `data/.gitkeep` is tracked. Never commit answer data, invitation codes, or passwords.

If hosted on App Service later, the optional server uses persistent `$HOME/data/patchparty`, or `PATCHPARTY_DATA_DIR`. On Azure it seeds missing files from the published data folder without replacing runtime files. This is unrelated to the free static deployment.
