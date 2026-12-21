using System.Collections.Concurrent;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using Grpc.Core;
using RentalContracts;

namespace RentalService;

public class Subscriber
{
    public Subscriber(WebSocket socket) { Socket = socket; }
    public WebSocket Socket { get; }
    public HashSet<string> Resources { get; } = new();
    public SemaphoreSlim SendLock { get; } = new(1, 1);   // a socket allows one send at a time
}

/// <summary>Keeps the open WebSocket connections and the resources each one subscribed to.</summary>
public class SubscriptionHub
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    private readonly ConcurrentDictionary<Subscriber, byte> _subscribers = new();

    public Subscriber Add(WebSocket socket)
    {
        var s = new Subscriber(socket);
        _subscribers[s] = 0;
        return s;
    }

    public void Remove(Subscriber s) => _subscribers.TryRemove(s, out _);

    public async Task SendAsync(Subscriber s, object message)
    {
        var bytes = JsonSerializer.SerializeToUtf8Bytes(message, Json);
        await s.SendLock.WaitAsync();
        try
        {
            if (s.Socket.State == WebSocketState.Open)
                await s.Socket.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, CancellationToken.None);
        }
        catch (Exception)
        {
            // a broken connection must never break a REST request
        }
        finally { s.SendLock.Release(); }
    }

    /// <summary>Send an event to every connection subscribed to this resource.</summary>
    public async Task PublishAsync(string resourceId, object evt)
    {
        foreach (var s in _subscribers.Keys)
        {
            bool subscribed;
            lock (s.Resources) subscribed = s.Resources.Contains(resourceId);
            if (subscribed) await SendAsync(s, evt);
        }
    }
}

public static class WebSocketEndpoints
{
    // The handshake needs a valid JWT (Authorization: Bearer <token>), like the REST API.
    public static void MapWebSocketEndpoints(this WebApplication app) =>
        app.MapGet("/ws", Handle).RequireAuthorization();

    private static async Task Handle(HttpContext ctx, SubscriptionHub hub, Availability.AvailabilityClient grpc)
    {
        if (!ctx.WebSockets.IsWebSocketRequest)
        {
            ctx.Response.StatusCode = StatusCodes.Status400BadRequest;
            return;
        }

        using var socket = await ctx.WebSockets.AcceptWebSocketAsync();
        var sub = hub.Add(socket);
        try
        {
            while (socket.State == WebSocketState.Open)
            {
                var text = await ReceiveTextAsync(socket, ctx.RequestAborted);
                if (text is null) break;
                await HandleMessageAsync(text, sub, hub, grpc, ctx.User.Identity?.Name);
            }
        }
        catch (OperationCanceledException) { }
        catch (WebSocketException) { }
        finally
        {
            hub.Remove(sub);
            if (socket.State == WebSocketState.CloseReceived || socket.State == WebSocketState.Open)
            {
                try { await socket.CloseAsync(WebSocketCloseStatus.NormalClosure, "bye", CancellationToken.None); }
                catch (Exception) { }
            }
        }
    }

    private static async Task<string?> ReceiveTextAsync(WebSocket socket, CancellationToken ct)
    {
        var buffer = new byte[4096];
        using var ms = new MemoryStream();
        WebSocketReceiveResult result;
        do
        {
            result = await socket.ReceiveAsync(new ArraySegment<byte>(buffer), ct);
            if (result.MessageType == WebSocketMessageType.Close) return null;
            ms.Write(buffer, 0, result.Count);
            if (ms.Length > 16 * 1024)
            {
                await socket.CloseAsync(WebSocketCloseStatus.MessageTooBig, "Message too large", CancellationToken.None);
                return null;
            }
        } while (!result.EndOfMessage);
        return Encoding.UTF8.GetString(ms.ToArray());
    }

    private static async Task HandleMessageAsync(
        string text, Subscriber sub, SubscriptionHub hub, Availability.AvailabilityClient grpc, string? user)
    {
        string? action = null;
        string? resourceId = null;
        try
        {
            using var doc = JsonDocument.Parse(text);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object)
            {
                await hub.SendAsync(sub, new { type = "error", message = "Message must be a JSON object." });
                return;
            }
            if (root.TryGetProperty("action", out var a) && a.ValueKind == JsonValueKind.String) action = a.GetString();
            if (root.TryGetProperty("resourceId", out var r) && r.ValueKind == JsonValueKind.String) resourceId = r.GetString();
        }
        catch (JsonException)
        {
            await hub.SendAsync(sub, new { type = "error", message = "Invalid JSON." });
            return;
        }

        if (action != "subscribe" && action != "unsubscribe")
        {
            await hub.SendAsync(sub, new { type = "error", message = "Unknown action. Use \"subscribe\" or \"unsubscribe\"." });
            return;
        }
        if (string.IsNullOrWhiteSpace(resourceId))
        {
            await hub.SendAsync(sub, new { type = "error", message = "resourceId is required." });
            return;
        }
        resourceId = resourceId.Trim();

        if (action == "unsubscribe")
        {
            lock (sub.Resources) sub.Resources.Remove(resourceId);
            await hub.SendAsync(sub, new { type = "unsubscribed", resourceId });
            return;
        }

        // subscribe: check that the resource exists (and read its capacity) through Service B
        try
        {
            var reply = await grpc.GetAvailabilityAsync(
                new GetAvailabilityRequest { ResourceId = resourceId }, deadline: DateTime.UtcNow.AddSeconds(3));
            lock (sub.Resources) sub.Resources.Add(resourceId);
            await hub.SendAsync(sub, new { type = "subscribed", resourceId, remainingCapacity = reply.RemainingCapacity, user });
        }
        catch (RpcException ex) when (ex.StatusCode == StatusCode.NotFound)
        {
            await hub.SendAsync(sub, new { type = "error", message = $"Unknown resource '{resourceId}'." });
        }
        catch (RpcException)
        {
            await hub.SendAsync(sub, new { type = "error", message = "The credits service is unavailable." });
        }
    }
}
