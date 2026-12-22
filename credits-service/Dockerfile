# Service B (credits, gRPC). Build from the repository root:
#   docker build -f credits-service/Dockerfile -t scm-4289/credits-service:1.0.0 .
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY proto/ proto/
COPY assignment-config.json ./
COPY credits-service/ credits-service/
RUN dotnet publish credits-service/CreditsService.csproj -c Release -o /app/publish

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=build /app/publish .
ENV ASPNETCORE_HTTP_PORTS=
EXPOSE 5002
USER $APP_UID
ENTRYPOINT ["dotnet", "CreditsService.dll"]
