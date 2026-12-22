using System.Text;

namespace RentalService;

/// <summary>Serves the OpenAPI file (/openapi.yaml) and a Swagger UI page (/swagger).</summary>
public static class DocsEndpoints
{
    private const string SwaggerHtml = """
<!doctype html>
<html>
<head>
  <meta charset="utf-8">
  <title>SCM-4289 API</title>
  <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.17.14/swagger-ui.css">
</head>
<body>
  <div id="swagger-ui"></div>
  <script src="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.17.14/swagger-ui-bundle.js"></script>
  <script>
    window.ui = SwaggerUIBundle({ url: '/openapi.yaml', dom_id: '#swagger-ui' });
  </script>
</body>
</html>
""";

    public static void MapDocsEndpoints(this WebApplication app)
    {
        app.MapGet("/openapi.yaml", () =>
            Results.File(Path.Combine(AppContext.BaseDirectory, "openapi.yaml"), "application/yaml"));
        app.MapGet("/swagger", () => Results.Content(SwaggerHtml, "text/html", Encoding.UTF8));
    }
}
