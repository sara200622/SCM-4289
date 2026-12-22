using System.Text;
using Grpc.Net.Client;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.IdentityModel.Tokens;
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
builder.Services.AddSingleton<SubscriptionHub>();

// ---- JWT security: the signing key is a secret supplied at runtime (env var Jwt__Key) ----
var jwtKey = builder.Configuration["Jwt:Key"];
if (string.IsNullOrWhiteSpace(jwtKey) || jwtKey.Length < 32)
    throw new InvalidOperationException(
        "Jwt__Key is missing or too short. Start the service with run-rental-service.cmd, which creates it.");
var issuer = builder.Configuration["Jwt:Issuer"] ?? "scm-4289-auth";
var audience = builder.Configuration["Jwt:Audience"] ?? "scm-4289-api";

builder.Services
    .AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.MapInboundClaims = false;
        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuerSigningKey = true,
            IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(jwtKey)),
            ValidateIssuer = true,
            ValidIssuer = issuer,
            ValidateAudience = true,
            ValidAudience = audience,
            ValidateLifetime = true,
            RequireExpirationTime = true,
            ClockSkew = TimeSpan.Zero,
            ValidAlgorithms = new[] { SecurityAlgorithms.HmacSha256 },
            NameClaimType = "sub",
            RoleClaimType = "role"
        };
    });

builder.Services.AddAuthorizationBuilder()
    .AddPolicy("AdminOnly", policy => policy.RequireRole("admin"));

var app = builder.Build();

app.UseWebSockets();
app.UseAuthentication();
app.UseAuthorization();

app.MapRentalEndpoints();
app.MapWebSocketEndpoints();
app.MapSoapEndpoints();
app.MapDocsEndpoints();
app.Run();
