using Grpc.Core;

namespace CreditsService;

public class ResourceSeed
{
    public string Id { get; set; } = "";
    public int Capacity { get; set; }
}

/// <summary>In-memory storage of rental credits. Every change is atomic (one lock).</summary>
public class CreditStore
{
    private readonly object _lock = new();
    private readonly List<ResourceSeed> _seed;
    private Dictionary<string, int> _capacity = new();
    private readonly Dictionary<string, (string ResourceId, int Credits)> _active = new();
    private readonly HashSet<string> _released = new();

    public CreditStore(IConfiguration config)
    {
        _seed = config.GetSection("resources").Get<List<ResourceSeed>>() ?? new();
        _capacity = _seed.ToDictionary(s => s.Id, s => s.Capacity);
    }

    private static RpcException Fail(StatusCode code, string message) =>
        new(new Status(code, message));

    public int Get(string resourceId)
    {
        lock (_lock)
        {
            if (!_capacity.TryGetValue(resourceId, out var cap))
                throw Fail(StatusCode.NotFound, $"Unknown resource '{resourceId}'.");
            return cap;
        }
    }

    public int Reserve(string txId, string resourceId, int credits)
    {
        if (string.IsNullOrWhiteSpace(txId))
            throw Fail(StatusCode.InvalidArgument, "transaction_id is required.");
        if (credits <= 0)
            throw Fail(StatusCode.InvalidArgument, "credits must be greater than zero.");

        lock (_lock)
        {
            if (!_capacity.TryGetValue(resourceId, out var cap))
                throw Fail(StatusCode.NotFound, $"Unknown resource '{resourceId}'.");
            if (_active.ContainsKey(txId) || _released.Contains(txId))
                throw Fail(StatusCode.AlreadyExists, $"Transaction '{txId}' already exists.");
            if (cap < credits)
                throw Fail(StatusCode.FailedPrecondition,
                    $"Insufficient capacity: requested {credits}, available {cap}.");

            _capacity[resourceId] = cap - credits;
            _active[txId] = (resourceId, credits);
            return _capacity[resourceId];
        }
    }

    public (string ResourceId, int Remaining) Adjust(string txId, int newCredits)
    {
        if (newCredits <= 0)
            throw Fail(StatusCode.InvalidArgument, "new_credits must be greater than zero.");

        lock (_lock)
        {
            if (_released.Contains(txId))
                throw Fail(StatusCode.FailedPrecondition, $"Transaction '{txId}' was already released.");
            if (!_active.TryGetValue(txId, out var res))
                throw Fail(StatusCode.NotFound, $"Unknown transaction '{txId}'.");

            var cap = _capacity[res.ResourceId];
            var delta = newCredits - res.Credits;
            if (delta > cap)
                throw Fail(StatusCode.FailedPrecondition,
                    $"Insufficient capacity: need {delta} more, available {cap}.");

            _capacity[res.ResourceId] = cap - delta;
            _active[txId] = (res.ResourceId, newCredits);
            return (res.ResourceId, _capacity[res.ResourceId]);
        }
    }

    public (string ResourceId, int Remaining) Release(string txId)
    {
        lock (_lock)
        {
            if (_released.Contains(txId))
                throw Fail(StatusCode.FailedPrecondition, $"Transaction '{txId}' was already released.");
            if (!_active.TryGetValue(txId, out var res))
                throw Fail(StatusCode.NotFound, $"Unknown transaction '{txId}'.");

            _capacity[res.ResourceId] += res.Credits;
            _active.Remove(txId);
            _released.Add(txId);
            return (res.ResourceId, _capacity[res.ResourceId]);
        }
    }

    public int Reset()
    {
        lock (_lock)
        {
            _capacity = _seed.ToDictionary(s => s.Id, s => s.Capacity);
            _active.Clear();
            _released.Clear();
            return _capacity.Count;
        }
    }
}
