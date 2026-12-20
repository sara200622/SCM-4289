using Grpc.Net.Client;
using RentalContracts;
using RentalService;

var builder = WebApplication.CreateBuilder(args);

builder.Configuration.AddJsonFile(
    Path.Combine(AppContext.BaseDirectory, "assignment-config.json"),
    optional: false, reloadOnChange: false);

// Address of Service B comes from configuration (env var Services__B__Url overrides it)
var serviceBUrl = builder.Configuration["Services:B:Url"] ?? "http://localhost:5002";
builder.Services.AddSingleton(_ => new Availability.AvailabilityClient(GrpcChannel.ForAddress(serviceBUrl)));

var minDays = builder.Configuration.GetValue<int?>("businessRule:minDays") ?? 1;
var maxDays = builder.Configuration.GetValue<int?>("businessRule:maxDays") ?? 4;
builder.Services.AddSingleton(new RentalRules(minDays, maxDays));
builder.Services.AddSingleton<RentalStore>();

var app = builder.Build();
app.MapRentalEndpoints();
app.Run();
