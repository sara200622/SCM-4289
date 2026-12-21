using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using System.Threading.Channels;

// Usage:
//   dotnet run -- listen 4289-R1     (console client: subscribe and print events until Ctrl+C)
//   dotnet run -- selftest           (automated WebSocket test, needs Service A and B running)
// The JWT comes from the WS_TOKEN environment variable (the .cmd files set it).

var mode = args.Length > 0 ? args[0] : "selftest";
var token = Environment.GetEnvironmentVariable("WS_TOKEN") ?? "";
var apiUrl = Environment.GetEnvironmentVariable("API_URL") ?? "http://localhost:5001";
var wsUrl = apiUrl.Replace("https://", "wss://").Replace("http://", "ws://") + "/ws";

return mode == "listen"
    ? await Listen(args.Length > 1 ? args[1] : "4289-R1")
    : await SelfTest();

async Task<ClientWebSocket> Connect(string? jwt)
{
    var ws = new ClientWebSocket();
    if (!string.IsNullOrEmpty(jwt)) ws.Options.SetRequestHeader("Authorization", "Bearer " + jwt);
    await ws.ConnectAsync(new Uri(wsUrl), CancellationToken.None);
    return ws;
}

async Task Send(ClientWebSocket ws, string text) =>
    await ws.SendAsync(Encoding.UTF8.GetBytes(text), WebSocketMessageType.Text, true, CancellationToken.None);

// Reads messages on the same open connection and puts them in a channel.
Channel<string> StartReader(ClientWebSocket ws)
{
    var ch = Channel.CreateUnbounded<string>();
    _ = Task.Run(async () =>
    {
        var buf = new byte[8192];
        try
        {
            while (ws.State == WebSocketState.Open)
            {
                using var ms = new MemoryStream();
                WebSocketReceiveResult r;
                do
                {
                    r = await ws.ReceiveAsync(new ArraySegment<byte>(buf), CancellationToken.None);
                    if (r.MessageType == WebSocketMessageType.Close) { ch.Writer.TryComplete(); return; }
                    ms.Write(buf, 0, r.Count);
                } while (!r.EndOfMessage);
                ch.Writer.TryWrite(Encoding.UTF8.GetString(ms.ToArray()));
            }
        }
        catch (Exception) { }
        ch.Writer.TryComplete();
    });
    return ch;
}

async Task<string?> Next(Channel<string> ch, int ms)
{
    using var cts = new CancellationTokenSource(ms);
    try { return await ch.Reader.ReadAsync(cts.Token); }
    catch (OperationCanceledException) { return null; }
    catch (ChannelClosedException) { return null; }
}

async Task<int> Listen(string resourceId)
{
    using var ws = await Connect(token);
    var ch = StartReader(ws);
    await Send(ws, JsonSerializer.Serialize(new { action = "subscribe", resourceId }));
    Console.WriteLine($"Connected to {wsUrl}. Subscribed to {resourceId}. Waiting for events (Ctrl+C to stop)...");
    await foreach (var msg in ch.Reader.ReadAllAsync())
        Console.WriteLine($"[{DateTime.Now:HH:mm:ss}] {msg}");
    return 0;
}

async Task<int> SelfTest()
{
    int fails = 0;
    void Check(string name, bool ok, string detail = "")
    {
        if (!ok) fails++;
        Console.ForegroundColor = ok ? ConsoleColor.Green : ConsoleColor.Red;
        Console.WriteLine($"[{(ok ? "PASS" : "FAIL")}] {name} {detail}");
        Console.ResetColor();
    }
    string Str(JsonElement e, string p) => e.TryGetProperty(p, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() ?? "" : "";
    int Num(JsonElement e, string p) => e.TryGetProperty(p, out var v) && v.ValueKind == JsonValueKind.Number ? v.GetInt32() : int.MinValue;

    // --- handshake security ---
    foreach (var (label, jwt) in new[] { ("without a token", ""), ("with an invalid token", "abc.def.ghi") })
    {
        try { using var bad = await Connect(jwt); Check($"Handshake {label} is rejected", false, "(connected!)"); }
        catch (WebSocketException ex) { Check($"Handshake {label} is rejected", ex.Message.Contains("401"), "(" + ex.Message + ")"); }
    }

    using var http = new HttpClient { BaseAddress = new Uri(apiUrl) };
    http.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);
    var reset = await http.PostAsync("/api/admin/reset", null);
    Check("Reset data (REST)", reset.IsSuccessStatusCode, $"(HTTP {(int)reset.StatusCode})");

    using var ws = await Connect(token);
    Check("Handshake with a valid token is accepted", ws.State == WebSocketState.Open);
    var ch = StartReader(ws);

    // --- subscribe: acknowledgement or validation error ---
    await Send(ws, "this is not json");
    var m = await Next(ch, 2000);
    Check("Invalid JSON gets an error", m != null && m.Contains("\"error\""), m ?? "(no reply)");

    await Send(ws, "{\"action\":\"subscribe\"}");
    m = await Next(ch, 2000);
    Check("Missing resourceId gets an error", m != null && m.Contains("\"error\""), m ?? "(no reply)");

    await Send(ws, "{\"action\":\"subscribe\",\"resourceId\":\"nope\"}");
    m = await Next(ch, 2000);
    Check("Unknown resource gets an error", m != null && m.Contains("\"error\""), m ?? "(no reply)");

    await Send(ws, "{\"action\":\"subscribe\",\"resourceId\":\"4289-R3\"}");
    m = await Next(ch, 2000);
    Check("Subscribe to 4289-R3 is acknowledged", m != null && m.Contains("\"subscribed\"") && m.Contains("4319"), m ?? "(no reply)");

    // --- events after REST changes, on the same open connection ---
    var create = await http.PostAsJsonAsync("/api/rentals", new { resourceId = "4289-R3", quantity = 2, days = 3, renter = "ws-test" });
    var created = await create.Content.ReadFromJsonAsync<JsonElement>();
    var txId = Str(created, "id");
    Check("REST create returns 201", (int)create.StatusCode == 201, $"(HTTP {(int)create.StatusCode})");

    m = await Next(ch, 3000);
    bool okCreate = false;
    if (m != null) { var e = JsonDocument.Parse(m).RootElement; okCreate = Str(e, "type") == "RentalCreated" && Str(e, "transactionId") == txId && Str(e, "resourceId") == "4289-R3" && Num(e, "remainingCapacity") == 4313; }
    Check("Event RentalCreated (transaction, resource, remaining 4313)", okCreate, m ?? "(no event)");

    var update = await http.PutAsJsonAsync($"/api/rentals/{txId}", new { quantity = 1, days = 1, renter = "ws-test" });
    Check("REST update returns 200", (int)update.StatusCode == 200, $"(HTTP {(int)update.StatusCode})");
    m = await Next(ch, 3000);
    bool okUpdate = false;
    if (m != null) { var e = JsonDocument.Parse(m).RootElement; okUpdate = Str(e, "type") == "RentalUpdated" && Str(e, "transactionId") == txId && Num(e, "remainingCapacity") == 4318; }
    Check("Event RentalUpdated (remaining 4318)", okUpdate, m ?? "(no event)");

    var cancel = await http.DeleteAsync($"/api/rentals/{txId}");
    Check("REST cancel returns 204", (int)cancel.StatusCode == 204, $"(HTTP {(int)cancel.StatusCode})");
    m = await Next(ch, 3000);
    bool okCancel = false;
    if (m != null) { var e = JsonDocument.Parse(m).RootElement; okCancel = Str(e, "type") == "RentalCancelled" && Str(e, "transactionId") == txId && Num(e, "remainingCapacity") == 4319; }
    Check("Event RentalCancelled (remaining 4319)", okCancel, m ?? "(no event)");

    // --- no event when nothing changed, or for a resource that is not subscribed ---
    var rejected = await http.PostAsJsonAsync("/api/rentals", new { resourceId = "4289-R3", quantity = 99999, days = 1, renter = "ws-test" });
    Check("Rejected REST request returns 409", (int)rejected.StatusCode == 409, $"(HTTP {(int)rejected.StatusCode})");
    m = await Next(ch, 1000);
    Check("No event after a rejected request", m == null, m ?? "");

    var other = await http.PostAsJsonAsync("/api/rentals", new { resourceId = "4289-R1", quantity = 1, days = 1, renter = "ws-test" });
    Check("Create on 4289-R1 returns 201", (int)other.StatusCode == 201, $"(HTTP {(int)other.StatusCode})");
    m = await Next(ch, 1000);
    Check("No event for a resource that is not subscribed", m == null, m ?? "");

    await ws.CloseAsync(WebSocketCloseStatus.NormalClosure, "done", CancellationToken.None);
    Console.WriteLine();
    Console.ForegroundColor = fails == 0 ? ConsoleColor.Green : ConsoleColor.Red;
    Console.WriteLine(fails == 0 ? "ALL CHECKS PASSED" : $"{fails} CHECK(S) FAILED");
    Console.ResetColor();
    return fails == 0 ? 0 : 1;
}
