using Grpc.Core;
using RentalContracts;

namespace RentalService;

public static class RentalEndpoints
{
    private static DateTime Deadline() => DateTime.UtcNow.AddSeconds(3);

    public static void MapRentalEndpoints(this WebApplication app)
    {
        // Every /api request needs a valid JWT. PUT, DELETE and reset also need the "admin" role.
        var api = app.MapGroup("/api").RequireAuthorization();

        api.MapGet("/rentals", ListAll);
        api.MapPost("/rentals", Create);
        api.MapGet("/rentals/{id}", GetById);
        api.MapPut("/rentals/{id}", Update).RequireAuthorization("AdminOnly");
        api.MapDelete("/rentals/{id}", Cancel).RequireAuthorization("AdminOnly");
        api.MapGet("/resources/{resourceId}", GetResource);
        api.MapPost("/admin/reset", Reset).RequireAuthorization("AdminOnly");
    }

    // ---- helpers ----
    private static Dictionary<string, string[]> Validate(
        string? resourceId, bool checkResource, int quantity, int days, string? renter, RentalRules rules)
    {
        var errors = new Dictionary<string, string[]>();
        if (checkResource && string.IsNullOrWhiteSpace(resourceId))
            errors["resourceId"] = new[] { "resourceId is required." };
        if (string.IsNullOrWhiteSpace(renter))
            errors["renter"] = new[] { "renter is required." };
        if (quantity < 1)
            errors["quantity"] = new[] { "quantity must be at least 1." };
        if (days < rules.MinDays || days > rules.MaxDays)
            errors["days"] = new[] { $"days must be from {rules.MinDays} to {rules.MaxDays}." };
if (quantity >= 1 && (long)quantity * days > int.MaxValue)
    errors["quantity"] = new[] { "quantity is too large." };        
return errors;
    }

    private static IResult MapError(RpcException ex) => ex.StatusCode switch
    {
        StatusCode.NotFound => Results.Problem(detail: ex.Status.Detail, statusCode: 404, title: "Not found"),
        StatusCode.InvalidArgument => Results.Problem(detail: ex.Status.Detail, statusCode: 400, title: "Invalid request"),
        StatusCode.FailedPrecondition or StatusCode.AlreadyExists =>
            Results.Problem(detail: ex.Status.Detail, statusCode: 409, title: "Conflict"),
        _ => Results.Problem(detail: "The credits service is unavailable. No change was made.",
                             statusCode: 503, title: "Service unavailable")
    };

    // WebSocket event sent to subscribers of the affected resource
    private static object Event(string type, RentalTransaction tx, int remaining) => new
    {
        type,
        transactionId = tx.Id,
        resourceId = tx.ResourceId,
        remainingCapacity = remaining
    };

    // ---- endpoints ----
    private static async Task<IResult> Create(
        RentalRequest req, Availability.AvailabilityClient grpc, RentalStore store,
        RentalRules rules, SubscriptionHub hub)
    {
        var errors = Validate(req.ResourceId, true, req.Quantity, req.Days, req.Renter, rules);
        if (errors.Count > 0) return Results.ValidationProblem(errors);

        var tx = new RentalTransaction
        {
            Id = Guid.NewGuid().ToString(),
            ResourceId = req.ResourceId!.Trim(),
            Renter = req.Renter!.Trim(),
            Quantity = req.Quantity,
            Days = req.Days,
            Credits = req.Quantity * req.Days,
        };

        await store.Gate.WaitAsync();
        try
        {
            CapacityReply reply;
            try
            {
                reply = await grpc.ReserveAsync(new ReserveRequest
                {
                    TransactionId = tx.Id,
                    ResourceId = tx.ResourceId,
                    Credits = tx.Credits
                }, deadline: Deadline());
            }
            catch (RpcException ex) { return MapError(ex); }

            store.Items[tx.Id] = tx;   // saved only after Service B accepted
            await hub.PublishAsync(tx.ResourceId, Event("RentalCreated", tx, reply.RemainingCapacity));
            return Results.Created($"/api/rentals/{tx.Id}", tx);
        }
        finally { store.Gate.Release(); }
    }

    private static IResult ListAll(RentalStore store) =>
        Results.Ok(store.Items.Values.OrderBy(t => t.CreatedAt).ToList());

    private static IResult GetById(string id, RentalStore store) =>
        store.Items.TryGetValue(id, out var tx) ? Results.Ok(tx) : Results.NotFound();

    private static async Task<IResult> Update(
        string id, RentalUpdateRequest req, Availability.AvailabilityClient grpc,
        RentalStore store, RentalRules rules, SubscriptionHub hub)
    {
        var errors = Validate(null, false, req.Quantity, req.Days, req.Renter, rules);
        if (errors.Count > 0) return Results.ValidationProblem(errors);

        await store.Gate.WaitAsync();
        try
        {
            if (!store.Items.TryGetValue(id, out var tx)) return Results.NotFound();
            if (tx.Status != "Active")
                return Results.Problem(detail: "A cancelled rental cannot be updated.", statusCode: 409, title: "Conflict");

            var newCredits = req.Quantity * req.Days;
            CapacityReply reply;
            try
            {
                reply = await grpc.AdjustAsync(new AdjustRequest { TransactionId = id, NewCredits = newCredits },
                    deadline: Deadline());
            }
            catch (RpcException ex) { return MapError(ex); }

            tx.Quantity = req.Quantity;   // changed only after Service B accepted
            tx.Days = req.Days;
            tx.Credits = newCredits;
            tx.Renter = req.Renter!.Trim();
            await hub.PublishAsync(tx.ResourceId, Event("RentalUpdated", tx, reply.RemainingCapacity));
            return Results.Ok(tx);
        }
        finally { store.Gate.Release(); }
    }

    private static async Task<IResult> Cancel(
        string id, Availability.AvailabilityClient grpc, RentalStore store, SubscriptionHub hub)
    {
        await store.Gate.WaitAsync();
        try
        {
            if (!store.Items.TryGetValue(id, out var tx)) return Results.NotFound();
            if (tx.Status != "Active")
                return Results.Problem(detail: "This rental is already cancelled.", statusCode: 409, title: "Conflict");

            CapacityReply reply;
            try
            {
                reply = await grpc.ReleaseAsync(new ReleaseRequest { TransactionId = id }, deadline: Deadline());
            }
            catch (RpcException ex) { return MapError(ex); }

            tx.Status = "Cancelled";
            await hub.PublishAsync(tx.ResourceId, Event("RentalCancelled", tx, reply.RemainingCapacity));
            return Results.NoContent();
        }
        finally { store.Gate.Release(); }
    }

    private static async Task<IResult> GetResource(string resourceId, Availability.AvailabilityClient grpc)
    {
        try
        {
            var reply = await grpc.GetAvailabilityAsync(
                new GetAvailabilityRequest { ResourceId = resourceId }, deadline: Deadline());
            return Results.Ok(new { resourceId = reply.ResourceId, remainingCapacity = reply.RemainingCapacity });
        }
        catch (RpcException ex) { return MapError(ex); }
    }

    private static async Task<IResult> Reset(Availability.AvailabilityClient grpc, RentalStore store)
    {
        await store.Gate.WaitAsync();
        try
        {
            try { await grpc.ResetAsync(new ResetRequest(), deadline: Deadline()); }
            catch (RpcException ex) { return MapError(ex); }
            store.Items.Clear();
            return Results.Ok(new { message = "Data reset to the initial configuration." });
        }
        finally { store.Gate.Release(); }
    }
}
