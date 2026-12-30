# Patch Party

A lively ConfigMgr/MECM team quiz: **480 easy questions**, ten per round, **15 seconds per question**, and a separate team leaderboard. Colorful visuals and brief celebrations keep it light. A supplied thank-you meme appears only on the finish page after the shared deadline. Celebrations respect reduced-motion preferences.

The website is static HTML/CSS/JavaScript on **GitHub Pages**. Shared answers and authoritative deadlines use **Supabase Free** PostgreSQL. Optional automatic results email uses a Supabase Edge Function, a database cron job, and Brevo Free. No Azure subscription or paid upgrade is required. Shared play does not work until a Supabase project is connected.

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
2. Share the main page link. Up to 27 people join with **just a display name**. Names must be distinct within the round (case-insensitive). No workplace ID is requested or required.
3. Once the crew joins, select **Start round · 15s per question**. Each player's current question has its own server-enforced 15-second deadline. Players may move ahead early after saving an answer; moving ahead or timing out locks that question. Expiry automatically opens the next question, with unanswered questions worth zero. Reloading, closing the dialog, or leaving a tab inactive never resets or pauses a timer. The shared start and a maximum 150-second publication window remain; late arrivals receive only the remaining round time. A running round cannot be replaced.
4. Every selected answer saves before manual navigation is enabled. **Finish my answers** on the last question freezes that player's picks; the last question's expiry also ends their quiz. Either opens `finish.html?round=ROUND-ID`: only a waiting countdown, with no scores, answers, or meme before the publication deadline. Reloading preserves the round-specific waiting screen. Practice remains an untimed warm-up, separate from the live quiz.
5. At the deadline, the database stops accepting answers. Open quizzes also redirect to the finish page. It shows a funny thank-you and the organizer-supplied picture only after the server confirms completion. The public finish-status RPC returns only the round ID, deadline, completion flag, and server time: no names, IDs, scores, or answers.
6. **Only a password-authenticated organizer** can open the leaderboard, view names, ranks, scores, time taken, number answered and finish status, or download the CSV. A direct leaderboard URL shows organizer sign-in. The backend checks the organizer session on every results request, including archived rounds. Signing out or session expiry removes displayed results and the winner podium. Highest score wins; equal scores are ordered by fastest server-recorded time from the shared start, to the millisecond. Exact score-and-time ties share a rank and medal. Gold, silver and bronze go to the first three rank groups, with a pausable glow that respects reduced-motion preferences. Unanswered questions score zero. Closed tabs contribute their already-saved answers and players who never click Finish remain medal-eligible with the full round duration (150 seconds for new rounds). Archived three-minute rounds retain their original timing and results. The leaderboard CSV and results email include the same ranks, medals and times.

Create a new lobby each Friday; starting a round is deliberately an organizer action, not an unattended weekly timer. Old round-specific leaderboards remain available to authenticated organizers after refresh. When email is connected, the manager also receives a private results email after the deadline.

Display names are self-entered, not Microsoft single sign-on or directory-verified identities. Historical registrations and answers remain intact, but workplace IDs are never included in leaderboard responses, email jobs, or exports. Participant resume tokens are stored in that browser's local storage; clearing storage or changing browsers loses self-service resume/review. Organizer sessions last eight hours and are stored only in the tab's session storage. This is a friendly learning game, not a secure examination: the static question bank includes learning answer keys.

## Team comedy lounge

Only the home page loads `party-lounge.js` and `party-lounge.css`. The reference roster selects one-at-a-time fictional jokes; it is never rendered as a name list, chips, or individual profile panels. A sliding cloud carousel alternates teammate banter and original English, Hindi, and Hinglish memes. A small, gently dancing coding window sits inside the hero artwork, showing each four-turn Hindi manager scene in two readable parts rather than occupying a full-width row.

Creating a fresh lobby dispatches `patchparty:lobby`, refreshing banter without changing quiz data. Manager replies and cloud channels rotate every nine seconds of idle autoplay. Rotation pauses for open dialogs, form editing, hover/focus, hidden tabs, manual pause, and reduced motion. The window and cloud have synchronized pause controls, and motion stops on hover/focus for reading. Pause and collapse preferences are local; storage restrictions do not stop the interactions. Neither window nor cloud is fixed or sticky. All artwork and comedy are local, without external meme services or joke APIs.

`page-experience.css` provides distinct purple/pastel layouts rather than repeating the lounge: a home hype meter and interactive topic chips, a waiting-page decompression lab, a stampable thank-you break pass, and an organizer-only results explorer. `page-experience.js` keeps the playful interactions local and separate from authoritative answers and deadlines. Leaderboard search preserves server ranks and filters only the view; CSV exports still contain the full round. Signing out or losing access clears results and search state.

## Automatic manager email

Results use the recipient already saved in the private database, never in source or public configuration. **Organizer controls** contains no email button, recipient editor, or email delivery-status text. Automatic sending is independent of that UI: once the service is connected, starting a round queues one email to the saved recipient. The configured server or local sender checks due results every minute, even when browser tabs are closed. The message includes a professional summary, ranked results, and an attached CSV with every recorded answer and correct answer. Workplace IDs are excluded.

1. Create a [Brevo Free account](https://app.brevo.com/account/register), enable transactional sending, verify your sender, and create an API key. The free service currently allows 300 emails/day.
2. In your own PowerShell terminal, save the sender and API key as a Windows-encrypted credential **outside this repository**:

   ```powershell
   $private = Join-Path $env:LOCALAPPDATA 'PatchParty'
   New-Item -ItemType Directory -Force -Path $private | Out-Null
   $sender = Read-Host 'Verified Brevo sender email'
   $key = Read-Host 'Brevo API key' -AsSecureString
   [pscredential]::new($sender, $key) | Export-Clixml (Join-Path $private 'brevo.credential.xml')
   ```

3. With the Supabase CLI authenticated, run:

   ```powershell
   .\scripts\connect-results-email.ps1 -CredentialPath (Join-Path $env:LOCALAPPDATA 'PatchParty\brevo.credential.xml')
   ```

   Use `-SupabaseCli 'C:\path\to\supabase.exe'` when it is not on PATH, and `-ProjectRef` for another project. The script verifies the account and sender, installs the schema, uploads backend-only secrets, deploys the function, checks readiness, stores the scheduler token in Supabase Vault, and enables sending. Temporary plaintext setup files are removed.

4. Configure the private recipient during backend project setup using `quiz_admin_set_email` with both backend service authorization and a valid organizer session, then confirm the read-only status in Organizer controls. Browser roles cannot call the legacy recipient-change API, even with an organizer session; stale pages cannot silently redirect future results. New rounds queue automatically when started. For an already completed current round, **Email this completed round** queues its report once. Existing archives are not automatically sent merely by connecting the service.

Until setup succeeds, the UI explicitly shows **Email service setup pending**, not “sent.” The UI distinguishes queued, sending, accepted by the email service, and failed states; provider acceptance is not an inbox-delivery receipt. The queue prevents concurrent claims and re-sending accepted rounds, retries temporary failures with backoff, and uses the round UUID as Brevo's idempotency key. Claims stop after three attempts or the 20-minute retry window. Failed deliveries require checking the email service rather than blindly re-sending.

The worker accepts only a private dispatch token. Public callers cannot read email settings, claim reports, or forge delivery acknowledgement. Brevo and Supabase service credentials never enter the browser. The emailed leaderboard link still requires the organizer password.

### Local sender with Brevo IP restrictions enabled

If Brevo requires authorized API IPs, the Supabase Edge Function's changing outgoing IPs may be blocked. Instead, authorize this PC's exact public IP in Brevo and use the local sender. Leave IP blocking enabled. Save the verified sender credential as above, then run:

```powershell
.\scripts\connect-local-results-email.ps1 -DenoPath 'C:\path\to\deno.exe' -SupabaseCli 'C:\path\to\supabase.exe'
```

The setup uses your authenticated Supabase CLI to save a Windows-encrypted backend service credential outside the repository. It verifies Brevo access and sender status before enabling email, replaces the server cron schedule with a per-user Windows scheduled task, and reuses the same private queue, report formatter, and duplicate protection. No HTTP listener is opened. The task runs every minute and at sign-in, only while this PC is on, online, and you are signed in. It does not send archived rounds automatically.

The local sender checks Brevo access before claiming a report, so an IP block does not consume delivery attempts. If the public IP changes, authorize the new exact IP in Brevo. Reports queued while the PC is offline are picked up when it returns. Check `%LOCALAPPDATA%\PatchParty\results-email-status.json` and the `PatchParty-Results-PROJECTREF` task in Windows Task Scheduler for status. Credentials are readable only by the Windows account that encrypted them. Disabling the scheduled task pauses local sending; it does not mark queued emails as sent.

### Send through a configured Classic Outlook account

Verifying an email address in Brevo does not authorize Brevo to send as a corporate domain. If you cannot authenticate that domain, use your configured Classic Outlook account instead:

```powershell
.\scripts\connect-local-results-email.ps1 -DenoPath 'C:\path\to\deno.exe' -SupabaseCli 'C:\path\to\supabase.exe' -Transport Outlook -SenderEmail 'YOUR-CONFIGURED-OUTLOOK-ADDRESS'
```

Classic Outlook must have that exact account configured and be online. The sender uses the account's normal mail connection; it does not send the report through Brevo or change API IP restrictions. New Outlook without Classic Outlook COM support is not supported. The PC must remain online and signed in, and Outlook's programmatic-access policy must permit sending.

The same private queue, polished HTML, and CSV are used. The Outlook bridge checks Sent Items and Outbox for both the round-specific marker and the exact resolved SMTP recipient before sending, and reuses only a matching report draft after interruption. A report previously sent to a different address does not suppress an explicitly authorized copy to the corrected address. An acknowledgement means Outlook accepted the report into its outgoing pipeline, not proof of inbox delivery. The worker does not claim reports when Outlook is offline or the account is unavailable.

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
| `leaderboard.html`, `leaderboard.js` | Organizer sign-in, private team results, CSV |
| `finish.html`, `finish.js` | Timer-only wait followed by a server-confirmed thank-you |
| `assets/thank-you/thank-you-dog.jpg` | Thank-you dog meme selected by the organizer, hosted locally |
| `shared-api.js`, `supabase-config.js` | PostgREST RPC transport and public project settings |
| `supabase/setup.sql` | Private tables, server deadline, scoring, organizer/player RPCs |
| `supabase/functions/send-results` | Private email worker and professional HTML/text/CSV report |
| `supabase/email-scheduler.sql`, `scripts/connect-results-email.ps1` | Encrypted service setup and server-side scheduling |
| `questions.json` | All 480 authored questions |
| `styles.css`, `wwwroot/styles.css`, `wwwroot/favicon.svg` | Responsive visual design |

```powershell
.\tests\question-bank.ps1
.\tests\shared-browser.ps1
.\tests\shared-database.ps1 -PostgresBin 'C:\path\to\pgsql\bin'
deno test tests\results-email.test.ts
deno test tests\local-results-worker.test.ts
deno test tests\outlook-results-worker.test.ts
.\tests\outlook-report-identity.ps1
```

Browser tests use installed Chrome/Edge, a temporary loopback static server under `/PatchParty/`, and a test-only transport fixture injected through CDP. They exercise practice without configuration, name-only registration, organizer start, save-before-navigation, timer-only finish, private leaderboard authentication/revocation, escaped names, CSV, and mobile layouts. Database tests also verify anonymous and forged-token denial, name validation, exclusion of historical workplace IDs, and removal of the legacy public-results API. No fake scores are loaded by production pages.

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
