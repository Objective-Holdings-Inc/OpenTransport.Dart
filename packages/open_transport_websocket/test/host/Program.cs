using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.AspNetCore.Server.Kestrel.Core;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using OpenTransport.Session;
using OpenTransport.Session.WebSocket;

// The OpenTransport.NET WebSocket host on loopback port 0, for test/loopback_test.dart.
// Usage: WebSocketHost <maxSessions> <pingSeconds> <allowAnonymous: true|false> <refreshValidationSeconds> [http2|proxy-h2-auth|silent-tls|silent-h2|silent-http1|silent-h1-fallback-tls|silent-after-connect|h1-reset-before-101|h1-reset-after-101|proxy-silent-tls|proxy-silent-connect|proxy-refuse-403|proxy-oversized-headers|proxy-early-close] [--allow-origin <origin>].
// Prints url=<ws or wss url of /desk-ws>, optionally cert=<sha256 hex>, proxy=<host:port>, closed=<host:port>, then ready, then "closed <name>" for each session that ends. Stops
// when stdin closes.
string? allowedOrigin = null;
var positionalArgs = new List<string>();
for (var i = 0; i < args.Length; i++)
{
    if (args[i] == "--allow-origin")
    {
        if (i + 1 >= args.Length || allowedOrigin is not null)
        {
            await Console.Error.WriteLineAsync(
                "usage: --allow-origin <canonical http or https origin> may be specified once"
            );
            return 2;
        }
        allowedOrigin = args[++i];
        if (!IsCanonicalHttpOrigin(allowedOrigin))
        {
            await Console.Error.WriteLineAsync(
                "usage: --allow-origin requires a canonical http or https origin"
            );
            return 2;
        }
    }
    else
    {
        positionalArgs.Add(args[i]);
    }
}

var mode = positionalArgs.Count == 5 ? positionalArgs[4] : "http1";
if (
    (positionalArgs.Count != 4 && positionalArgs.Count != 5)
    || !int.TryParse(positionalArgs[0], CultureInfo.InvariantCulture, out var maxSessions)
    || !int.TryParse(positionalArgs[1], CultureInfo.InvariantCulture, out var pingSeconds)
    || !bool.TryParse(positionalArgs[2], out var allowAnonymous)
    || !int.TryParse(
        positionalArgs[3],
        CultureInfo.InvariantCulture,
        out var refreshValidationSeconds
    )
    || mode
        is not (
            "http1"
            or "http2"
            or "proxy-h2-auth"
            or "silent-tls"
            or "silent-h2"
            or "silent-http1"
            or "silent-h1-fallback-tls"
            or "silent-after-connect"
            or "h1-reset-before-101"
            or "h1-reset-after-101"
            or "proxy-silent-tls"
            or "proxy-silent-connect"
            or "proxy-refuse-403"
            or "proxy-oversized-headers"
            or "proxy-early-close"
        )
)
{
    await Console.Error.WriteLineAsync(
        "usage: WebSocketHost <maxSessions> <pingSeconds> <allowAnonymous> <refreshValidationSeconds> [http2|proxy-h2-auth|silent-tls|silent-h2|silent-http1|silent-h1-fallback-tls|silent-after-connect|h1-reset-before-101|h1-reset-after-101|proxy-silent-tls|proxy-silent-connect|proxy-refuse-403|proxy-oversized-headers|proxy-early-close]"
    );
    return 2;
}

if (
    mode
    is "silent-tls"
        or "silent-h2"
        or "silent-http1"
        or "silent-h1-fallback-tls"
        or "silent-after-connect"
        or "h1-reset-before-101"
        or "h1-reset-after-101"
        or "proxy-silent-tls"
        or "proxy-silent-connect"
        or "proxy-refuse-403"
        or "proxy-oversized-headers"
        or "proxy-early-close"
)
{
    using var silentCert =
        mode
            is "silent-h2"
                or "silent-h1-fallback-tls"
                or "silent-after-connect"
                or "h1-reset-before-101"
                or "h1-reset-after-101"
            ? CreateLoopbackCertificate()
            : null;
    using var listener = new TcpListener(IPAddress.Loopback, 0);
    listener.Start();
    var boundPort = ((IPEndPoint)listener.LocalEndpoint).Port;
    var scheme = mode switch
    {
        "silent-http1" => "ws",
        "proxy-silent-tls"
        or "proxy-silent-connect"
        or "proxy-refuse-403"
        or "proxy-oversized-headers"
        or "proxy-early-close" => "http",
        _ => "wss",
    };
    Console.WriteLine($"url={scheme}://127.0.0.1:{boundPort}/desk-ws");
    if (silentCert is not null)
    {
        Console.WriteLine($"cert={Convert.ToHexStringLower(silentCert.GetCertHash(HashAlgorithmName.SHA256))}");
    }
    Console.WriteLine("ready");
    using var silentStop = new CancellationTokenSource();
    var checkClosed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
    var resetNow = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
    var connectionCount = 0;
    var silentLoop = Task.Run(async () =>
    {
        var clients = new List<IDisposable>();
        try
        {
            while (!silentStop.IsCancellationRequested)
            {
                var tcp = await listener.AcceptTcpClientAsync(silentStop.Token);
                clients.Add(tcp);
                var connIndex = Interlocked.Increment(ref connectionCount);
                if (mode == "silent-h2")
                {
                    _ = Task.Run(async () =>
                    {
                        try
                        {
                            var ssl = new SslStream(tcp.GetStream(), leaveInnerStreamOpen: false);
                            clients.Add(ssl);
                            await ssl.AuthenticateAsServerAsync(
                                new SslServerAuthenticationOptions
                                {
                                    ServerCertificate = silentCert,
                                    ApplicationProtocols = [SslApplicationProtocol.Http2],
                                },
                                silentStop.Token
                            );
                            // Complete TLS ALPN h2, then stay silent until client closes (proving socket cleanup).
                            var buf = new byte[256];
                            while (await ssl.ReadAsync(buf, silentStop.Token) > 0) { }
                            Console.WriteLine("peer-closed");
                        }
                        catch (Exception)
                        {
                            Console.WriteLine("peer-closed");
                        }
                    });
                }
                else if (mode == "silent-h1-fallback-tls")
                {
                    _ = Task.Run(async () =>
                    {
                        if (connIndex == 1)
                        {
                            // First connection: negotiate http/1.1 ALPN so the client falls back to HTTPS HTTP/1.1.
                            try
                            {
                                var ssl = new SslStream(tcp.GetStream(), leaveInnerStreamOpen: false);
                                clients.Add(ssl);
                                await ssl.AuthenticateAsServerAsync(
                                    new SslServerAuthenticationOptions
                                    {
                                        ServerCertificate = silentCert,
                                        ApplicationProtocols = [SslApplicationProtocol.Http11],
                                    },
                                    silentStop.Token
                                );
                                var buf = new byte[256];
                                while (await ssl.ReadAsync(buf, silentStop.Token) > 0) { }
                            }
                            catch (Exception) { }
                        }
                        else
                        {
                            // Second connection: report acceptance and stall mid-TLS until the client closes on connectTimeout.
                            Console.WriteLine("fallback-accepted");
                            try
                            {
                                var stream = tcp.GetStream();
                                var buf = new byte[256];
                                while (await stream.ReadAsync(buf, silentStop.Token) > 0) { }
                                Console.WriteLine("peer-closed");
                            }
                            catch (Exception)
                            {
                                Console.WriteLine("peer-closed");
                            }
                        }
                    });
                }
                else if (mode is "h1-reset-before-101" or "h1-reset-after-101")
                {
                    _ = Task.Run(async () =>
                    {
                        try
                        {
                            var ssl = new SslStream(tcp.GetStream(), leaveInnerStreamOpen: false);
                            clients.Add(ssl);
                            await ssl.AuthenticateAsServerAsync(
                                new SslServerAuthenticationOptions
                                {
                                    ServerCertificate = silentCert,
                                    ApplicationProtocols = [SslApplicationProtocol.Http11],
                                },
                                silentStop.Token
                            );
                            if (connIndex == 1)
                            {
                                // First connection negotiates http/1.1 so the client falls back to HTTP/1.1.
                                var buf = new byte[256];
                                while (await ssl.ReadAsync(buf, silentStop.Token) > 0) { }
                                return;
                            }

                            // Second connection: read the HTTP/1.1 WebSocket upgrade request headers.
                            var head = new List<byte>();
                            var one = new byte[1];
                            var foundEnd = false;
                            while (head.Count < 16384)
                            {
                                var n = await ssl.ReadAsync(one, silentStop.Token);
                                if (n == 0)
                                {
                                    break;
                                }
                                head.Add(one[0]);
                                var len = head.Count;
                                if (
                                    len >= 4
                                    && head[len - 4] == 0x0D
                                    && head[len - 3] == 0x0A
                                    && head[len - 2] == 0x0D
                                    && head[len - 1] == 0x0A
                                )
                                {
                                    foundEnd = true;
                                    break;
                                }
                            }
                            if (!foundEnd)
                            {
                                Console.WriteLine(
                                    "unexpected-error: IncompleteUpgradeRequest: client closed before HTTP headers ended"
                                );
                                return;
                            }

                            if (mode == "h1-reset-after-101")
                            {
                                var text = System.Text.Encoding.ASCII.GetString(head.ToArray());
                                string? key = null;
                                foreach (var reqLine in text.Split("\r\n"))
                                {
                                    if (
                                        reqLine.StartsWith(
                                            "Sec-WebSocket-Key:",
                                            StringComparison.OrdinalIgnoreCase
                                        )
                                    )
                                    {
                                        key = reqLine[(reqLine.IndexOf(':') + 1)..].Trim();
                                        break;
                                    }
                                }
                                var accept = Convert.ToBase64String(
                                    SHA1.HashData(
                                        System.Text.Encoding.ASCII.GetBytes(
                                            $"{key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
                                        )
                                    )
                                );
                                var resp = System.Text.Encoding.ASCII.GetBytes(
                                    "HTTP/1.1 101 Switching Protocols\r\n"
                                        + "Upgrade: websocket\r\n"
                                        + "Connection: Upgrade\r\n"
                                        + $"Sec-WebSocket-Accept: {accept}\r\n"
                                        + "Sec-WebSocket-Protocol: opentransport.1.msgpack\r\n"
                                        + "\r\n"
                                );
                                await ssl.WriteAsync(resp, silentStop.Token);
                                await ssl.FlushAsync(silentStop.Token);
                                await resetNow.Task.WaitAsync(silentStop.Token);
                            }

                            // Force an immediate TCP RST so the peer observes a socket/TLS error.
                            tcp.Client.LingerState = new LingerOption(true, 0);
                            tcp.Close();
                            Console.WriteLine("reset-sent");
                        }
                        catch (Exception ex)
                        {
                            if (connIndex == 1 || silentStop.IsCancellationRequested)
                            {
                                return;
                            }
                            Console.WriteLine($"unexpected-error: {ex.GetType().Name}: {ex.Message}");
                        }
                    });
                }
                else if (
                    mode
                    is "proxy-silent-tls"
                        or "proxy-silent-connect"
                        or "proxy-refuse-403"
                        or "proxy-oversized-headers"
                        or "proxy-early-close"
                )
                {
                    _ = Task.Run(async () =>
                    {
                        try
                        {
                            var stream = tcp.GetStream();
                            if (mode == "proxy-silent-connect")
                            {
                                // Accept TCP and never answer CONNECT until the client closes on timeout.
                                var buf = new byte[256];
                                while (await stream.ReadAsync(buf, silentStop.Token) > 0) { }
                                Console.WriteLine("peer-closed");
                                return;
                            }

                            var head = new List<byte>();
                            var one = new byte[1];
                            while (head.Count < 16384)
                            {
                                var n = await stream.ReadAsync(one, silentStop.Token);
                                if (n == 0)
                                {
                                    Console.WriteLine("peer-closed");
                                    return;
                                }
                                head.Add(one[0]);
                                var len = head.Count;
                                if (
                                    len >= 4
                                    && head[len - 4] == 0x0D
                                    && head[len - 3] == 0x0A
                                    && head[len - 2] == 0x0D
                                    && head[len - 1] == 0x0A
                                )
                                {
                                    break;
                                }
                            }

                            if (mode == "proxy-refuse-403")
                            {
                                var resp = System.Text.Encoding.ASCII.GetBytes(
                                    "HTTP/1.1 403 Forbidden\r\n\r\n"
                                );
                                await stream.WriteAsync(resp, silentStop.Token);
                                await stream.FlushAsync(silentStop.Token);
                                tcp.Close();
                                return;
                            }

                            if (mode == "proxy-early-close")
                            {
                                var resp = System.Text.Encoding.ASCII.GetBytes(
                                    "HTTP/1.1 200 Connection Established\r\n"
                                );
                                await stream.WriteAsync(resp, silentStop.Token);
                                await stream.FlushAsync(silentStop.Token);
                                tcp.Close();
                                return;
                            }

                            if (mode == "proxy-oversized-headers")
                            {
                                var pad = new string('a', 1000);
                                var sb = new System.Text.StringBuilder();
                                sb.Append("HTTP/1.1 200 Connection Established\r\n");
                                for (var i = 0; i < 18; i++)
                                {
                                    sb.Append("X-Pad: ").Append(pad).Append("\r\n");
                                }
                                sb.Append("\r\n");
                                var resp = System.Text.Encoding.ASCII.GetBytes(sb.ToString());
                                await stream.WriteAsync(resp, silentStop.Token);
                                await stream.FlushAsync(silentStop.Token);
                                var buf = new byte[256];
                                while (await stream.ReadAsync(buf, silentStop.Token) > 0) { }
                                Console.WriteLine("peer-closed");
                                return;
                            }

                            var ok = System.Text.Encoding.ASCII.GetBytes(
                                "HTTP/1.1 200 Connection Established\r\n\r\n"
                            );
                            await stream.WriteAsync(ok, silentStop.Token);
                            await stream.FlushAsync(silentStop.Token);
                            Console.WriteLine("tunnel-established");

                            // Stall during origin TLS handshake until the client closes the owned RawSocket.
                            var drain = new byte[256];
                            while (await stream.ReadAsync(drain, silentStop.Token) > 0) { }
                            Console.WriteLine("peer-closed");
                        }
                        catch (Exception)
                        {
                            Console.WriteLine("peer-closed");
                        }
                    });
                }
                else if (mode == "silent-after-connect")
                {
                    _ = Task.Run(async () =>
                    {
                        try
                        {
                            tcp.ReceiveBufferSize = 8192;
                            var rawStream = tcp.GetStream();
                            var ssl = new SslStream(rawStream, leaveInnerStreamOpen: true);
                            clients.Add(ssl);
                            await ssl.AuthenticateAsServerAsync(
                                new SslServerAuthenticationOptions
                                {
                                    ServerCertificate = silentCert,
                                    ApplicationProtocols = [SslApplicationProtocol.Http2],
                                },
                                silentStop.Token
                            );
                            // Advertise SETTINGS_ENABLE_CONNECT_PROTOCOL = 1 and a 16 MiB initial stream
                            // window plus a 16 MiB connection WINDOW_UPDATE so client writes fill TCP
                            // buffers rather than stalling on HTTP/2 flow control.
                            byte[] settings =
                            [
                                0x00, 0x00, 0x0C, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00,
                                0x00, 0x08, 0x00, 0x00, 0x00, 0x01,
                                0x00, 0x04, 0x01, 0x00, 0x00, 0x00,
                            ];
                            byte[] windowUpdate =
                            [
                                0x00, 0x00, 0x04, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00,
                                0x01, 0x00, 0x00, 0x00,
                            ];
                            await ssl.WriteAsync(settings, silentStop.Token);
                            await ssl.WriteAsync(windowUpdate, silentStop.Token);
                            await ssl.FlushAsync(silentStop.Token);

                            // Read client 24-byte HTTP/2 preface.
                            var preface = new byte[24];
                            await ssl.ReadExactlyAsync(preface, silentStop.Token);

                            // Read frames until stream 1 HEADERS (Extended CONNECT).
                            var header = new byte[9];
                            while (true)
                            {
                                await ssl.ReadExactlyAsync(header, silentStop.Token);
                                var length = (header[0] << 16) | (header[1] << 8) | header[2];
                                var type = header[3];
                                var streamId =
                                    ((header[5] & 0x7F) << 24)
                                    | (header[6] << 16)
                                    | (header[7] << 8)
                                    | header[8];
                                if (length > 0)
                                {
                                    var payload = new byte[length];
                                    await ssl.ReadExactlyAsync(payload, silentStop.Token);
                                }
                                if (type == 0x01 && streamId == 1)
                                {
                                    break;
                                }
                            }

                            // Reply :status 200 + sec-websocket-protocol: opentransport.1.msgpack on stream 1.
                            var hpack = new List<byte> { 0x88, 0x00, 22 };
                            hpack.AddRange(System.Text.Encoding.ASCII.GetBytes("sec-websocket-protocol"));
                            hpack.Add(23);
                            hpack.AddRange(System.Text.Encoding.ASCII.GetBytes("opentransport.1.msgpack"));
                            var resp = new byte[9 + hpack.Count];
                            resp[0] = (byte)(hpack.Count >> 16);
                            resp[1] = (byte)(hpack.Count >> 8);
                            resp[2] = (byte)hpack.Count;
                            resp[3] = 0x01; // HEADERS
                            resp[4] = 0x04; // END_HEADERS
                            resp[8] = 0x01; // stream 1
                            hpack.CopyTo(resp, 9);
                            await ssl.WriteAsync(resp, silentStop.Token);
                            await ssl.FlushAsync(silentStop.Token);

                            // Stop reading TCP completely so the client's send buffer saturates and TLS
                            // close_notify cannot flush; wait until the test asks to probe teardown.
                            await checkClosed.Task.WaitAsync(silentStop.Token);
                            var probe = new byte[64];
                            for (var i = 0; i < 60; i++)
                            {
                                await rawStream.WriteAsync(probe, silentStop.Token);
                                await rawStream.FlushAsync(silentStop.Token);
                                await Task.Delay(50, silentStop.Token);
                            }
                            Console.WriteLine("still-open");
                        }
                        catch (Exception)
                        {
                            Console.WriteLine("peer-closed");
                        }
                    });
                }
                else
                {
                    _ = Task.Run(async () =>
                    {
                        try
                        {
                            var stream = tcp.GetStream();
                            var buf = new byte[256];
                            while (await stream.ReadAsync(buf, silentStop.Token) > 0) { }
                            Console.WriteLine("peer-closed");
                        }
                        catch (Exception)
                        {
                            Console.WriteLine("peer-closed");
                        }
                    });
                }
            }
        }
        catch (OperationCanceledException) { }
        finally
        {
            foreach (var c in clients)
            {
                c.Dispose();
            }
        }
    });
    string? controlLine;
    while ((controlLine = await Console.In.ReadLineAsync()) is not null)
    {
        if (controlLine == "check-closed")
        {
            checkClosed.TrySetResult();
        }
        else if (controlLine == "reset-now")
        {
            resetNow.TrySetResult();
        }
    }
    await silentStop.CancelAsync();
    listener.Stop();
    await silentLoop;
    return 0;
}

var http2Only = mode is "http2" or "proxy-h2-auth";
using var certificate = http2Only ? CreateLoopbackCertificate() : null;

var builder = WebApplication.CreateBuilder();
builder.Logging.ClearProviders();
builder.WebHost.UseKestrel(kestrel =>
{
    if (http2Only)
    {
        kestrel.Listen(
            IPAddress.Loopback,
            0,
            listen =>
            {
                listen.Protocols = HttpProtocols.Http2;
                listen.UseHttps(certificate!);
            }
        );
    }
    else
    {
        kestrel.Listen(IPAddress.Loopback, 0);
    }
});
var app = builder.Build();
if (mode == "proxy-h2-auth")
{
    app.Use(async (context, next) =>
    {
        Console.WriteLine(
            context.Request.Headers.ContainsKey("Proxy-Authorization")
                ? "origin-saw-proxy-auth"
                : "origin-no-proxy-auth"
        );
        await next();
    });
}
app.UseWebSockets();
var host = app.MapOpenTransportWebSocket(
    "desk",
    [allowedOrigin ?? "https://app.example"],
    new OpenTransport.Session.SessionOptions
    {
        WebSocketPingInterval = TimeSpan.FromSeconds(pingSeconds),
        AllowAnonymous = allowAnonymous,
        RefreshValidationDeadline = TimeSpan.FromSeconds(refreshValidationSeconds),
    },
    new MemberValidator(),
    new DeskCatalog(),
    maxSessions,
    new ItemHandler()
);
await app.StartAsync();
var bound = app.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!;
var address = new Uri(bound.Addresses.First());
Console.WriteLine($"url={(http2Only ? "wss" : "ws")}://{address.Authority}/desk-ws");
if (certificate is not null)
{
    Console.WriteLine($"cert={Convert.ToHexStringLower(certificate.GetCertHash(HashAlgorithmName.SHA256))}");
}

var stop = new CancellationTokenSource();
TcpListener? proxyListener = null;
Task? proxyTask = null;
if (mode == "proxy-h2-auth")
{
    // Allocate a closed loopback port for failover tests.
    using var closedProbe = new TcpListener(IPAddress.Loopback, 0);
    closedProbe.Start();
    var closedPort = ((IPEndPoint)closedProbe.LocalEndpoint).Port;
    closedProbe.Stop();

    proxyListener = new TcpListener(IPAddress.Loopback, 0);
    proxyListener.Start();
    var proxyPort = ((IPEndPoint)proxyListener.LocalEndpoint).Port;
    Console.WriteLine($"proxy=127.0.0.1:{proxyPort}");
    Console.WriteLine($"closed=127.0.0.1:{closedPort}");

    var expectedAuth =
        "Basic "
        + Convert.ToBase64String(System.Text.Encoding.UTF8.GetBytes("proxyuser:p@ss:word"));
    var originPort = address.Port;
    proxyTask = Task.Run(async () =>
    {
        var relays = new List<Task>();
        try
        {
            while (!stop.IsCancellationRequested)
            {
                var client = await proxyListener.AcceptTcpClientAsync(stop.Token);
                relays.Add(
                    Task.Run(async () =>
                    {
                        using (client)
                        {
                            try
                            {
                                var clientStream = client.GetStream();
                                var head = new List<byte>();
                                var one = new byte[1];
                                var foundEnd = false;
                                while (head.Count < 16384)
                                {
                                    var n = await clientStream.ReadAsync(one, stop.Token);
                                    if (n == 0)
                                    {
                                        break;
                                    }
                                    head.Add(one[0]);
                                    var len = head.Count;
                                    if (
                                        len >= 4
                                        && head[len - 4] == 0x0D
                                        && head[len - 3] == 0x0A
                                        && head[len - 2] == 0x0D
                                        && head[len - 1] == 0x0A
                                    )
                                    {
                                        foundEnd = true;
                                        break;
                                    }
                                }
                                if (!foundEnd)
                                {
                                    return;
                                }
                                var reqText = System.Text.Encoding.ASCII.GetString(head.ToArray());
                                string? proxyAuth = null;
                                foreach (var line in reqText.Split("\r\n"))
                                {
                                    if (
                                        line.StartsWith(
                                            "Proxy-Authorization:",
                                            StringComparison.OrdinalIgnoreCase
                                        )
                                    )
                                    {
                                        proxyAuth = line[(line.IndexOf(':') + 1)..].Trim();
                                        break;
                                    }
                                }
                                if (proxyAuth != expectedAuth)
                                {
                                    var deny = System.Text.Encoding.ASCII.GetBytes(
                                        "HTTP/1.1 407 Proxy Authentication Required\r\n\r\n"
                                    );
                                    await clientStream.WriteAsync(deny, stop.Token);
                                    await clientStream.FlushAsync(stop.Token);
                                    Console.WriteLine("proxy-auth-failed");
                                    return;
                                }

                                using var origin = new TcpClient();
                                await origin.ConnectAsync(IPAddress.Loopback, originPort, stop.Token);
                                var originStream = origin.GetStream();
                                Console.WriteLine("proxy-auth-ok");
                                var ok = System.Text.Encoding.ASCII.GetBytes(
                                    "HTTP/1.1 200 Connection Established\r\n\r\n"
                                );
                                await clientStream.WriteAsync(ok, stop.Token);
                                await clientStream.FlushAsync(stop.Token);

                                var c2o = clientStream.CopyToAsync(originStream, stop.Token);
                                var o2c = originStream.CopyToAsync(clientStream, stop.Token);
                                await Task.WhenAny(c2o, o2c);
                                origin.Close();
                                client.Close();
                                try
                                {
                                    await Task.WhenAll(c2o, o2c);
                                }
                                catch (Exception) { }
                            }
                            catch (Exception) { }
                        }
                    })
                );
            }
        }
        catch (OperationCanceledException) when (stop.IsCancellationRequested) { }
        catch (SocketException) when (stop.IsCancellationRequested) { }
        finally
        {
            await Task.WhenAll(relays);
        }
    });
}
Console.WriteLine("ready");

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
proxyListener?.Stop();
if (proxyTask is not null)
{
    await proxyTask;
}
await host.DisposeAsync();
await serving;
await app.StopAsync();
await app.DisposeAsync();
return 0;

static bool IsCanonicalHttpOrigin(string origin)
{
    if (string.IsNullOrEmpty(origin) || origin.EndsWith('/'))
    {
        return false;
    }

    foreach (var ch in origin)
    {
        if (ch < 0x21 || ch > 0x7E)
        {
            return false;
        }
    }

    if (!Uri.TryCreate(origin, UriKind.Absolute, out var uri))
    {
        return false;
    }

    if (uri.Scheme is not ("http" or "https"))
    {
        return false;
    }

    if (
        string.IsNullOrEmpty(uri.Host)
        || uri.Port <= 0
        || !string.IsNullOrEmpty(uri.UserInfo)
        || uri.AbsolutePath != "/"
        || !string.IsNullOrEmpty(uri.Query)
        || !string.IsNullOrEmpty(uri.Fragment)
    )
    {
        return false;
    }

    return string.Equals(
        uri.GetLeftPart(UriPartial.Authority),
        origin,
        StringComparison.Ordinal
    );
}

static X509Certificate2 CreateLoopbackCertificate()
{
    using var key = ECDsa.Create(ECCurve.NamedCurves.nistP256);
    var distinguished = new X500DistinguishedNameBuilder();
    distinguished.AddCommonName("127.0.0.1");
    var request = new CertificateRequest(distinguished.Build(), key, HashAlgorithmName.SHA256);
    var san = new SubjectAlternativeNameBuilder();
    san.AddIpAddress(IPAddress.Loopback);
    san.AddIpAddress(IPAddress.IPv6Loopback);
    request.CertificateExtensions.Add(san.Build());
    request.CertificateExtensions.Add(
        new X509KeyUsageExtension(X509KeyUsageFlags.DigitalSignature, critical: false)
    );
    using var issued = request.CreateSelfSigned(
        DateTimeOffset.UtcNow.AddHours(-1),
        DateTimeOffset.UtcNow.AddDays(1)
    );
    var pfx = issued.Export(X509ContentType.Pfx);
    return X509CertificateLoader.LoadPkcs12(
        pfx,
        ReadOnlySpan<char>.Empty,
        X509KeyStorageFlags.Exportable
    );
}

static async Task ServeAsync(WebSocketServerSession session)
{
    await using (session)
    {
        await session.Transport.WhenClosed;
        Console.WriteLine($"closed {session.Transport.CloseCode?.ToReason() ?? "none"}");
    }
}

/// <summary>
/// Two unary operations: <c>v1/items/get/{id}</c> and <c>v1/public/welcome</c>, which the catalog marks
/// anonymous (OT-CAT-120).
/// </summary>
internal sealed class DeskCatalog : IOperationCatalog
{
    private static readonly OperationDescriptor Get = new(
        "v1/items/get/{id}",
        CallShape.Unary,
        [new ParameterSlot("id", SlotKind.Uuid)],
        ["member"]
    );

    private static readonly OperationDescriptor Welcome = new(
        "v1/public/welcome",
        CallShape.Unary,
        [],
        null
    );

    public string Version => "2.1";

    public bool TryGet(string key, out OperationDescriptor? operation)
    {
        operation = key == Get.Key ? Get : key == Welcome.Key ? Welcome : null;
        return operation is not null;
    }
}

/// <summary>
/// Accepts the token <c>member</c> for 300 s. The token <c>stall</c> never returns and does not observe
/// cancellation (OT-SES-261). Every other token is refused.
/// </summary>
internal sealed class MemberValidator : ICredentialValidator
{
    private readonly TaskCompletionSource<CredentialValidation> _never = new(
        TaskCreationOptions.RunContinuationsAsynchronously
    );

    public ValueTask<CredentialValidation> ValidateAsync(
        string? token,
        DateTimeOffset now,
        CancellationToken cancellationToken
    ) =>
        token switch
        {
            "stall" => new(_never.Task),
            "member" => new(
                CredentialValidation.Accept(
                    new SessionPrincipal("s1", "https://issuer.example", ["member"], now),
                    now.AddSeconds(300)
                )
            ),
            _ => new(CredentialValidation.Refused),
        };
}

/// <summary>
/// Answers one MESSAGE, then END: the string <c>welcome</c> for <c>v1/public/welcome</c>, the string
/// <c>desk</c> for every other operation.
/// </summary>
internal sealed class ItemHandler : IOperationHandler
{
    // "desk" and "welcome" as a MessagePack fixstr, and as a JSON string.
    private static readonly byte[] MessagePackDesk = [0xA4, 0x64, 0x65, 0x73, 0x6B];
    private static readonly byte[] JsonDesk = [0x22, 0x64, 0x65, 0x73, 0x6B, 0x22];
    private static readonly byte[] MessagePackWelcome = [0xA7, 0x77, 0x65, 0x6C, 0x63, 0x6F, 0x6D, 0x65];
    private static readonly byte[] JsonWelcome = [0x22, 0x77, 0x65, 0x6C, 0x63, 0x6F, 0x6D, 0x65, 0x22];

    public async ValueTask HandleAsync(OperationCall operation, CancellationToken cancellationToken)
    {
        var messagePack = operation.Codec == SessionCodecKind.MessagePack;
        var payload = operation.Operation.Key == "v1/public/welcome"
            ? (messagePack ? MessagePackWelcome : JsonWelcome)
            : (messagePack ? MessagePackDesk : JsonDesk);
        await operation.WriteMessageAsync(payload, cancellationToken);
        await operation.WriteEndAsync(cancellationToken);
    }
}
