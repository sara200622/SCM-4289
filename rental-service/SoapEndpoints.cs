using System.Text;
using System.Xml;
using System.Xml.Linq;
using Grpc.Core;
using RentalContracts;

namespace RentalService;

/// <summary>
/// SOAP 1.1 endpoint (document/literal). One read-only operation, GetAvailability,
/// whose answer comes from Service B over gRPC. The WSDL is served at /soap?wsdl.
/// SOAP is meant to stay internal (not exposed outside the cluster), so it has no JWT.
/// </summary>
public static class SoapEndpoints
{
    private static readonly XNamespace SoapEnv = "http://schemas.xmlsoap.org/soap/envelope/";
    private static readonly XNamespace Ns = "urn:scm-4289:availability";

    public static void MapSoapEndpoints(this WebApplication app)
    {
        app.MapGet("/soap", GetWsdl);
        app.MapPost("/soap", HandleSoap);
    }

    private static IResult GetWsdl(HttpContext ctx)
    {
        if (!ctx.Request.Query.ContainsKey("wsdl"))
            return Results.Text("SOAP 1.1 endpoint. POST a SOAP envelope here. The contract is at /soap?wsdl",
                "text/plain", Encoding.UTF8);

        var wsdl = File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "availability.wsdl"));
        var location = $"{ctx.Request.Scheme}://{ctx.Request.Host}/soap";
        return Results.Text(wsdl.Replace("http://localhost:5001/soap", location), "text/xml", Encoding.UTF8);
    }

    private static async Task<IResult> HandleSoap(HttpContext ctx, Availability.AvailabilityClient grpc)
    {
        // limit the size of the request body
        var maxBody = ctx.Features.Get<Microsoft.AspNetCore.Http.Features.IHttpMaxRequestBodySizeFeature>();
        if (maxBody is { IsReadOnly: false }) maxBody.MaxRequestBodySize = 64 * 1024;

        string text;
        using (var sr = new StreamReader(ctx.Request.Body, Encoding.UTF8))
            text = await sr.ReadToEndAsync();

        XDocument doc;
        try
        {
            var settings = new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null };
            using var reader = XmlReader.Create(new StringReader(text), settings);
            doc = XDocument.Load(reader);
        }
        catch (XmlException)
        {
            return Fault("soap:Client", "The request is not well-formed XML.");
        }

        var root = doc.Root;
        if (root is null || root.Name.LocalName != "Envelope")
            return Fault("soap:Client", "Expected a SOAP Envelope.");
        if (root.Name.Namespace != SoapEnv)
            return Fault("soap:VersionMismatch", "Only SOAP 1.1 is supported.");

        var request = root.Element(SoapEnv + "Body")?.Elements().FirstOrDefault();
        if (request is null)
            return Fault("soap:Client", "The SOAP Body is empty.");
        if (request.Name != Ns + "GetAvailabilityRequest")
            return Fault("soap:Client",
                $"Unknown operation '{request.Name.LocalName}'. Supported: GetAvailabilityRequest.");

        var resourceId = request.Elements().FirstOrDefault(e => e.Name.LocalName == "resourceId")?.Value.Trim();
        if (string.IsNullOrEmpty(resourceId))
            return Fault("soap:Client", "resourceId is required.");

        try
        {
            var reply = await grpc.GetAvailabilityAsync(
                new GetAvailabilityRequest { ResourceId = resourceId }, deadline: DateTime.UtcNow.AddSeconds(3));

            var body = new XElement(Ns + "GetAvailabilityResponse",
                new XAttribute(XNamespace.Xmlns + "tns", Ns),
                new XElement(Ns + "resourceId", reply.ResourceId),
                new XElement(Ns + "remainingCapacity", reply.RemainingCapacity));
            return Xml(Envelope(body), 200);
        }
        catch (RpcException ex) when (ex.StatusCode == StatusCode.NotFound)
        {
            return Fault("soap:Client", ex.Status.Detail, resourceId);
        }
        catch (RpcException)
        {
            return Fault("soap:Server", "The credits service is unavailable.");
        }
    }

    private static XDocument Envelope(XElement bodyContent) =>
        new(new XDeclaration("1.0", "utf-8", null),
            new XElement(SoapEnv + "Envelope",
                new XAttribute(XNamespace.Xmlns + "soap", SoapEnv),
                new XElement(SoapEnv + "Body", bodyContent)));

    // SOAP 1.1: a Fault is sent with HTTP status 500
    private static IResult Fault(string code, string message, string? resourceId = null)
    {
        var fault = new XElement(SoapEnv + "Fault",
            new XElement("faultcode", code),
            new XElement("faultstring", message));
        if (resourceId is not null)
            fault.Add(new XElement("detail",
                new XElement(Ns + "ResourceNotFound",
                    new XAttribute(XNamespace.Xmlns + "tns", Ns),
                    new XElement(Ns + "resourceId", resourceId))));
        return Xml(Envelope(fault), 500);
    }

    private static IResult Xml(XDocument doc, int status) =>
        Results.Text(doc.Declaration + Environment.NewLine + doc.Root, "text/xml", Encoding.UTF8, status);
}
