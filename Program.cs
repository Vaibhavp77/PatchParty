using System.Globalization;
using System.Net;
using System.Net.Mail;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.RateLimiting;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddDataProtection()
    .PersistKeysToFileSystem(new DirectoryInfo(Path.Combine(QuizData.Resolve(builder.Environment.ContentRootPath), "keys")))
    .SetApplicationName("PatchParty");
builder.Services.AddSingleton<QuizStore>();
builder.Services.AddHostedService<FridayService>();
builder.Services.AddAuthentication(CookieAuthenticationDefaults.AuthenticationScheme).AddCookie(options =>
{
    options.Cookie.Name = "PatchParty.Organizer";
    options.Cookie.HttpOnly = true;
    options.Cookie.SameSite = SameSiteMode.Strict;
    options.ExpireTimeSpan = TimeSpan.FromHours(8);
    options.Events.OnRedirectToLogin = context =>
    {
        context.Response.StatusCode = 401;
        return Task.CompletedTask;
    };
});
builder.Services.AddAuthorization();
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = 429;
    options.AddPolicy("login", context => RateLimitPartition.GetFixedWindowLimiter(
        context.Connection.RemoteIpAddress?.ToString() ?? "local",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = 5, Window = TimeSpan.FromMinutes(1) }));
});
var app = builder.Build();
app.Use(async (context, next) =>
{
    context.Response.Headers["X-Content-Type-Options"] = "nosniff";
    context.Response.Headers["Referrer-Policy"] = "no-referrer";
    context.Response.Headers["X-Frame-Options"] = "DENY";
    context.Response.Headers["Content-Security-Policy"] =
        "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'";
    if (context.Request.Path.StartsWithSegments("/api"))
    {
        context.Response.Headers.CacheControl = "no-store";
        if (HttpMethods.IsPost(context.Request.Method) &&
            context.Request.Headers["X-PatchParty"] != "1")
        {
            context.Response.StatusCode = 403;
            return;
        }
    }
    try { await next(); }
    catch (QuizException error)
    {
        context.Response.StatusCode = error.Status;
        await context.Response.WriteAsJsonAsync(new { error = error.Message });
    }
});
app.UseDefaultFiles();
app.UseStaticFiles();
app.UseRateLimiter();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/api/round", (QuizStore store) => store.PublicRound());
app.MapGet("/api/practice", (QuizStore store) => store.Practice());
app.MapPost("/api/practice", (PracticeRequest request, QuizStore store) => store.ScorePractice(request));
app.MapPost("/api/join", (JoinRequest request, QuizStore store) => store.Join(request.Code));
app.MapPost("/api/submit", (SubmitRequest request, QuizStore store) => store.Submit(request));
app.MapPost("/api/login", async (LoginRequest request, HttpContext context, QuizStore store) =>
{
    if (!store.CheckPassword(request.Password))
        return Results.Json(new { error = "That organizer password isn't quite right." }, statusCode: 401);
    var identity = new ClaimsIdentity([new Claim(ClaimTypes.Name, "Organizer")],
        CookieAuthenticationDefaults.AuthenticationScheme);
    await context.SignInAsync(CookieAuthenticationDefaults.AuthenticationScheme, new ClaimsPrincipal(identity));
    return Results.Ok(new { ok = true });
}).RequireRateLimiting("login");
app.MapPost("/api/logout", async (HttpContext context) =>
{
    await context.SignOutAsync(CookieAuthenticationDefaults.AuthenticationScheme);
    return Results.Ok(new { ok = true });
}).RequireAuthorization();
app.MapGet("/api/admin", (QuizStore store) => store.Dashboard()).RequireAuthorization();
app.MapPost("/api/admin/refresh", (RefreshRequest request, QuizStore store) =>
    store.Refresh(request.RoundId)).RequireAuthorization();
app.MapPost("/api/admin/roster", (RosterRequest request, QuizStore store) =>
    store.UpdateRoster(request)).RequireAuthorization();
app.MapGet("/api/admin/report/{roundId}", (string roundId, QuizStore store) =>
    Results.File(Encoding.UTF8.GetPreamble().Concat(Encoding.UTF8.GetBytes(store.Csv(roundId))).ToArray(),
        "text/csv; charset=utf-8", $"patch-party-{roundId[..Math.Min(8, roundId.Length)]}.csv"))
    .RequireAuthorization();
app.MapPost("/api/admin/email", (QuizStore store) => store.RetryEmail()).RequireAuthorization();
app.MapGet("/health", () => Results.Ok(new { status = "ready" }));
app.Run();

record JoinRequest(string Code);
record LoginRequest(string Password);
record SubmitRequest(string Code, string RoundId, Dictionary<string, int>? Answers, int ElapsedSeconds);
record PracticeRequest(Dictionary<string, int>? Answers);
record RefreshRequest(string RoundId);
record RosterRequest(List<MemberInput>? Members);
record MemberInput(string Id, string Name);
record Question(string Id, string Category, string Prompt, string[] Options, int Answer, string Explanation);
record Member(string Id, string Name, string Code);
record Review(string Id, string Prompt, string[] Options, int Selected, int Correct, string Explanation);
record ResultView(int Score, int Total, int ElapsedSeconds, List<Review> Review);
class Submission
{
    public string MemberId { get; set; } = "";
    public string MemberName { get; set; } = "";
    public DateTimeOffset SubmittedAt { get; set; }
    public Dictionary<string, int> Answers { get; set; } = [];
    public int ElapsedSeconds { get; set; }
}
class QuizRound
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public string Week { get; set; } = "";
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
    public List<string> QuestionIds { get; set; } = [];
    public List<Member> Members { get; set; } = [];
    public List<Submission> Submissions { get; set; } = [];
    public string EmailStatus { get; set; } = "Waiting for all 27 teammates";
    public DateTimeOffset? LastEmailAttempt { get; set; }
    public DateTimeOffset? EmailSentAt { get; set; }
    public int EmailAttempts { get; set; }
}
class SavedState
{
    public List<Member> Roster { get; set; } = [];
    public List<QuizRound> Rounds { get; set; } = [];
    public List<string> UsedQuestionIds { get; set; } = [];
}
class QuizException(string message, int status = 400) : Exception(message)
{
    public int Status { get; } = status;
}

static class QuizData
{
    public static string Resolve(string contentRoot)
    {
        var configured = Environment.GetEnvironmentVariable("PATCHPARTY_DATA_DIR");
        if (!string.IsNullOrWhiteSpace(configured)) return Path.GetFullPath(configured);
        return IsAzure
            ? Path.Combine(Environment.GetEnvironmentVariable("HOME") ?? "/home", "data", "patchparty")
            : Path.Combine(contentRoot, "data");
    }

    private static bool IsAzure => !string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("WEBSITE_SITE_NAME"));

    public static void Seed(string contentRoot, string destination)
    {
        Directory.CreateDirectory(destination);
        var mode = Environment.GetEnvironmentVariable("PATCHPARTY_SEED_DATA");
        if (mode == "false" || (!IsAzure && mode != "true")) return;
        var source = Path.Combine(contentRoot, "data");
        var comparison = OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;
        if (!Directory.Exists(source) ||
            string.Equals(Path.GetFullPath(source), Path.GetFullPath(destination), comparison)) return;
        foreach (var file in Directory.EnumerateFiles(source, "*", SearchOption.AllDirectories))
        {
            var relative = Path.GetRelativePath(source, file);
            var name = Path.GetFileName(file);
            if (name == ".gitkeep" || name.Equals("organizer-password.txt", StringComparison.OrdinalIgnoreCase) ||
                name.EndsWith(".tmp", StringComparison.OrdinalIgnoreCase) ||
                relative.StartsWith("keys" + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)) continue;
            var target = Path.Combine(destination, relative);
            if (File.Exists(target)) continue;
            Directory.CreateDirectory(Path.GetDirectoryName(target)!);
            File.Copy(file, target);
        }
    }
}

class QuizStore
{
    private readonly object gate = new();
    private readonly JsonSerializerOptions json = new(JsonSerializerDefaults.Web) { WriteIndented = true };
    private readonly Question[] bank;
    private readonly Question[] practiceQuestions;
    private readonly Dictionary<string, Question> questions;
    private readonly string dataPath;
    private readonly string statePath;
    private readonly TimeZoneInfo zone;
    private readonly string password;
    private SavedState state;

    public QuizStore(IWebHostEnvironment environment, ILogger<QuizStore> logger)
    {
        dataPath = QuizData.Resolve(environment.ContentRootPath);
        QuizData.Seed(environment.ContentRootPath, dataPath);
        statePath = Path.Combine(dataPath, "state.json");
        zone = TimeZoneInfo.FindSystemTimeZoneById(
            Environment.GetEnvironmentVariable("PATCHPARTY_TIMEZONE") ?? TimeZoneInfo.Local.Id);
        bank = JsonSerializer.Deserialize<Question[]>(
            File.ReadAllText(Path.Combine(environment.ContentRootPath, "questions.json")), json)!
            .Select(q =>
            {
                var shift = int.Parse(q.Id.AsSpan(1), CultureInfo.InvariantCulture) % 4;
                return q with
                {
                    Options = Enumerable.Range(0, 4).Select(n => q.Options[(n - shift + 4) % 4]).ToArray(),
                    Answer = (q.Answer + shift) % 4
                };
            }).ToArray();
        questions = bank.ToDictionary(q => q.Id);
        if (bank.Length < 20 || bank.Any(q => q.Options.Length != 4 || q.Answer < 0 || q.Answer > 3))
            throw new InvalidOperationException("The question bank must have at least 20 valid questions.");
        practiceQuestions = bank.GroupBy(q => q.Category)
            .OrderByDescending(group => group.Count()).ThenBy(group => group.Key, StringComparer.Ordinal)
            .Select(group => group.First()).Take(10).ToArray();
        password = Environment.GetEnvironmentVariable("PATCHPARTY_ORGANIZER_PASSWORD") ?? "";
        if (string.IsNullOrWhiteSpace(password))
        {
            var passwordFile = Path.Combine(dataPath, "organizer-password.txt");
            if (!File.Exists(passwordFile))
                File.WriteAllText(passwordFile, Convert.ToHexString(RandomNumberGenerator.GetBytes(12)));
            password = File.ReadAllText(passwordFile).Trim();
            logger.LogWarning("Local organizer password is in {PasswordFile}. Set PATCHPARTY_ORGANIZER_PASSWORD for hosting.", passwordFile);
        }
        if (password.Length < 12)
            throw new InvalidOperationException("Use an organizer password with at least 12 characters.");
        state = File.Exists(statePath)
            ? JsonSerializer.Deserialize<SavedState>(File.ReadAllText(statePath), json)!
            : new SavedState
            {
                Roster = Enumerable.Range(1, 27).Select(n => new Member(
                    Guid.NewGuid().ToString("N"), $"Teammate {n:00}",
                    Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant())).ToList()
            };
        EnsureWeek();
    }

    public bool CheckPassword(string? candidate) => candidate is not null && candidate.Length <= 1000 &&
        CryptographicOperations.FixedTimeEquals(SHA256.HashData(Encoding.UTF8.GetBytes(candidate)),
            SHA256.HashData(Encoding.UTF8.GetBytes(password)));

    private string Week()
    {
        var date = TimeZoneInfo.ConvertTime(DateTimeOffset.UtcNow, zone).Date;
        return date.AddDays(-((7 + (int)date.DayOfWeek - (int)DayOfWeek.Friday) % 7))
            .ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    }

    private QuizRound Current => state.Rounds[^1];

    public void EnsureWeek()
    {
        lock (gate)
        {
            if (state.Rounds.Count == 0 || Current.Week != Week()) NewRound();
        }
    }

    private void NewRound()
    {
        var previous = state.Rounds.LastOrDefault()?.QuestionIds ?? [];
        var available = bank.Where(q => !previous.Contains(q.Id) && !state.UsedQuestionIds.Contains(q.Id)).ToList();
        if (available.Count < 10)
        {
            state.UsedQuestionIds.Clear();
            available = bank.Where(q => !previous.Contains(q.Id)).ToList();
        }
        var selected = available.OrderBy(_ => RandomNumberGenerator.GetInt32(int.MaxValue))
            .Take(10).Select(q => q.Id).ToList();
        state.UsedQuestionIds.AddRange(selected);
        state.Rounds.Add(new QuizRound
        {
            Week = Week(), QuestionIds = selected, Members = state.Roster.ToList()
        });
        Save();
    }

    private void Save()
    {
        var temp = statePath + ".tmp";
        File.WriteAllText(temp, JsonSerializer.Serialize(state, json));
        File.Move(temp, statePath, true);
    }

    private object PublicQuestion(Question q) => new { q.Id, q.Category, q.Prompt, q.Options };

    public object PublicRound()
    {
        lock (gate)
        {
            EnsureWeek();
            return new
            {
                Current.Id, Current.Week, Current.CreatedAt,
                title = "The Friday fix",
                submitted = Current.Submissions.Count,
                totalMembers = Current.Members.Count,
                nextFriday = DateOnly.ParseExact(Current.Week, "yyyy-MM-dd", CultureInfo.InvariantCulture)
                    .AddDays(7).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
                timezone = zone.Id,
                questions = Current.QuestionIds.Select(id => PublicQuestion(questions[id])).ToArray()
            };
        }
    }

    public object Practice() => new
    {
        id = "practice", questions = practiceQuestions.Select(PublicQuestion).ToArray()
    };

    public ResultView ScorePractice(PracticeRequest request)
    {
        var ids = practiceQuestions.Select(q => q.Id).ToList();
        return Score(ids, ValidateAnswers(ids, request.Answers), 0);
    }

    private static Dictionary<string, int> ValidateAnswers(List<string> ids, Dictionary<string, int>? answers)
    {
        if (answers is null || answers.Count != ids.Count ||
            ids.Any(id => !answers.TryGetValue(id, out var answer) || answer < 0 || answer > 3))
            throw new QuizException("Give every question a go before submitting.");
        return answers;
    }

    private ResultView Score(List<string> ids, Dictionary<string, int> answers, int elapsed)
    {
        var review = ids.Select(id =>
        {
            var q = questions[id];
            return new Review(id, q.Prompt, q.Options, answers[id], q.Answer, q.Explanation);
        }).ToList();
        return new ResultView(review.Count(q => q.Selected == q.Correct), ids.Count, elapsed, review);
    }

    private Member FindMember(string? code) =>
        Current.Members.FirstOrDefault(m => m.Code == code)
        ?? throw new QuizException("That invite code wasn't found. Ask your organizer for your personal link.", 401);

    public object Join(string? code)
    {
        lock (gate)
        {
            EnsureWeek();
            var member = FindMember(code?.Trim());
            var submission = Current.Submissions.FirstOrDefault(s => s.MemberId == member.Id);
            return new
            {
                member.Name, roundId = Current.Id,
                result = submission is null ? null : Score(Current.QuestionIds, submission.Answers, submission.ElapsedSeconds)
            };
        }
    }

    public object Submit(SubmitRequest request)
    {
        lock (gate)
        {
            EnsureWeek();
            if (request.RoundId != Current.Id)
                throw new QuizException("A fresh round just landed. Reload to play the new questions.", 409);
            var member = FindMember(request.Code?.Trim());
            var existing = Current.Submissions.FirstOrDefault(s => s.MemberId == member.Id);
            if (existing is not null) return Score(Current.QuestionIds, existing.Answers, existing.ElapsedSeconds);
            var answers = ValidateAnswers(Current.QuestionIds, request.Answers);
            var submission = new Submission
            {
                MemberId = member.Id, MemberName = member.Name, SubmittedAt = DateTimeOffset.UtcNow,
                Answers = answers, ElapsedSeconds = Math.Clamp(request.ElapsedSeconds, 0, 86400)
            };
            Current.Submissions.Add(submission);
            if (Current.Submissions.Count == Current.Members.Count)
                Current.EmailStatus = MailConfigured ? "Queued for email" : "Email not configured; CSV is ready";
            Save();
            return Score(Current.QuestionIds, answers, submission.ElapsedSeconds);
        }
    }

    public object Refresh(string roundId)
    {
        lock (gate)
        {
            EnsureWeek();
            if (Current.Id != roundId)
                throw new QuizException("Another organizer already refreshed this round. Reload the dashboard.", 409);
            NewRound();
            return PublicRound();
        }
    }

    public object UpdateRoster(RosterRequest request)
    {
        lock (gate)
        {
            if (request.Members is null || request.Members.Count != 27 ||
                request.Members.Select(m => m.Id).Distinct().Count() != 27 ||
                request.Members.Any(m => !state.Roster.Any(r => r.Id == m.Id) ||
                    string.IsNullOrWhiteSpace(m.Name) || m.Name.Trim().Length > 70))
                throw new QuizException("Provide a name (1–70 characters) for each of the 27 teammates.");
            state.Roster = state.Roster.Select(m => m with
            {
                Name = request.Members.Single(input => input.Id == m.Id).Name.Trim()
            }).ToList();
            // A submitted round keeps its original roster as a historical snapshot.
            if (Current.Submissions.Count == 0) Current.Members = state.Roster.ToList();
            Save();
            return new { ok = true, appliesNextRound = Current.Submissions.Count > 0 };
        }
    }

    public object Dashboard()
    {
        lock (gate)
        {
            EnsureWeek();
            return new
            {
                round = PublicRound(),
                roster = state.Roster.Select(m => new
                {
                    m.Id, m.Name, m.Code,
                    submitted = Current.Submissions.Any(s => s.MemberId == m.Id)
                }).ToArray(),
                rounds = state.Rounds.AsEnumerable().Reverse().Select(r => new
                {
                    r.Id, r.Week, r.CreatedAt, submitted = r.Submissions.Count,
                    totalMembers = r.Members.Count, r.EmailStatus, r.EmailSentAt,
                    submissions = r.Submissions.Select(s => new
                    {
                        name = s.MemberName, s.SubmittedAt, s.ElapsedSeconds,
                        score = Score(r.QuestionIds, s.Answers, s.ElapsedSeconds).Score,
                        total = r.QuestionIds.Count
                    }).ToArray()
                }).ToArray(),
                mailConfigured = MailConfigured,
                managerEmail = Environment.GetEnvironmentVariable("PATCHPARTY_MANAGER_EMAIL") ?? "",
                bankSize = bank.Length
            };
        }
    }

    private QuizRound FindRound(string id) =>
        state.Rounds.FirstOrDefault(r => r.Id == id) ?? throw new QuizException("Round not found.", 404);

    public string Csv(string roundId)
    {
        lock (gate)
        {
            var round = FindRound(roundId);
            var text = new StringBuilder("Round,Week,Member,Submitted UTC,Score,Total,Seconds,Question,Selected answer,Correct answer,Correct\r\n");
            foreach (var submission in round.Submissions)
            {
                var result = Score(round.QuestionIds, submission.Answers, submission.ElapsedSeconds);
                foreach (var item in result.Review)
                {
                    var values = new[]
                    {
                        round.Id, round.Week, submission.MemberName, submission.SubmittedAt.ToString("O"),
                        result.Score.ToString(CultureInfo.InvariantCulture), result.Total.ToString(CultureInfo.InvariantCulture),
                        submission.ElapsedSeconds.ToString(CultureInfo.InvariantCulture), item.Prompt,
                        item.Options[item.Selected], item.Options[item.Correct], (item.Selected == item.Correct).ToString()
                    };
                    text.AppendLine(string.Join(",", values.Select(CsvCell)));
                }
            }
            return text.ToString();
        }
    }

    private static string CsvCell(string value)
    {
        if (value.TrimStart().StartsWith('=') || value.TrimStart().StartsWith('+') ||
            value.TrimStart().StartsWith('-') || value.TrimStart().StartsWith('@') ||
            value.StartsWith('\t') || value.StartsWith('\r'))
            value = "'" + value;
        return "\"" + value.Replace("\"", "\"\"") + "\"";
    }

    private static bool MailConfigured =>
        !string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("PATCHPARTY_SMTP_HOST")) &&
        !string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("PATCHPARTY_MAIL_FROM")) &&
        !string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("PATCHPARTY_MANAGER_EMAIL"));

    public object RetryEmail()
    {
        lock (gate)
        {
            EnsureWeek();
            if (Current.Submissions.Count != Current.Members.Count)
                throw new QuizException("The automatic email is sent after all 27 teammates submit.");
            if (Current.EmailSentAt is not null)
                throw new QuizException("This round's report has already been emailed.");
            if (!MailConfigured)
                throw new QuizException("Configure the SMTP host, sender, and manager email on the server first.");
            Current.EmailAttempts = 0;
            Current.LastEmailAttempt = null;
            Current.EmailStatus = "Queued for email";
            Save();
            return new { ok = true };
        }
    }

    public async Task SendReports(ILogger logger, CancellationToken cancellationToken)
    {
        List<string> ids;
        lock (gate)
            ids = state.Rounds.Where(r => r.Submissions.Count == r.Members.Count &&
                r.EmailSentAt is null && r.EmailAttempts < 5 &&
                (r.LastEmailAttempt is null || DateTimeOffset.UtcNow - r.LastEmailAttempt > TimeSpan.FromMinutes(5)))
                .Select(r => r.Id).ToList();
        foreach (var id in ids)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var csv = Csv(id);
            File.WriteAllText(Path.Combine(dataPath, $"report-{id}.csv"), csv, new UTF8Encoding(true));
            if (!MailConfigured) continue;
            lock (gate)
            {
                var round = FindRound(id);
                round.EmailAttempts++;
                round.LastEmailAttempt = DateTimeOffset.UtcNow;
                round.EmailStatus = "Sending report";
                Save();
            }
            try
            {
                using var message = new MailMessage(
                    Environment.GetEnvironmentVariable("PATCHPARTY_MAIL_FROM")!,
                    Environment.GetEnvironmentVariable("PATCHPARTY_MANAGER_EMAIL")!)
                {
                    Subject = $"Patch Party: all 27 answers are in ({FindRound(id).Week})",
                    Body = "The team has completed its ConfigMgr Friday quiz. The attached CSV includes every recorded answer, correct answers, scores, and submission times."
                };
                var stream = new MemoryStream(Encoding.UTF8.GetPreamble().Concat(Encoding.UTF8.GetBytes(csv)).ToArray());
                message.Attachments.Add(new Attachment(stream, $"patch-party-{id[..8]}.csv", "text/csv"));
                using var smtp = new SmtpClient(Environment.GetEnvironmentVariable("PATCHPARTY_SMTP_HOST"),
                    int.Parse(Environment.GetEnvironmentVariable("PATCHPARTY_SMTP_PORT") ?? "587", CultureInfo.InvariantCulture))
                {
                    EnableSsl = Environment.GetEnvironmentVariable("PATCHPARTY_SMTP_TLS") != "false",
                    Timeout = 30000
                };
                var user = Environment.GetEnvironmentVariable("PATCHPARTY_SMTP_USER");
                if (!string.IsNullOrEmpty(user))
                    smtp.Credentials = new NetworkCredential(user, Environment.GetEnvironmentVariable("PATCHPARTY_SMTP_PASSWORD"));
                await smtp.SendMailAsync(message, cancellationToken);
                lock (gate)
                {
                    var round = FindRound(id);
                    round.EmailSentAt = DateTimeOffset.UtcNow;
                    round.EmailStatus = "Emailed to manager";
                    Save();
                }
            }
            catch (Exception error) when (error is not OperationCanceledException)
            {
                logger.LogWarning("Report email failed for round {Round}: {Type}", id, error.GetType().Name);
                lock (gate)
                {
                    var round = FindRound(id);
                    round.EmailStatus = round.EmailAttempts < 5
                        ? "Email failed; retrying in 5 minutes" : "Email failed; check mail settings and retry";
                    Save();
                }
            }
        }
    }
}

class FridayService(QuizStore store, ILogger<FridayService> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(30));
        do
        {
            try
            {
                store.EnsureWeek();
                await store.SendReports(logger, stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested) { break; }
            catch (Exception error) { logger.LogError(error, "Weekly quiz maintenance failed; will retry."); }
        } while (await timer.WaitForNextTickAsync(stoppingToken));
    }
}
