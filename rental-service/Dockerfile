# Service A (rental: REST, SOAP, WebSocket). Build from the repository root:
#   docker build -f rental-service/Dockerfile -t scm-4289/rental-service:1.0.0 .
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY proto/ proto/
COPY contracts/ contracts/
COPY assignment-config.json ./
COPY rental-service/ rental-service/
RUN dotnet publish rental-service/RentalService.csproj -c Release -o /app/publish

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=build /app/publish .
ENV ASPNETCORE_HTTP_PORTS=
EXPOSE 5001
USER $APP_UID
# Runtime settings come from environment variables:
#   Services__B__Url  (address of Service B)    Jwt__Key  (secret signing key)
ENTRYPOINT ["dotnet", "RentalService.dll"]
