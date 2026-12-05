using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using OpenTransport.Session;
using OpenTransport.Session.WebSocket;

// The OpenTransport.NET WebSocket host on loopback port 0, for test/loopback_test.dart.
// Usage: WebSocketHost <maxSessions> <pingSeconds>. Prints url=<ws url of /desk-ws>, then ready,
// then "closed <name>" for each session that ends. Stops when stdin closes.
if (
    args.Length != 2
    || !int.TryParse(args[0], CultureInfo.InvariantCulture, out var maxSessions)
    || !int.TryParse(args[1], CultureInfo.InvariantCulture, out var pingSeconds)
)
{
    await Console.Error.WriteLineAsync("usage: WebSocketHost <maxSessions> <pingSeconds>");
    return 2;
}

var builder = WebApplication.CreateBuilder();
builder.Logging.ClearProviders();
builder.WebHost.UseKestrel(kestrel => kestrel.Listen(IPAddress.Loopback, 0));
var app = builder.Build();
app.UseWebSockets();
var host = app.MapOpenTransportWebSocket(
    "desk",
    ["https://app.example"],
    new OpenTransport.Session.SessionOptions { WebSocketPingInterval = TimeSpan.FromSeconds(pingSeconds) },
    new MemberValidator(),
    new DeskCatalog(),
    maxSessions,
    new ItemHandler()
);
await app.StartAsync();
var bound = app.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!;
var address = new Uri(bound.Addresses.First());
Console.WriteLine($"url=ws://{address.Authority}/desk-ws");
Console.WriteLine("ready");

var stop = new CancellationTokenSource();
var serving = Task.Run(async () =>
{
    var running = new List<Task>();
    try
    {
        await foreach (var session in host.AcceptAsync(stop.Token))
        {
            running.Add(ServeAsync(session));
        }
    }
    catch (OperationCanceledException) when (stop.IsCancellationRequested)
    {
        // stdin closed: the host stops accepting.
    }

    await Task.WhenAll(running);
});
while (await Console.In.ReadLineAsync() is not null) { }
await stop.CancelAsync();
await host.DisposeAsync();
await serving;
await app.StopAsync();
await app.DisposeAsync();
return 0;

static async Task ServeAsync(WebSocketServerSession session)
{
    await using (session)
    {
        await session.Transport.WhenClosed;
        Console.WriteLine($"closed {session.Transport.CloseCode?.ToReason() ?? "none"}");
    }
}

/// <summary>One unary operation, <c>v1/items/get/{id}</c>.</summary>
internal sealed class DeskCatalog : IOperationCatalog
{
    private static readonly OperationDescriptor Get = new(
        "v1/items/get/{id}",
        CallShape.Unary,
        [new ParameterSlot("id", SlotKind.Uuid)],
        []
    );

    public string Version => "2.1";

    public bool TryGet(string key, out OperationDescriptor? operation)
    {
        operation = key == Get.Key ? Get : null;
        return operation is not null;
    }
}

/// <summary>Accepts the token <c>member</c> for 300 s; refuses every other token.</summary>
internal sealed class MemberValidator : ICredentialValidator
{
    public ValueTask<CredentialValidation> ValidateAsync(
        string? token,
        DateTimeOffset now,
        CancellationToken cancellationToken
    ) =>
        new(
            token == "member"
                ? CredentialValidation.Accept(
                    new SessionPrincipal("s1", "https://issuer.example", [], now),
                    now.AddSeconds(300)
                )
                : CredentialValidation.Refused
        );
}

/// <summary>Answers one MESSAGE holding the string <c>desk</c>, then END.</summary>
internal sealed class ItemHandler : IOperationHandler
{
    // "desk" as a MessagePack fixstr, and as a JSON string.
    private static readonly byte[] MessagePackDesk = [0xA4, 0x64, 0x65, 0x73, 0x6B];
    private static readonly byte[] JsonDesk = [0x22, 0x64, 0x65, 0x73, 0x6B, 0x22];

    public async ValueTask HandleAsync(OperationCall operation, CancellationToken cancellationToken)
    {
        var payload = operation.Codec == SessionCodecKind.MessagePack ? MessagePackDesk : JsonDesk;
        await operation.WriteMessageAsync(payload, cancellationToken);
        await operation.WriteEndAsync(cancellationToken);
    }
}
