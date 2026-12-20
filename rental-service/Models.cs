using System.Collections.Concurrent;

namespace RentalService;

public record RentalRequest(string? ResourceId, int Quantity, int Days, string? Renter);
public record RentalUpdateRequest(int Quantity, int Days, string? Renter);
public record RentalRules(int MinDays, int MaxDays);

public class RentalTransaction
{
    public string Id { get; set; } = "";
    public string ResourceId { get; set; } = "";
    public string Renter { get; set; } = "";
    public int Quantity { get; set; }
    public int Days { get; set; }
    public int Credits { get; set; }          // quantity x days
    public string Status { get; set; } = "Active";   // Active | Cancelled
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}

public class RentalStore
{
    public ConcurrentDictionary<string, RentalTransaction> Items { get; } = new();
    public SemaphoreSlim Gate { get; } = new(1, 1);   // one change at a time
}
