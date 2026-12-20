using Grpc.Core;
using RentalContracts;

namespace CreditsService;

public class AvailabilityService : Availability.AvailabilityBase
{
    private readonly CreditStore _store;

    public AvailabilityService(CreditStore store) => _store = store;

    public override Task<CapacityReply> GetAvailability(GetAvailabilityRequest request, ServerCallContext context)
    {
        var cap = _store.Get(request.ResourceId);
        return Task.FromResult(new CapacityReply { ResourceId = request.ResourceId, RemainingCapacity = cap });
    }

    public override Task<CapacityReply> Reserve(ReserveRequest request, ServerCallContext context)
    {
        var remaining = _store.Reserve(request.TransactionId, request.ResourceId, request.Credits);
        return Task.FromResult(new CapacityReply { ResourceId = request.ResourceId, RemainingCapacity = remaining });
    }

    public override Task<CapacityReply> Adjust(AdjustRequest request, ServerCallContext context)
    {
        var (resourceId, remaining) = _store.Adjust(request.TransactionId, request.NewCredits);
        return Task.FromResult(new CapacityReply { ResourceId = resourceId, RemainingCapacity = remaining });
    }

    public override Task<CapacityReply> Release(ReleaseRequest request, ServerCallContext context)
    {
        var (resourceId, remaining) = _store.Release(request.TransactionId);
        return Task.FromResult(new CapacityReply { ResourceId = resourceId, RemainingCapacity = remaining });
    }

    public override Task<ResetReply> Reset(ResetRequest request, ServerCallContext context)
    {
        return Task.FromResult(new ResetReply { ResourcesRestored = _store.Reset() });
    }
}
