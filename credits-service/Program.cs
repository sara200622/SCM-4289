using CreditsService;

var builder = WebApplication.CreateBuilder(args);

// The seed data (resource IDs and capacities) comes from assignment-config.json
builder.Configuration.AddJsonFile(
    Path.Combine(AppContext.BaseDirectory, "assignment-config.json"),
    optional: false, reloadOnChange: false);

builder.Services.AddGrpc();
builder.Services.AddSingleton<CreditStore>();

var app = builder.Build();
app.MapGrpcService<AvailabilityService>();
app.Run();
