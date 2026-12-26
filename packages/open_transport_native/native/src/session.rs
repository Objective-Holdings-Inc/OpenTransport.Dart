//! A client WebTransport over HTTP/3 session (draft-ietf-webtrans-http3) on one QUIC connection.
//! Negotiates with RFC 9297 servers and with servers that still expect the draft H3_DATAGRAM
//! codepoint and the draft-02 version header.

use std::net::SocketAddr;
use std::sync::Arc;
use std::time::Duration;

use quinn::crypto::rustls::QuicClientConfig;
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::crypto::{verify_tls12_signature, verify_tls13_signature, CryptoProvider};
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::{DigitallySignedStruct, SignatureScheme};
use tokio::sync::{watch, Mutex};

use crate::h3;

const ADDRESS_TIMEOUT: Duration = Duration::from_secs(4);
const CLOSE_ACK_TIMEOUT: Duration = Duration::from_secs(5);
const MAX_INFORMATIONAL_RESPONSES: usize = 8;

/// Total attempts for the bounded pre-session retry on HTTP/3 `H3_SETTINGS_ERROR` (`0x109` / 265):
/// 1 initial attempt plus 2 retries.
const H3_SETTINGS_RETRY_MAX_ATTEMPTS: usize = 3;
/// Backoff before retry 1 (25 ms) and retry 2 (75 ms).
const H3_SETTINGS_RETRY_BACKOFFS: [Duration; 2] =
    [Duration::from_millis(25), Duration::from_millis(75)];

/// Idle timeout bounds of OT-SES-021, in milliseconds: 30 s through 1 h.
pub const IDLE_MIN_MS: u128 = 30_000;
pub const IDLE_MAX_MS: u128 = 3_600_000;
/// Keep-alive bounds of OT-SES-021, in milliseconds: 1 s through 10 s.
pub const KEEP_ALIVE_MIN_MS: u128 = 1_000;
pub const KEEP_ALIVE_MAX_MS: u128 = 10_000;

#[derive(Debug)]
pub enum ConnectError {
    /// The server answered the CONNECT with a non-2xx status.
    Rejected(u16),
    Failed(String),
}

impl<E: std::fmt::Display> From<E> for ConnectError {
    fn from(error: E) -> Self {
        ConnectError::Failed(error.to_string())
    }
}

enum AttemptError {
    /// Peer aborted the initial HTTP/3 `CONNECT` stream with `H3_SETTINGS_ERROR` (`0x109` / 265)
    /// (`RESET_STREAM` / `STOP_SENDING`) before a WebTransport session was established.
    H3SettingsError(String),
    Terminal(ConnectError),
}

impl AttemptError {
    fn terminal(error: impl std::fmt::Display) -> Self {
        Self::Terminal(ConnectError::Failed(error.to_string()))
    }
}

/// True only when the peer reset the initial HTTP/3 `CONNECT` receive stream with
/// `H3_SETTINGS_ERROR` (`0x109` / 265). Connection-level `CONNECTION_CLOSE`
/// (`ApplicationClosed` / `ConnectionClosed`), TLS errors, timeouts, and other stream reset codes
/// return `false`.
fn is_h3_settings_read_error(error: &quinn::ReadError) -> bool {
    matches!(
        error,
        quinn::ReadError::Reset(code) if code.into_inner() == h3::H3_SETTINGS_ERROR
    )
}

/// True only when the peer stopped the initial HTTP/3 `CONNECT` send stream with
/// `H3_SETTINGS_ERROR` (`0x109` / 265). Connection-level `CONNECTION_CLOSE`
/// (`ApplicationClosed` / `ConnectionClosed`), TLS errors, timeouts, and other stop codes
/// return `false`.
fn is_h3_settings_write_error(error: &quinn::WriteError) -> bool {
    matches!(
        error,
        quinn::WriteError::Stopped(code) if code.into_inner() == h3::H3_SETTINGS_ERROR
    )
}

/// Inspects a [`h3::ReadFrameError`] from the initial HTTP/3 `CONNECT` receive stream for a typed
/// `quinn::ReadError::Reset(H3_SETTINGS_ERROR)` wrapped inside `std::io::Error` by `quinn`'s
/// `AsyncRead` implementation (`From<quinn::ReadError> for std::io::Error`).
fn is_h3_settings_frame_error(error: &h3::ReadFrameError) -> bool {
    match error {
        h3::ReadFrameError::Io(io_error) => io_error
            .get_ref()
            .and_then(|inner| inner.downcast_ref::<quinn::ReadError>())
            .is_some_and(is_h3_settings_read_error),
        h3::ReadFrameError::Protocol(_) => false,
    }
}

pub struct ConnectOptions {
    pub url: String,
    /// Dial this host instead of the URL host; SNI stays the URL host.
    pub connect_host: Option<String>,
    pub certificate_hashes: Vec<[u8; 32]>,
    /// Dangerous test option. Off unless the caller sets it. Skips name and chain checks.
    /// Handshake signatures are still verified.
    pub allow_any_certificate: bool,
    pub headers: Vec<(String, String)>,
    pub idle: Duration,
    pub keep_alive: Duration,
    pub connect_timeout: Duration,
}

/// What ended the session, as observed on the CONNECT stream.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CloseEvent {
    /// The CONNECT stream is still open.
    Pending,
    /// A CLOSE_WEBTRANSPORT_SESSION capsule was read.
    Capsule { code: u32, reason: Vec<u8> },
    /// The connection ended with no capsule (OT-SES-242).
    Abrupt,
}

pub struct Session {
    connection: quinn::Connection,
    session_id: u64,
    connect_send: Arc<Mutex<quinn::SendStream>>,
    closed: watch::Receiver<CloseEvent>,
    peer_closed: watch::Receiver<bool>,
    /// The first WebTransport bidirectional stream, opened during connect. Taken once.
    control: Mutex<Option<(quinn::SendStream, quinn::RecvStream)>>,
    _endpoint: quinn::Endpoint,
}

/// Returns the backoff delay before the next retry when `attempt` is eligible for a retry and
/// `remaining` connect timeout budget strictly exceeds that delay.
fn retry_backoff_delay(attempt: usize, remaining: Duration) -> Option<Duration> {
    let delay = *H3_SETTINGS_RETRY_BACKOFFS.get(attempt)?;
    (remaining > delay).then_some(delay)
}

/// Refuses an idle timeout or keep-alive interval outside OT-SES-021.
pub fn check_timeouts(idle: Duration, keep_alive: Duration) -> Result<(), String> {
    let idle_ms = idle.as_millis();
    if !(IDLE_MIN_MS..=IDLE_MAX_MS).contains(&idle_ms) {
        return Err("idle timeout is outside 30s..=1h".into());
    }
    let keep_ms = keep_alive.as_millis();
    if !(KEEP_ALIVE_MIN_MS..=KEEP_ALIVE_MAX_MS).contains(&keep_ms) {
        return Err("keep-alive interval is outside 1s..=10s".into());
    }
    Ok(())
}

impl Session {
    pub async fn connect(options: ConnectOptions) -> Result<Session, ConnectError> {
        check_timeouts(options.idle, options.keep_alive)?;
        let target = Target::parse(&options.url)?;
        let tls = tls_config(&options)?;
        // Datagram receive stays at Quinn's default so the HTTP/3 datagram settings
        // can be offered. `refuse_datagrams` closes on the first one (OT-SES-020).
        let mut transport = quinn::TransportConfig::default();
        transport
            // Server-opened bidirectional streams are not part of this client (OT-SES-020).
            // Unidirectional credit stays so the server can send its HTTP/3 control and QPACK
            // streams. A WebTransport stream on that credit is stopped in `accept_uni_streams`.
            .max_concurrent_bidi_streams(0u32.into())
            .max_concurrent_uni_streams(16u32.into())
            .keep_alive_interval(Some(options.keep_alive))
            .max_idle_timeout(Some(options.idle.try_into()?));
        let mut client = quinn::ClientConfig::new(Arc::new(QuicClientConfig::try_from(tls)?));
        client.transport_config(Arc::new(transport));

        let deadline = tokio::time::Instant::now() + options.connect_timeout;
        let dial_host = options.connect_host.as_deref().unwrap_or(&target.host);
        let addresses = resolve_addresses(dial_host, target.port, deadline).await?;

        for attempt in 0..H3_SETTINGS_RETRY_MAX_ATTEMPTS {
            let (endpoint, connection) =
                dial_addresses(&addresses, dial_host, &target.host, &client, deadline).await?;
            match negotiate(endpoint, connection, &target, &options.headers, deadline).await {
                Ok(session) => return Ok(session),
                Err(AttemptError::Terminal(error)) => return Err(error),
                Err(AttemptError::H3SettingsError(message)) => {
                    let remaining = deadline.saturating_duration_since(tokio::time::Instant::now());
                    let Some(delay) = retry_backoff_delay(attempt, remaining) else {
                        return Err(ConnectError::Failed(message));
                    };
                    tokio::time::sleep(delay).await;
                }
            }
        }
        unreachable!("H3_SETTINGS_RETRY_MAX_ATTEMPTS == H3_SETTINGS_RETRY_BACKOFFS.len() + 1")
    }

    /// Takes the control stream opened during connect. A second call returns `None`.
    pub async fn take_control(&self) -> Option<(quinn::SendStream, quinn::RecvStream)> {
        self.control.lock().await.take()
    }

    pub async fn open_bi(&self) -> Result<(quinn::SendStream, quinn::RecvStream), String> {
        let (mut send, recv) = self
            .connection
            .open_bi()
            .await
            .map_err(|error| crate::describe(&error))?;
        let mut header = Vec::with_capacity(9);
        h3::put_varint(&mut header, h3::WT_BIDI_SIGNAL);
        h3::put_varint(&mut header, self.session_id);
        send.write_all(&header)
            .await
            .map_err(|error| crate::describe(&error))?;
        Ok((send, recv))
    }

    pub async fn wait_closed(&self) -> CloseEvent {
        let mut closed = self.closed.clone();
        loop {
            let event = closed.borrow().clone();
            match event {
                CloseEvent::Pending => {
                    if closed.changed().await.is_err() {
                        return CloseEvent::Abrupt;
                    }
                }
                other => return other,
            }
        }
    }

    /// Writes a CLOSE_WEBTRANSPORT_SESSION capsule and finishes our half of the CONNECT stream,
    /// then waits for the peer's half of the CONNECT stream to end for any reason (capsule,
    /// malformed frame, reset, connection loss, or FIN), and finally closes the QUIC connection
    /// with HTTP/3 NO_ERROR. The 5 s `CLOSE_ACK_TIMEOUT` covers the whole capsule exchange
    /// (acquiring the send lock, writing the frame, finishing the stream, and waiting for the
    /// peer's half to end).
    ///
    /// Waiting only for QUIC transport acknowledgement of our FIN races the peer's capsule reader
    /// against `CONNECTION_CLOSE`, which can turn a clean close into an abrupt `going-away`. The
    /// capsule is the application close; the QUIC close carries no application reason.
    pub async fn close(&self, code: u32, reason: &[u8]) {
        close_connection(
            &self.connection,
            &self.connect_send,
            &self.peer_closed,
            code,
            reason,
        )
        .await;
    }
}

/// Application close code `protocol-violation` (OT-SES-240). The reason is the code's name.
const PROTOCOL_VIOLATION: u32 = 1;
const PROTOCOL_VIOLATION_REASON: &[u8] = b"protocol-violation";

/// Watches the peer's half of the CONNECT stream until it delivers a CLOSE capsule, ends, or the
/// connection closes, then signals `peer_closed` and closes the QUIC connection with `H3_NO_ERROR`.
async fn watch_connect_recv(
    connect_recv: quinn::RecvStream,
    connection: quinn::Connection,
    closed: watch::Sender<CloseEvent>,
    peer_closed: watch::Sender<bool>,
) {
    tokio::select! {
        biased;
        found = read_connect_capsules(connect_recv) => {
            match found {
                Ok(Some((code, reason))) => {
                    publish(&closed, CloseEvent::Capsule { code, reason });
                }
                _ => publish(&closed, CloseEvent::Abrupt),
            }
        }
        _ = connection.closed() => publish(&closed, CloseEvent::Abrupt),
    }
    let _ = peer_closed.send(true);
    connection.close(quinn::VarInt::from_u32(h3::H3_NO_ERROR), b"");
}

/// The first QUIC datagram closes the session. The receive buffer stays open so a peer that
/// requires the HTTP/3 datagram settings still accepts the CONNECT.
async fn refuse_datagrams(
    connection: quinn::Connection,
    connect_send: Arc<Mutex<quinn::SendStream>>,
    closed: watch::Sender<CloseEvent>,
    peer_closed: watch::Receiver<bool>,
) {
    if connection.read_datagram().await.is_err() {
        return;
    }
    publish(
        &closed,
        CloseEvent::Capsule {
            code: PROTOCOL_VIOLATION,
            reason: PROTOCOL_VIOLATION_REASON.to_vec(),
        },
    );
    close_connection(
        &connection,
        &connect_send,
        &peer_closed,
        PROTOCOL_VIOLATION,
        PROTOCOL_VIOLATION_REASON,
    )
    .await;
}

/// Closes `connection` and aborts `accept_uni_streams` if `negotiate` returns an error, times out,
/// or is cancelled by dropping its future. Disarmed once the session is established.
struct HandshakeGuard {
    connection: Option<quinn::Connection>,
    uni_task: Option<tokio::task::JoinHandle<()>>,
}

impl HandshakeGuard {
    fn new(connection: quinn::Connection) -> Self {
        Self {
            connection: Some(connection),
            uni_task: None,
        }
    }

    fn set_uni_task(&mut self, handle: tokio::task::JoinHandle<()>) {
        self.uni_task = Some(handle);
    }

    fn disarm(&mut self) {
        self.connection = None;
        self.uni_task = None;
    }
}

impl Drop for HandshakeGuard {
    fn drop(&mut self) {
        if let Some(handle) = self.uni_task.take() {
            handle.abort();
        }
        if let Some(connection) = self.connection.take() {
            connection.close(quinn::VarInt::from_u32(h3::H3_NO_ERROR), b"");
        }
    }
}

/// Runs the HTTP/3 SETTINGS exchange, extended CONNECT, and control-stream setup on an already
/// dialed QUIC connection, bounded by `deadline`. Closes `connection` on any error, expiry, or
/// cancellation.
async fn negotiate(
    endpoint: quinn::Endpoint,
    connection: quinn::Connection,
    target: &Target,
    headers: &[(String, String)],
    deadline: tokio::time::Instant,
) -> Result<Session, AttemptError> {
    let mut guard = HandshakeGuard::new(connection.clone());
    let outcome = {
        let handshake = async {
            let mut control_out = connection
                .open_uni()
                .await
                .map_err(AttemptError::terminal)?;
            control_out
                .write_all(&h3::client_control_stream())
                .await
                .map_err(AttemptError::terminal)?;

            let (settings_tx, mut settings_rx) = watch::channel(None);
            guard.set_uni_task(tokio::spawn(accept_uni_streams(
                connection.clone(),
                settings_tx,
                control_out,
            )));

            let settings = loop {
                let current = settings_rx.borrow().clone();
                if let Some(settings) = current {
                    break settings;
                }
                if settings_rx.changed().await.is_err() {
                    return Err(AttemptError::terminal(
                        "connection closed before HTTP/3 SETTINGS",
                    ));
                }
            };
            if settings.get(&h3::SETTINGS_ENABLE_WEBTRANSPORT_DRAFT02) != Some(&1) {
                return Err(AttemptError::terminal(
                    "the server's HTTP/3 SETTINGS do not enable WebTransport",
                ));
            }

            let (mut connect_send, mut connect_recv) =
                connection.open_bi().await.map_err(AttemptError::terminal)?;
            let session_id = quinn::VarInt::from(connect_send.id()).into_inner();
            if let Err(error) = connect_send
                .write_all(&h3::connect_request(
                    &target.authority,
                    &target.path,
                    headers,
                ))
                .await
            {
                if is_h3_settings_write_error(&error) {
                    return Err(AttemptError::H3SettingsError(crate::describe(&error)));
                }
                return Err(AttemptError::terminal(error));
            }

            let mut informational_count = 0usize;
            let (status, response_fields) = loop {
                let frame = match h3::read_frame(&mut connect_recv).await {
                    Ok(frame) => frame,
                    Err(error) => {
                        if is_h3_settings_frame_error(&error) {
                            return Err(AttemptError::H3SettingsError(error.to_string()));
                        }
                        return Err(AttemptError::terminal(error));
                    }
                };
                match frame {
                    None => {
                        return Err(AttemptError::terminal(
                            "server closed the CONNECT stream without a response",
                        ))
                    }
                    Some((h3::HEADERS_FRAME, payload)) => {
                        let response =
                            h3::decode_response(&payload).map_err(AttemptError::terminal)?;
                        if response.status >= 200 {
                            break (response.status, response.fields);
                        }
                        informational_count += 1;
                        if informational_count > MAX_INFORMATIONAL_RESPONSES {
                            return Err(AttemptError::terminal(
                                "too many informational responses to CONNECT",
                            ));
                        }
                    }
                    Some(_) => {}
                }
            };
            if !(200..300).contains(&status) {
                return Err(AttemptError::Terminal(ConnectError::Rejected(status)));
            }
            if let Err(error) = h3::negotiated_protocol(headers, &response_fields) {
                return Err(AttemptError::terminal(error));
            }

            // Past this point the HTTP/3 CONNECT succeeded and the WebTransport session is
            // established; no error below may return `AttemptError::H3SettingsError`.
            let (mut control_send, control_recv) =
                connection.open_bi().await.map_err(AttemptError::terminal)?;
            let mut header = Vec::with_capacity(9);
            h3::put_varint(&mut header, h3::WT_BIDI_SIGNAL);
            h3::put_varint(&mut header, session_id);
            control_send.write_all(&header).await.map_err(|error| {
                AttemptError::Terminal(ConnectError::Failed(crate::describe(&error)))
            })?;

            Ok((
                session_id,
                connect_send,
                connect_recv,
                control_send,
                control_recv,
            ))
        };

        tokio::time::timeout_at(deadline, handshake).await
    };

    let (session_id, connect_send, connect_recv, control_send, control_recv) = match outcome {
        Ok(Ok(established)) => {
            guard.disarm();
            established
        }
        Ok(Err(error)) => return Err(error),
        Err(_) => {
            return Err(AttemptError::Terminal(ConnectError::Failed(
                "WebTransport connect timed out".into(),
            )));
        }
    };

    let (closed_tx, closed) = watch::channel(CloseEvent::Pending);
    let (peer_closed_tx, peer_closed) = watch::channel(false);
    let connect_send = Arc::new(Mutex::new(connect_send));
    let watched = connection.clone();
    let capsule_tx = closed_tx.clone();
    tokio::spawn(watch_connect_recv(
        connect_recv,
        watched,
        capsule_tx,
        peer_closed_tx,
    ));
    let datagrams = connection.clone();
    let datagram_send = Arc::clone(&connect_send);
    let datagram_peer_closed = peer_closed.clone();
    tokio::spawn(async move {
        refuse_datagrams(datagrams, datagram_send, closed_tx, datagram_peer_closed).await;
    });

    Ok(Session {
        connection,
        session_id,
        connect_send,
        closed,
        peer_closed,
        control: Mutex::new(Some((control_send, control_recv))),
        _endpoint: endpoint,
    })
}

async fn close_connection(
    connection: &quinn::Connection,
    connect_send: &Mutex<quinn::SendStream>,
    peer_closed: &watch::Receiver<bool>,
    code: u32,
    reason: &[u8],
) {
    close_connection_with_timeout(
        connection,
        connect_send,
        peer_closed,
        code,
        reason,
        CLOSE_ACK_TIMEOUT,
    )
    .await;
}

async fn close_connection_with_timeout(
    connection: &quinn::Connection,
    connect_send: &Mutex<quinn::SendStream>,
    peer_closed: &watch::Receiver<bool>,
    code: u32,
    reason: &[u8],
    timeout: Duration,
) {
    if let Ok(frame) = h3::encode_close_frame(code, reason) {
        let mut rx = peer_closed.clone();
        let _ = tokio::time::timeout(timeout, async {
            let mut send = connect_send.lock().await;
            if send.write_all(&frame).await.is_ok() {
                let _ = send.finish();
                let _ = rx.wait_for(|done| *done).await;
            }
        })
        .await;
    }
    connection.close(quinn::VarInt::from_u32(h3::H3_NO_ERROR), b"");
}

fn publish(sender: &watch::Sender<CloseEvent>, event: CloseEvent) {
    sender.send_if_modified(|current| {
        if matches!(current, CloseEvent::Pending) {
            *current = event;
            true
        } else {
            false
        }
    });
}

async fn read_connect_capsules(
    mut recv: quinn::RecvStream,
) -> Result<Option<(u32, Vec<u8>)>, String> {
    let mut carry = Vec::new();
    loop {
        match h3::read_frame(&mut recv)
            .await
            .map_err(|error| error.to_string())?
        {
            None => return Ok(None),
            Some((h3::DATA_FRAME, payload)) => {
                if let Some(close) = h3::push_capsule_bytes(&mut carry, &payload)? {
                    return Ok(Some(close));
                }
            }
            Some(_) => {}
        }
    }
}

struct Target {
    host: String,
    port: u16,
    authority: String,
    path: String,
}

impl Target {
    fn parse(url: &str) -> Result<Target, String> {
        let rest = url
            .strip_prefix("https://")
            .ok_or("WebTransport requires an https:// URL")?;
        if rest.contains('@') {
            return Err("a WebTransport URL must not carry userinfo".into());
        }
        if rest.contains('?') {
            return Err("a WebTransport URL must not carry a query".into());
        }
        let (authority, path) = match rest.find('/') {
            Some(index) => (&rest[..index], rest[index..].to_string()),
            None => (rest, "/".to_string()),
        };
        if authority.is_empty() {
            return Err("a WebTransport URL has no host".into());
        }
        let (host, port) = if let Some(v6) = authority.strip_prefix('[') {
            let end = v6.find(']').ok_or("invalid IPv6 authority")?;
            let port = v6[end + 1..]
                .strip_prefix(':')
                .map(str::parse)
                .transpose()
                .map_err(|_| "invalid port")?;
            (v6[..end].to_string(), port.unwrap_or(443))
        } else {
            match authority.rsplit_once(':') {
                Some((host, port)) => (host.to_string(), port.parse().map_err(|_| "invalid port")?),
                None => (authority.to_string(), 443),
            }
        };
        if host.is_empty() {
            return Err("a WebTransport URL has no host".into());
        }
        Ok(Target {
            host,
            port,
            authority: authority.to_string(),
            path,
        })
    }
}

/// Windows does not resolve `*.localhost`: when the OS resolver finds nothing for such a name,
/// dial loopback (IPv4, then IPv6). Any name the resolver does answer keeps its answer.
fn with_localhost_fallback(
    host: &str,
    port: u16,
    resolved: std::io::Result<Vec<SocketAddr>>,
) -> std::io::Result<Vec<SocketAddr>> {
    let is_localhost = host == "localhost" || host.ends_with(".localhost");
    match resolved {
        Ok(found) if !found.is_empty() => Ok(found),
        _ if is_localhost => Ok(vec![
            SocketAddr::from((std::net::Ipv4Addr::LOCALHOST, port)),
            SocketAddr::from((std::net::Ipv6Addr::LOCALHOST, port)),
        ]),
        other => other,
    }
}

async fn resolve_addresses(
    host: &str,
    port: u16,
    deadline: tokio::time::Instant,
) -> Result<Vec<SocketAddr>, ConnectError> {
    let resolved = tokio::time::timeout_at(deadline, tokio::net::lookup_host((host, port)))
        .await
        .map_err(|_| ConnectError::Failed("timed out resolving host".into()))?
        .map(|found| found.collect());
    with_localhost_fallback(host, port, resolved).map_err(ConnectError::from)
}

/// Tries every resolved address in order (IPv6 first when that is what the resolver returns).
async fn dial_addresses(
    addresses: &[SocketAddr],
    host: &str,
    server_name: &str,
    client: &quinn::ClientConfig,
    deadline: tokio::time::Instant,
) -> Result<(quinn::Endpoint, quinn::Connection), ConnectError> {
    let mut last_error = format!("{host} did not resolve");
    for &address in addresses {
        let remaining = deadline.saturating_duration_since(tokio::time::Instant::now());
        if remaining.is_zero() {
            return Err(ConnectError::Failed("QUIC handshake timed out".into()));
        }
        let per_address = remaining.min(ADDRESS_TIMEOUT);
        let bind: SocketAddr = if address.is_ipv6() {
            "[::]:0".parse()?
        } else {
            "0.0.0.0:0".parse()?
        };
        let endpoint = quinn::Endpoint::client(bind)?;
        let connecting = match endpoint.connect_with(client.clone(), address, server_name) {
            Ok(connecting) => connecting,
            Err(error) => {
                last_error = format!("{address}: {error}");
                continue;
            }
        };
        match tokio::time::timeout(per_address, connecting).await {
            Ok(Ok(connection)) => return Ok((endpoint, connection)),
            Ok(Err(error)) => last_error = format!("{address}: {error}"),
            Err(_) => last_error = format!("{address}: QUIC handshake timed out"),
        }
    }
    Err(ConnectError::Failed(last_error))
}

/// Reads the server's control stream (SETTINGS) and drains its QPACK streams. Holds our control
/// stream open for the life of the connection, as HTTP/3 requires.
async fn accept_uni_streams(
    connection: quinn::Connection,
    settings: watch::Sender<Option<std::collections::HashMap<u64, u64>>>,
    _control: quinn::SendStream,
) {
    while let Ok(mut stream) = connection.accept_uni().await {
        let settings = settings.clone();
        tokio::spawn(async move {
            match h3::read_varint(&mut stream).await {
                Ok(Some(h3::CONTROL_STREAM)) => {
                    while let Ok(Some((frame_type, payload))) = h3::read_frame(&mut stream).await {
                        if frame_type == h3::SETTINGS_FRAME {
                            if let Ok(parsed) = h3::parse_settings(&payload) {
                                let _ = settings.send(Some(parsed));
                            }
                        }
                    }
                }
                Ok(Some(h3::QPACK_ENCODER_STREAM | h3::QPACK_DECODER_STREAM)) => {
                    let _ = tokio::io::copy(&mut stream, &mut tokio::io::sink()).await;
                }
                _ => {
                    // A server-opened unidirectional stream is not accepted (OT-SES-020).
                    let _ = stream.stop(quinn::VarInt::from_u32(h3::H3_NO_ERROR));
                }
            }
        });
    }
}

fn tls_config(options: &ConnectOptions) -> Result<rustls::ClientConfig, ConnectError> {
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let verifier: Arc<dyn ServerCertVerifier> =
        if options.allow_any_certificate || !options.certificate_hashes.is_empty() {
            Arc::new(PinnedVerifier {
                hashes: options.certificate_hashes.clone(),
                allow_any: options.allow_any_certificate,
                provider: provider.clone(),
            })
        } else {
            let roots = rustls::RootCertStore {
                roots: webpki_roots::TLS_SERVER_ROOTS.to_vec(),
            };
            rustls::client::WebPkiServerVerifier::builder_with_provider(
                Arc::new(roots),
                provider.clone(),
            )
            .build()?
        };
    let mut config = rustls::ClientConfig::builder_with_provider(provider)
        .with_protocol_versions(&[&rustls::version::TLS13])?
        .dangerous()
        .with_custom_certificate_verifier(verifier)
        .with_no_client_auth();
    config.alpn_protocols = vec![b"h3".to_vec()];
    Ok(config)
}

/// Trusts a leaf by SHA-256 (`serverCertificateHashes`), or any leaf when the dangerous test
/// option is set. Handshake signatures are still verified against the presented certificate.
#[derive(Debug)]
struct PinnedVerifier {
    hashes: Vec<[u8; 32]>,
    allow_any: bool,
    provider: Arc<CryptoProvider>,
}

impl ServerCertVerifier for PinnedVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, rustls::Error> {
        let digest = ring::digest::digest(&ring::digest::SHA256, end_entity.as_ref());
        if self.allow_any
            || self
                .hashes
                .iter()
                .any(|hash| hash.as_slice() == digest.as_ref())
        {
            Ok(ServerCertVerified::assertion())
        } else {
            Err(rustls::Error::InvalidCertificate(
                rustls::CertificateError::UnknownIssuer,
            ))
        }
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        verify_tls12_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        verify_tls13_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.provider
            .signature_verification_algorithms
            .supported_schemes()
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use super::{
        check_timeouts, close_connection, close_connection_with_timeout,
        is_h3_settings_frame_error, is_h3_settings_read_error, is_h3_settings_write_error,
        negotiate, refuse_datagrams, retry_backoff_delay, watch_connect_recv,
        with_localhost_fallback, AttemptError, CloseEvent, ConnectError, ConnectOptions,
        PinnedVerifier, Session, Target, IDLE_MAX_MS, IDLE_MIN_MS, PROTOCOL_VIOLATION,
        PROTOCOL_VIOLATION_REASON,
    };
    use crate::h3;
    use std::io::Error;
    use std::net::SocketAddr;
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::sync::Arc;
    use std::time::Duration;

    fn failed() -> std::io::Result<Vec<SocketAddr>> {
        Err(Error::other("failed to lookup address"))
    }

    #[test]
    fn unresolvable_localhost_names_dial_loopback() {
        for host in ["api_x.localhost", "localhost"] {
            let expected: Vec<SocketAddr> = vec![
                "127.0.0.1:15159".parse().unwrap(),
                "[::1]:15159".parse().unwrap(),
            ];
            assert_eq!(
                with_localhost_fallback(host, 15159, failed()).unwrap(),
                expected
            );
            assert_eq!(
                with_localhost_fallback(host, 15159, Ok(vec![])).unwrap(),
                expected
            );
        }
    }

    #[test]
    fn resolved_names_keep_their_answer() {
        let hub: Vec<SocketAddr> = vec!["10.99.0.99:15159".parse().unwrap()];
        let kept = with_localhost_fallback("api_x.localhost", 15159, Ok(hub.clone()));
        assert_eq!(kept.unwrap(), hub);
    }

    #[test]
    fn other_hosts_keep_the_resolver_failure() {
        assert!(with_localhost_fallback("example.com", 443, failed()).is_err());
        assert!(with_localhost_fallback("notlocalhost", 443, failed()).is_err());
        assert!(with_localhost_fallback("example.com", 443, Ok(vec![]))
            .unwrap()
            .is_empty());
    }

    #[test]
    fn parses_targets() {
        let target =
            Target::parse("https://api_x.localhost:15159/system/.well-known/coverage").unwrap();
        assert_eq!(
            (target.host.as_str(), target.port),
            ("api_x.localhost", 15159)
        );
        assert_eq!(target.path, "/system/.well-known/coverage");
        let v6 = Target::parse("https://[::1]:443").unwrap();
        assert_eq!(
            (v6.host.as_str(), v6.port, v6.path.as_str()),
            ("::1", 443, "/")
        );
        assert!(Target::parse("http://x").is_err());
        assert!(Target::parse("https://api_x.localhost/path?token=a").is_err());
        assert!(Target::parse("https://user:secret@api_x.localhost/").is_err());
    }

    #[test]
    fn timeouts_match_the_session_bounds() {
        assert!(check_timeouts(
            Duration::from_millis(IDLE_MIN_MS as u64),
            Duration::from_secs(10)
        )
        .is_ok());
        assert!(check_timeouts(
            Duration::from_millis(IDLE_MAX_MS as u64),
            Duration::from_secs(1)
        )
        .is_ok());
        assert!(check_timeouts(Duration::from_secs(29), Duration::from_secs(10)).is_err());
        assert!(check_timeouts(Duration::from_secs(30), Duration::from_millis(999)).is_err());
        assert!(check_timeouts(Duration::from_secs(30), Duration::from_secs(11)).is_err());
    }

    #[tokio::test]
    async fn a_received_datagram_closes_as_protocol_violation() {
        let pair = quic_pair().await;
        let (send, _recv) = pair.client.open_bi().await.expect("client stream");
        let send = Arc::new(tokio::sync::Mutex::new(send));
        let (tx, mut rx) = tokio::sync::watch::channel(CloseEvent::Pending);
        let (_peer_tx, peer_rx) = tokio::sync::watch::channel(false);
        let connection = pair.client.clone();
        tokio::spawn(async move {
            refuse_datagrams(connection, send, tx, peer_rx).await;
        });
        pair.server
            .send_datagram(bytes::Bytes::from_static(b"x"))
            .expect("the client accepts a datagram");
        let event = tokio::time::timeout(Duration::from_secs(3), async {
            loop {
                {
                    let current = rx.borrow().clone();
                    if current != CloseEvent::Pending {
                        return current;
                    }
                }
                rx.changed().await.expect("close watch");
            }
        })
        .await
        .expect("a datagram left the session open");
        assert_eq!(
            event,
            CloseEvent::Capsule {
                code: PROTOCOL_VIOLATION,
                reason: PROTOCOL_VIOLATION_REASON.to_vec(),
            }
        );
    }

    #[tokio::test]
    async fn close_waits_for_peer_connect_stream_end_before_closing_connection() {
        let pair = quic_pair().await;
        let (client_send, client_recv) = pair.client.open_bi().await.expect("client stream");
        let client_send = Arc::new(tokio::sync::Mutex::new(client_send));
        let (closed_tx, _closed_rx) = tokio::sync::watch::channel(CloseEvent::Pending);
        let (peer_closed_tx, peer_closed_rx) = tokio::sync::watch::channel(false);
        tokio::spawn(watch_connect_recv(
            client_recv,
            pair.client.clone(),
            closed_tx,
            peer_closed_tx,
        ));
        let client_conn = pair.client.clone();
        let close_send = Arc::clone(&client_send);
        let close_task = tokio::spawn(async move {
            close_connection(&client_conn, &close_send, &peer_closed_rx, 0, b"done").await;
        });

        let (mut server_send, mut server_recv) =
            pair.server.accept_bi().await.expect("server stream");
        let bytes = server_recv
            .read_to_end(256)
            .await
            .expect("server reads close frame");
        assert_eq!(bytes, h3::encode_close_frame(0, b"done").unwrap());

        // The QUIC transport ACKed the FIN, but the server has not closed its side of the CONNECT
        // stream yet. Sending CONNECTION_CLOSE now races the server's capsule read.
        let closed_early =
            tokio::time::timeout(Duration::from_millis(200), pair.server.closed()).await;
        assert!(
            closed_early.is_err(),
            "connection closed before peer finished the CONNECT stream: {closed_early:?}"
        );

        server_send
            .finish()
            .expect("server finishes connect stream");
        tokio::time::timeout(Duration::from_secs(2), pair.server.closed())
            .await
            .expect("connection closes once peer finishes the CONNECT stream");
        tokio::time::timeout(Duration::from_secs(2), close_task)
            .await
            .expect("close task finishes")
            .expect("close task did not panic");
    }

    #[tokio::test]
    async fn close_completes_immediately_when_peer_already_closed_connect_stream() {
        let pair = quic_pair().await;
        let (mut client_send, client_recv) = pair.client.open_bi().await.expect("client stream");
        // Write an empty DATA frame so QUIC transmits the stream before the server finishes it.
        client_send.write_all(&[0, 0]).await.expect("prime stream");
        let client_send = Arc::new(tokio::sync::Mutex::new(client_send));
        let (closed_tx, _closed_rx) = tokio::sync::watch::channel(CloseEvent::Pending);
        let (peer_closed_tx, mut peer_closed_rx) = tokio::sync::watch::channel(false);
        tokio::spawn(watch_connect_recv(
            client_recv,
            pair.client.clone(),
            closed_tx,
            peer_closed_tx,
        ));

        let (mut server_send, _server_recv) = pair.server.accept_bi().await.expect("server stream");
        server_send.finish().expect("server finishes first");
        tokio::time::timeout(
            Duration::from_secs(2),
            peer_closed_rx.wait_for(|done| *done),
        )
        .await
        .expect("client observes peer connect close")
        .expect("watch open");

        tokio::time::timeout(
            Duration::from_secs(1),
            close_connection(&pair.client, &client_send, &peer_closed_rx, 0, b"done"),
        )
        .await
        .expect("close_connection returns immediately when peer already closed");
    }

    #[tokio::test]
    async fn close_returns_immediately_when_peer_closed_watch_is_already_signaled() {
        let pair = quic_pair().await;
        let (client_send, _client_recv) = pair.client.open_bi().await.expect("client stream");
        let client_send = Arc::new(tokio::sync::Mutex::new(client_send));
        let (_peer_closed_tx, peer_closed_rx) = tokio::sync::watch::channel(true);

        assert!(
            pair.client.close_reason().is_none(),
            "connection starts open before close_connection"
        );
        tokio::time::timeout(
            Duration::from_secs(1),
            close_connection(&pair.client, &client_send, &peer_closed_rx, 0, b"done"),
        )
        .await
        .expect("close_connection returns immediately when peer_closed is already true");

        // `finish()` only succeeds once; an error here proves `write_all` succeeded and reached
        // `send.finish()` before `rx.wait_for` returned immediately.
        assert!(
            client_send.lock().await.finish().is_err(),
            "connect_send was already finished by close_connection"
        );
        tokio::time::timeout(Duration::from_secs(2), pair.server.closed())
            .await
            .expect("connection closes after close_connection");
    }

    #[tokio::test]
    async fn close_times_out_when_peer_reads_capsule_without_finishing_connect_stream() {
        let pair = quic_pair().await;
        let (client_send, client_recv) = pair.client.open_bi().await.expect("client stream");
        let client_send = Arc::new(tokio::sync::Mutex::new(client_send));
        let (closed_tx, _closed_rx) = tokio::sync::watch::channel(CloseEvent::Pending);
        let (peer_closed_tx, peer_closed_rx) = tokio::sync::watch::channel(false);
        tokio::spawn(watch_connect_recv(
            client_recv,
            pair.client.clone(),
            closed_tx,
            peer_closed_tx,
        ));
        let timeout = Duration::from_millis(200);
        let client_conn = pair.client.clone();
        let close_send = Arc::clone(&client_send);
        let started = std::time::Instant::now();
        let close_task = tokio::spawn(async move {
            close_connection_with_timeout(
                &client_conn,
                &close_send,
                &peer_closed_rx,
                0,
                b"done",
                timeout,
            )
            .await;
        });

        let (_server_send, mut server_recv) = pair.server.accept_bi().await.expect("server stream");
        let bytes = server_recv
            .read_to_end(256)
            .await
            .expect("server reads close frame");
        assert_eq!(bytes, h3::encode_close_frame(0, b"done").unwrap());

        tokio::time::timeout(Duration::from_secs(2), close_task)
            .await
            .expect("close task finishes after timeout")
            .expect("close task did not panic");
        assert!(
            started.elapsed() >= Duration::from_millis(150),
            "close_connection returned before timeout elapsed: {:?}",
            started.elapsed()
        );
        tokio::time::timeout(Duration::from_secs(2), pair.server.closed())
            .await
            .expect("connection closes once timeout expires");
    }

    #[tokio::test]
    async fn close_times_out_when_peer_receive_window_blocks_capsule_write() {
        let mut server_transport = quinn::TransportConfig::default();
        server_transport.stream_receive_window(4u32.into());
        let pair = quic_pair_with_server_transport(Some(server_transport)).await;
        let (client_send, _client_recv) = pair.client.open_bi().await.expect("client stream");
        let client_send = Arc::new(tokio::sync::Mutex::new(client_send));
        let (_peer_closed_tx, peer_closed_rx) = tokio::sync::watch::channel(false);

        let timeout = Duration::from_millis(200);
        let client_conn = pair.client.clone();
        let close_send = Arc::clone(&client_send);
        let started = std::time::Instant::now();
        let close_task = tokio::spawn(async move {
            close_connection_with_timeout(
                &client_conn,
                &close_send,
                &peer_closed_rx,
                0,
                b"window-blocked",
                timeout,
            )
            .await;
        });

        // Accept the stream and hold it without reading so the 4-byte receive window never opens.
        let (_server_send, _server_recv) = pair.server.accept_bi().await.expect("server stream");

        tokio::time::timeout(Duration::from_secs(2), close_task)
            .await
            .expect("close task finishes despite blocked capsule write")
            .expect("close task did not panic");
        assert!(
            started.elapsed() >= Duration::from_millis(150),
            "close_connection returned before timeout elapsed: {:?}",
            started.elapsed()
        );
        tokio::time::timeout(Duration::from_secs(2), pair.server.closed())
            .await
            .expect("connection closes after blocked write times out");
    }

    #[tokio::test]
    async fn connect_times_out_and_closes_when_server_never_answers_connect() {
        let pair = quic_pair().await;
        let server = pair.server.clone();
        let server_task = tokio::spawn(async move {
            let mut control = server.open_uni().await.expect("server control stream");
            control
                .write_all(&h3::client_control_stream())
                .await
                .expect("server settings");
            let (_connect_send, _connect_recv) =
                server.accept_bi().await.expect("client connect stream");
            server.closed().await;
        });

        let target = Target::parse("https://localhost/session").unwrap();
        let deadline = tokio::time::Instant::now() + Duration::from_millis(200);
        let result = tokio::time::timeout(
            Duration::from_secs(2),
            negotiate(pair._client_endpoint, pair.client, &target, &[], deadline),
        )
        .await
        .expect("negotiate finishes at deadline");
        assert!(matches!(
            result,
            Err(AttemptError::Terminal(ConnectError::Failed(_)))
        ));

        tokio::time::timeout(Duration::from_secs(2), pair.server.closed())
            .await
            .expect("connection closes when CONNECT times out");
        tokio::time::timeout(Duration::from_secs(2), server_task)
            .await
            .expect("server task finishes")
            .expect("server task did not panic");
    }

    #[tokio::test]
    async fn connect_error_closes_connection_when_webtransport_not_enabled() {
        let pair = quic_pair().await;
        let server = pair.server.clone();
        let server_task = tokio::spawn(async move {
            let mut control = server.open_uni().await.expect("server control stream");
            // CONTROL_STREAM (0x00) + empty SETTINGS_FRAME (0x04, length 0x00).
            control
                .write_all(&[0x00, 0x04, 0x00])
                .await
                .expect("server empty settings");
            server.closed().await;
        });

        let target = Target::parse("https://localhost/session").unwrap();
        let deadline = tokio::time::Instant::now() + Duration::from_secs(2);
        let result = tokio::time::timeout(
            Duration::from_secs(2),
            negotiate(pair._client_endpoint, pair.client, &target, &[], deadline),
        )
        .await
        .expect("negotiate finishes on settings error");
        assert!(matches!(
            result,
            Err(AttemptError::Terminal(ConnectError::Failed(_)))
        ));

        tokio::time::timeout(Duration::from_secs(2), pair.server.closed())
            .await
            .expect("connection closes when server does not enable WebTransport");
        tokio::time::timeout(Duration::from_secs(2), server_task)
            .await
            .expect("server task finishes")
            .expect("server task did not panic");
    }

    #[tokio::test]
    async fn connect_rejects_too_many_informational_responses_and_closes_connection() {
        let pair = quic_pair().await;
        let server = pair.server.clone();
        let server_task = tokio::spawn(async move {
            let mut control = server.open_uni().await.expect("server control stream");
            control
                .write_all(&h3::client_control_stream())
                .await
                .expect("server settings");
            let (mut connect_send, _connect_recv) =
                server.accept_bi().await.expect("client connect stream");
            // HEADERS_FRAME (0x01), length 3, QPACK prefix (0x00, 0x00), static index 24 (:status 103).
            let info_103 = [0x01, 0x03, 0x00, 0x00, 0xD8];
            for _ in 0..9 {
                connect_send
                    .write_all(&info_103)
                    .await
                    .expect("server 103 frame");
            }
            server.closed().await;
        });

        let target = Target::parse("https://localhost/session").unwrap();
        let deadline = tokio::time::Instant::now() + Duration::from_secs(10);
        let result = tokio::time::timeout(
            Duration::from_secs(2),
            negotiate(pair._client_endpoint, pair.client, &target, &[], deadline),
        )
        .await
        .expect("negotiate rejects excessive 1xx well before deadline");
        match result {
            Err(AttemptError::Terminal(ConnectError::Failed(message))) => {
                assert!(
                    message.contains("too many informational responses"),
                    "unexpected error message: {message}"
                );
            }
            _ => panic!("expected terminal ConnectError::Failed for excessive 1xx responses"),
        }

        tokio::time::timeout(Duration::from_secs(2), pair.server.closed())
            .await
            .expect("connection closes after rejecting excessive 1xx responses");
        tokio::time::timeout(Duration::from_secs(2), server_task)
            .await
            .expect("server task finishes")
            .expect("server task did not panic");
    }

    pub(crate) struct QuicPair {
        pub(crate) client: quinn::Connection,
        pub(crate) server: quinn::Connection,
        _client_endpoint: quinn::Endpoint,
        _server_endpoint: quinn::Endpoint,
    }

    pub(crate) async fn quic_pair() -> QuicPair {
        quic_pair_with_server_transport(None).await
    }

    async fn quic_pair_with_server_transport(
        server_transport: Option<quinn::TransportConfig>,
    ) -> QuicPair {
        let provider = Arc::new(rustls::crypto::ring::default_provider());
        let generated = rcgen::generate_simple_self_signed(vec!["localhost".into()]).unwrap();
        let cert_der = rustls::pki_types::CertificateDer::from(generated.cert);
        let key =
            rustls::pki_types::PrivatePkcs8KeyDer::from(generated.signing_key.serialize_der());
        let mut server_crypto = rustls::ServerConfig::builder_with_provider(provider.clone())
            .with_protocol_versions(&[&rustls::version::TLS13])
            .unwrap()
            .with_no_client_auth()
            .with_single_cert(vec![cert_der], key.into())
            .unwrap();
        server_crypto.alpn_protocols = vec![b"h3".to_vec()];
        let mut server_config = quinn::ServerConfig::with_crypto(Arc::new(
            quinn::crypto::rustls::QuicServerConfig::try_from(server_crypto).unwrap(),
        ));
        if let Some(transport) = server_transport {
            server_config.transport_config(Arc::new(transport));
        }
        let server_endpoint =
            quinn::Endpoint::server(server_config, "127.0.0.1:0".parse().unwrap()).unwrap();
        let address = server_endpoint.local_addr().unwrap();

        let verifier = Arc::new(PinnedVerifier {
            hashes: Vec::new(),
            allow_any: true,
            provider: provider.clone(),
        });
        let mut client_crypto = rustls::ClientConfig::builder_with_provider(provider)
            .with_protocol_versions(&[&rustls::version::TLS13])
            .unwrap()
            .dangerous()
            .with_custom_certificate_verifier(verifier)
            .with_no_client_auth();
        client_crypto.alpn_protocols = vec![b"h3".to_vec()];
        let client_config = quinn::ClientConfig::new(Arc::new(
            quinn::crypto::rustls::QuicClientConfig::try_from(client_crypto).unwrap(),
        ));
        let mut client_endpoint = quinn::Endpoint::client("127.0.0.1:0".parse().unwrap()).unwrap();
        client_endpoint.set_default_client_config(client_config);
        let connecting = client_endpoint.connect(address, "localhost").unwrap();
        let incoming = server_endpoint.accept().await.expect("incoming");
        let server = incoming.await.expect("server handshake");
        let client = connecting.await.expect("client handshake");
        QuicPair {
            client,
            server,
            _client_endpoint: client_endpoint,
            _server_endpoint: server_endpoint,
        }
    }

    #[derive(Clone, Copy)]
    enum ServerAction {
        /// Sends WebTransport SETTINGS, accepts the initial HTTP/3 CONNECT bidi stream, reads the
        /// request, and aborts the stream with `RESET_STREAM(code)` and `STOP_SENDING(code)`
        /// without closing the QUIC connection.
        AbortConnectStream(u32),
        /// Sends WebTransport SETTINGS, accepts the initial HTTP/3 CONNECT bidi stream, and calls
        /// ONLY `STOP_SENDING(code)` on the receive half without reading or calling `reset`.
        StopConnectSendStream(u32),
        /// Closes the QUIC connection with `CONNECTION_CLOSE(code)` before sending SETTINGS.
        CloseBeforeSettings(u32),
        /// Sends WebTransport SETTINGS, accepts CONNECT, then closes the QUIC connection with
        /// `CONNECTION_CLOSE(code)` before answering CONNECT.
        CloseBeforeConnectResponse(u32),
        RejectConnect404,
        CloseAfterConnect200(u32),
        /// Answers CONNECT with `:status 200`, accepts the client's WebTransport control bidi
        /// stream, and calls `STOP_SENDING(code)` on it without reading.
        StopControlStreamAfterConnect200(u32),
        AcceptSession,
        Stall,
    }

    struct ScriptedServer {
        address: SocketAddr,
        attempts: Arc<AtomicUsize>,
        closed_count: Arc<AtomicUsize>,
        closed_attempts: tokio::sync::mpsc::UnboundedReceiver<usize>,
        task: tokio::task::JoinHandle<()>,
    }

    impl Drop for ScriptedServer {
        fn drop(&mut self) {
            self.task.abort();
        }
    }

    fn spawn_drain_uni(conn: quinn::Connection) {
        tokio::spawn(async move {
            while let Ok(mut uni) = conn.accept_uni().await {
                tokio::spawn(async move {
                    let _ = tokio::io::copy(&mut uni, &mut tokio::io::sink()).await;
                });
            }
        });
    }

    fn spawn_scripted_server(
        actions: Vec<ServerAction>,
        server_transport: Option<quinn::TransportConfig>,
    ) -> ScriptedServer {
        let provider = Arc::new(rustls::crypto::ring::default_provider());
        let generated = rcgen::generate_simple_self_signed(vec!["localhost".into()]).unwrap();
        let cert_der = rustls::pki_types::CertificateDer::from(generated.cert);
        let key =
            rustls::pki_types::PrivatePkcs8KeyDer::from(generated.signing_key.serialize_der());
        let mut server_crypto = rustls::ServerConfig::builder_with_provider(provider)
            .with_protocol_versions(&[&rustls::version::TLS13])
            .unwrap()
            .with_no_client_auth()
            .with_single_cert(vec![cert_der], key.into())
            .unwrap();
        server_crypto.alpn_protocols = vec![b"h3".to_vec()];
        let mut server_config = quinn::ServerConfig::with_crypto(Arc::new(
            quinn::crypto::rustls::QuicServerConfig::try_from(server_crypto).unwrap(),
        ));
        if let Some(transport) = server_transport {
            server_config.transport_config(Arc::new(transport));
        }
        let endpoint =
            quinn::Endpoint::server(server_config, "127.0.0.1:0".parse().unwrap()).unwrap();
        let address = endpoint.local_addr().unwrap();
        let attempts = Arc::new(AtomicUsize::new(0));
        let counter = Arc::clone(&attempts);
        let closed_count = Arc::new(AtomicUsize::new(0));
        let closed_counter = Arc::clone(&closed_count);
        let (closed_tx, closed_attempts) = tokio::sync::mpsc::unbounded_channel();
        let task = tokio::spawn(async move {
            let _endpoint = endpoint;
            while let Some(incoming) = _endpoint.accept().await {
                let index = counter.fetch_add(1, Ordering::SeqCst);
                let action = actions
                    .get(index)
                    .copied()
                    .or_else(|| actions.last().copied())
                    .unwrap_or(ServerAction::Stall);
                let closed_counter = Arc::clone(&closed_counter);
                let closed_tx = closed_tx.clone();
                tokio::spawn(async move {
                    let Ok(conn) = incoming.await else {
                        return;
                    };
                    match action {
                        ServerAction::AbortConnectStream(code) => {
                            let Ok(mut control) = conn.open_uni().await else {
                                return;
                            };
                            if control
                                .write_all(&h3::client_control_stream())
                                .await
                                .is_err()
                            {
                                return;
                            }
                            let Ok((mut connect_send, mut connect_recv)) = conn.accept_bi().await
                            else {
                                return;
                            };
                            let _ = h3::read_frame(&mut connect_recv).await;
                            let code = quinn::VarInt::from_u32(code);
                            let _ = connect_send.reset(code);
                            let _ = connect_recv.stop(code);
                            conn.closed().await;
                            closed_counter.fetch_add(1, Ordering::SeqCst);
                            let _ = closed_tx.send(index);
                        }
                        ServerAction::StopConnectSendStream(code) => {
                            spawn_drain_uni(conn.clone());
                            let Ok(mut control) = conn.open_uni().await else {
                                return;
                            };
                            if control
                                .write_all(&h3::client_control_stream())
                                .await
                                .is_err()
                            {
                                return;
                            }
                            let Ok((_connect_send, mut connect_recv)) = conn.accept_bi().await
                            else {
                                return;
                            };
                            let _ = connect_recv.stop(quinn::VarInt::from_u32(code));
                            conn.closed().await;
                        }
                        ServerAction::CloseBeforeSettings(code) => {
                            conn.close(quinn::VarInt::from_u32(code), b"connection-close");
                        }
                        ServerAction::CloseBeforeConnectResponse(code) => {
                            let Ok(mut control) = conn.open_uni().await else {
                                return;
                            };
                            if control
                                .write_all(&h3::client_control_stream())
                                .await
                                .is_err()
                            {
                                return;
                            }
                            let Ok((_connect_send, mut connect_recv)) = conn.accept_bi().await
                            else {
                                return;
                            };
                            let _ = h3::read_frame(&mut connect_recv).await;
                            conn.close(quinn::VarInt::from_u32(code), b"connection-close");
                        }
                        ServerAction::RejectConnect404 => {
                            let Ok(mut control) = conn.open_uni().await else {
                                return;
                            };
                            if control
                                .write_all(&h3::client_control_stream())
                                .await
                                .is_err()
                            {
                                return;
                            }
                            let Ok((mut connect_send, mut connect_recv)) = conn.accept_bi().await
                            else {
                                return;
                            };
                            let _ = h3::read_frame(&mut connect_recv).await;
                            // HEADERS_FRAME (0x01), length 3, QPACK prefix (0x00, 0x00), static index 27 (:status 404).
                            let _ = connect_send
                                .write_all(&[0x01, 0x03, 0x00, 0x00, 0xC0 | 27])
                                .await;
                            conn.closed().await;
                        }
                        ServerAction::CloseAfterConnect200(code) => {
                            let Ok(mut control) = conn.open_uni().await else {
                                return;
                            };
                            if control
                                .write_all(&h3::client_control_stream())
                                .await
                                .is_err()
                            {
                                return;
                            }
                            let Ok((mut connect_send, mut connect_recv)) = conn.accept_bi().await
                            else {
                                return;
                            };
                            let _ = h3::read_frame(&mut connect_recv).await;
                            // HEADERS_FRAME (0x01), length 3, QPACK prefix (0x00, 0x00), static index 25 (:status 200).
                            if connect_send
                                .write_all(&[0x01, 0x03, 0x00, 0x00, 0xC0 | 25])
                                .await
                                .is_err()
                            {
                                return;
                            }
                            tokio::time::sleep(Duration::from_millis(20)).await;
                            conn.close(quinn::VarInt::from_u32(code), b"after-200");
                        }
                        ServerAction::StopControlStreamAfterConnect200(code) => {
                            spawn_drain_uni(conn.clone());
                            let Ok(mut control) = conn.open_uni().await else {
                                return;
                            };
                            if control
                                .write_all(&h3::client_control_stream())
                                .await
                                .is_err()
                            {
                                return;
                            }
                            let Ok((mut connect_send, mut connect_recv)) = conn.accept_bi().await
                            else {
                                return;
                            };
                            let _ = h3::read_frame(&mut connect_recv).await;
                            // HEADERS_FRAME (0x01), length 3, QPACK prefix (0x00, 0x00), static index 25 (:status 200).
                            if connect_send
                                .write_all(&[0x01, 0x03, 0x00, 0x00, 0xC0 | 25])
                                .await
                                .is_err()
                            {
                                return;
                            }
                            let Ok((_wt_control_send, mut wt_control_recv)) =
                                conn.accept_bi().await
                            else {
                                return;
                            };
                            let _ = wt_control_recv.stop(quinn::VarInt::from_u32(code));
                            conn.closed().await;
                        }
                        ServerAction::AcceptSession => {
                            spawn_drain_uni(conn.clone());
                            let Ok(mut control) = conn.open_uni().await else {
                                return;
                            };
                            if control
                                .write_all(&h3::client_control_stream())
                                .await
                                .is_err()
                            {
                                return;
                            }
                            let Ok((mut connect_send, mut connect_recv)) = conn.accept_bi().await
                            else {
                                return;
                            };
                            let _ = h3::read_frame(&mut connect_recv).await;
                            // HEADERS_FRAME (0x01), length 3, QPACK prefix (0x00, 0x00), static index 25 (:status 200).
                            if connect_send
                                .write_all(&[0x01, 0x03, 0x00, 0x00, 0xC0 | 25])
                                .await
                                .is_err()
                            {
                                return;
                            }
                            conn.closed().await;
                        }
                        ServerAction::Stall => {
                            conn.closed().await;
                        }
                    }
                });
            }
        });
        ScriptedServer {
            address,
            attempts,
            closed_count,
            closed_attempts,
            task,
        }
    }

    fn loopback_options(address: SocketAddr, connect_timeout: Duration) -> ConnectOptions {
        ConnectOptions {
            url: format!("https://localhost:{}/session", address.port()),
            connect_host: Some("127.0.0.1".into()),
            certificate_hashes: Vec::new(),
            allow_any_certificate: true,
            headers: Vec::new(),
            idle: Duration::from_secs(30),
            keep_alive: Duration::from_secs(10),
            connect_timeout,
        }
    }

    #[test]
    fn is_h3_settings_stream_error_matches_only_reset_and_stopped_265() {
        let code_265 = quinn::VarInt::from_u32(0x109);
        assert!(is_h3_settings_read_error(&quinn::ReadError::Reset(
            code_265
        )));
        assert!(is_h3_settings_frame_error(&h3::ReadFrameError::Io(
            std::io::Error::from(quinn::ReadError::Reset(code_265)),
        )));
        assert!(is_h3_settings_write_error(&quinn::WriteError::Stopped(
            code_265,
        )));

        // Connection-level CONNECTION_CLOSE(0x109) must NOT match: it signals persistent
        // malformed SETTINGS rather than a transient CONNECT stream abort.
        let app_close_265 = quinn::ConnectionError::ApplicationClosed(quinn::ApplicationClose {
            error_code: code_265,
            reason: bytes::Bytes::from_static(b"H3_SETTINGS_ERROR"),
        });
        assert!(!is_h3_settings_read_error(
            &quinn::ReadError::ConnectionLost(app_close_265.clone(),)
        ));
        assert!(!is_h3_settings_frame_error(&h3::ReadFrameError::Io(
            std::io::Error::from(quinn::ReadError::ConnectionLost(app_close_265.clone())),
        )));
        assert!(!is_h3_settings_write_error(
            &quinn::WriteError::ConnectionLost(app_close_265),
        ));

        for other_code in [0u32, h3::H3_NO_ERROR, 0x102, 264, 266] {
            let code = quinn::VarInt::from_u32(other_code);
            assert!(
                !is_h3_settings_read_error(&quinn::ReadError::Reset(code)),
                "read reset code {other_code} must not match H3_SETTINGS_ERROR"
            );
            assert!(
                !is_h3_settings_frame_error(&h3::ReadFrameError::Io(std::io::Error::from(
                    quinn::ReadError::Reset(code),
                ))),
                "frame reset code {other_code} must not match H3_SETTINGS_ERROR"
            );
            assert!(
                !is_h3_settings_write_error(&quinn::WriteError::Stopped(code)),
                "write stop code {other_code} must not match H3_SETTINGS_ERROR"
            );
        }

        for other_read in [
            quinn::ReadError::ClosedStream,
            quinn::ReadError::IllegalOrderedRead,
            quinn::ReadError::ZeroRttRejected,
            quinn::ReadError::ConnectionLost(quinn::ConnectionError::TimedOut),
            quinn::ReadError::ConnectionLost(quinn::ConnectionError::LocallyClosed),
            quinn::ReadError::ConnectionLost(quinn::ConnectionError::Reset),
        ] {
            assert!(!is_h3_settings_read_error(&other_read));
            assert!(!is_h3_settings_frame_error(&h3::ReadFrameError::Io(
                std::io::Error::from(other_read),
            )));
        }
        assert!(!is_h3_settings_frame_error(&h3::ReadFrameError::Protocol(
            "stream reset by peer: error 265".into(),
        )));

        for other_write in [
            quinn::WriteError::ClosedStream,
            quinn::WriteError::ZeroRttRejected,
            quinn::WriteError::ConnectionLost(quinn::ConnectionError::TimedOut),
            quinn::WriteError::ConnectionLost(quinn::ConnectionError::LocallyClosed),
        ] {
            assert!(!is_h3_settings_write_error(&other_write));
        }
    }

    #[test]
    fn retry_backoff_delay_checks_attempt_and_remaining_budget() {
        assert_eq!(retry_backoff_delay(0, Duration::from_millis(24)), None);
        assert_eq!(retry_backoff_delay(0, Duration::from_millis(25)), None);
        assert_eq!(
            retry_backoff_delay(0, Duration::from_millis(26)),
            Some(Duration::from_millis(25))
        );

        assert_eq!(retry_backoff_delay(1, Duration::from_millis(74)), None);
        assert_eq!(retry_backoff_delay(1, Duration::from_millis(75)), None);
        assert_eq!(
            retry_backoff_delay(1, Duration::from_millis(76)),
            Some(Duration::from_millis(75))
        );

        assert_eq!(retry_backoff_delay(2, Duration::from_secs(10)), None);
    }

    #[tokio::test]
    async fn connect_recovers_on_first_retry_after_transient_h3_settings_error() {
        let server = spawn_scripted_server(
            vec![
                ServerAction::AbortConnectStream(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AcceptSession,
            ],
            None,
        );
        let session = tokio::time::timeout(
            Duration::from_secs(5),
            Session::connect(loopback_options(server.address, Duration::from_secs(5))),
        )
        .await
        .expect("connect completes")
        .expect("transient CONNECT stream abort 265 recovers on first retry");
        assert_eq!(server.attempts.load(Ordering::SeqCst), 2);
        session.close(0, b"").await;
    }

    #[tokio::test]
    async fn connect_recovers_on_second_retry_after_two_transient_h3_settings_errors() {
        let server = spawn_scripted_server(
            vec![
                ServerAction::AbortConnectStream(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AbortConnectStream(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AcceptSession,
            ],
            None,
        );
        let started = std::time::Instant::now();
        let session = tokio::time::timeout(
            Duration::from_secs(5),
            Session::connect(loopback_options(server.address, Duration::from_secs(5))),
        )
        .await
        .expect("connect completes")
        .expect("two transient CONNECT stream aborts 265 recover on second retry");
        assert_eq!(server.attempts.load(Ordering::SeqCst), 3);
        assert!(
            started.elapsed() >= Duration::from_millis(90),
            "expected 25 ms + 75 ms backoff, elapsed {:?}",
            started.elapsed()
        );
        session.close(0, b"").await;
    }

    #[tokio::test]
    async fn connect_recovers_after_write_side_stop_sending_h3_settings_error() {
        let mut transport = quinn::TransportConfig::default();
        transport.stream_receive_window(16u32.into());
        let server = spawn_scripted_server(
            vec![
                ServerAction::StopConnectSendStream(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AcceptSession,
            ],
            Some(transport),
        );
        let mut options = loopback_options(server.address, Duration::from_secs(5));
        options.headers = vec![("x-pad".into(), "a".repeat(256))];
        let session = tokio::time::timeout(Duration::from_secs(5), Session::connect(options))
            .await
            .expect("connect completes")
            .expect("write-side STOP_SENDING(265) on CONNECT recovers on first retry");
        assert_eq!(server.attempts.load(Ordering::SeqCst), 2);
        session.close(0, b"").await;
    }

    #[tokio::test]
    async fn connect_fails_after_three_attempts_on_persistent_h3_settings_error() {
        let server = spawn_scripted_server(
            vec![
                ServerAction::AbortConnectStream(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AbortConnectStream(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AbortConnectStream(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AcceptSession,
            ],
            None,
        );
        let result = tokio::time::timeout(
            Duration::from_secs(5),
            Session::connect(loopback_options(server.address, Duration::from_secs(5))),
        )
        .await
        .expect("connect finishes after bounded retries");
        match result {
            Err(ConnectError::Failed(message)) => {
                assert!(
                    message.contains("265"),
                    "expected H3_SETTINGS_ERROR code 265 in message: {message}"
                );
                assert!(
                    message.matches("stream reset by peer").count() <= 1,
                    "error message should not duplicate reset reason: {message}"
                );
            }
            _ => panic!("expected ConnectError::Failed"),
        }
        assert_eq!(server.attempts.load(Ordering::SeqCst), 3);
    }

    #[tokio::test]
    async fn connect_does_not_retry_connection_close_265() {
        // CONNECTION_CLOSE(0x109) before SETTINGS must not be retried.
        let before_settings = spawn_scripted_server(
            vec![
                ServerAction::CloseBeforeSettings(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AcceptSession,
            ],
            None,
        );
        let result = Session::connect(loopback_options(
            before_settings.address,
            Duration::from_secs(5),
        ))
        .await;
        assert!(matches!(result, Err(ConnectError::Failed(_))));
        assert_eq!(before_settings.attempts.load(Ordering::SeqCst), 1);

        // CONNECTION_CLOSE(0x109) before CONNECT response must also not be retried.
        let before_connect_response = spawn_scripted_server(
            vec![
                ServerAction::CloseBeforeConnectResponse(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AcceptSession,
            ],
            None,
        );
        let result = Session::connect(loopback_options(
            before_connect_response.address,
            Duration::from_secs(5),
        ))
        .await;
        assert!(matches!(result, Err(ConnectError::Failed(_))));
        assert_eq!(before_connect_response.attempts.load(Ordering::SeqCst), 1);
    }

    #[tokio::test]
    async fn connect_does_not_retry_non_265_errors() {
        // Non-265 CONNECT stream abort (H3_NO_ERROR = 0x100).
        let h3_no_error = spawn_scripted_server(
            vec![
                ServerAction::AbortConnectStream(h3::H3_NO_ERROR),
                ServerAction::AcceptSession,
            ],
            None,
        );
        let result = Session::connect(loopback_options(
            h3_no_error.address,
            Duration::from_secs(5),
        ))
        .await;
        assert!(matches!(result, Err(ConnectError::Failed(_))));
        assert_eq!(h3_no_error.attempts.load(Ordering::SeqCst), 1);

        // Non-265 CONNECT stream abort (H3_INTERNAL_ERROR = 0x102).
        let h3_internal = spawn_scripted_server(
            vec![
                ServerAction::AbortConnectStream(0x102),
                ServerAction::AcceptSession,
            ],
            None,
        );
        let result = Session::connect(loopback_options(
            h3_internal.address,
            Duration::from_secs(5),
        ))
        .await;
        assert!(matches!(result, Err(ConnectError::Failed(_))));
        assert_eq!(h3_internal.attempts.load(Ordering::SeqCst), 1);

        // HTTP 404 rejection on CONNECT.
        let rejected = spawn_scripted_server(
            vec![ServerAction::RejectConnect404, ServerAction::AcceptSession],
            None,
        );
        let result =
            Session::connect(loopback_options(rejected.address, Duration::from_secs(5))).await;
        assert!(matches!(result, Err(ConnectError::Rejected(404))));
        assert_eq!(rejected.attempts.load(Ordering::SeqCst), 1);

        // TLS certificate pin mismatch.
        let tls_mismatch = spawn_scripted_server(vec![ServerAction::AcceptSession], None);
        let mut options = loopback_options(tls_mismatch.address, Duration::from_secs(5));
        options.allow_any_certificate = false;
        options.certificate_hashes = vec![[0u8; 32]];
        let result = Session::connect(options).await;
        assert!(matches!(
            result,
            Err(ConnectError::Failed(ref msg))
                if msg.contains("UnknownIssuer") && !msg.contains("timed out")
        ));
        assert_eq!(tls_mismatch.attempts.load(Ordering::SeqCst), 1);
    }

    #[tokio::test]
    async fn connect_does_not_retry_h3_settings_error_after_connect_200() {
        let mut transport = quinn::TransportConfig::default();
        transport.max_concurrent_bidi_streams(1u32.into());
        let server = spawn_scripted_server(
            vec![
                ServerAction::CloseAfterConnect200(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AcceptSession,
            ],
            Some(transport),
        );
        let result = tokio::time::timeout(
            Duration::from_secs(5),
            Session::connect(loopback_options(server.address, Duration::from_secs(5))),
        )
        .await
        .expect("connect finishes");
        assert!(matches!(result, Err(ConnectError::Failed(_))));
        assert_eq!(server.attempts.load(Ordering::SeqCst), 1);

        // Post-200 STOP_SENDING(0x109) on the WebTransport control bidi stream must also be
        // terminal and never trigger a retry.
        let mut control_transport = quinn::TransportConfig::default();
        control_transport.stream_receive_window(1u32.into());
        let control_server = spawn_scripted_server(
            vec![
                ServerAction::StopControlStreamAfterConnect200(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AcceptSession,
            ],
            Some(control_transport),
        );
        let result = tokio::time::timeout(
            Duration::from_secs(5),
            Session::connect(loopback_options(
                control_server.address,
                Duration::from_secs(5),
            )),
        )
        .await
        .expect("connect finishes");
        assert!(matches!(
            result,
            Err(ConnectError::Failed(ref msg)) if msg.contains("265")
        ));
        assert_eq!(control_server.attempts.load(Ordering::SeqCst), 1);
    }

    #[tokio::test]
    async fn connect_stops_retrying_when_connect_timeout_budget_cannot_cover_backoff() {
        let server = spawn_scripted_server(
            vec![
                ServerAction::AbortConnectStream(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AbortConnectStream(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AcceptSession,
            ],
            None,
        );
        // 100 ms comfortably fits two loopback handshakes plus the 25 ms first backoff (~75 ms
        // headroom for two local handshakes), while the 25 ms backoff leaves at most 75 ms so
        // strict remaining > 75 ms still refuses the second backoff.
        let result = tokio::time::timeout(
            Duration::from_secs(2),
            Session::connect(loopback_options(server.address, Duration::from_millis(100))),
        )
        .await
        .expect("connect returns within timeout");
        assert!(matches!(
            result,
            Err(ConnectError::Failed(ref msg)) if msg.contains("265")
        ));
        assert_eq!(server.attempts.load(Ordering::SeqCst), 2);
    }

    #[tokio::test]
    async fn connect_cancellation_stops_retry_and_closes_in_flight_connection() {
        // Dropping `Session::connect` during retry backoff prevents any further attempt.
        let mut server = spawn_scripted_server(
            vec![
                ServerAction::AbortConnectStream(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AbortConnectStream(h3::H3_SETTINGS_ERROR as u32),
                ServerAction::AcceptSession,
            ],
            None,
        );
        let connect_future =
            Session::connect(loopback_options(server.address, Duration::from_secs(5)));
        let cancelled = tokio::select! {
            _ = connect_future => false,
            _ = async {
                let first = server.closed_attempts.recv().await.expect("attempt 1 closed");
                let second = server.closed_attempts.recv().await.expect("attempt 2 closed");
                let mut seen = [first, second];
                seen.sort_unstable();
                assert_eq!(seen, [0, 1]);
            } => true,
        };
        assert!(
            cancelled,
            "connect should be cancelled while sleeping in the 75 ms second backoff"
        );
        tokio::time::sleep(Duration::from_millis(100)).await;
        assert_eq!(server.attempts.load(Ordering::SeqCst), 2);
        assert_eq!(server.closed_count.load(Ordering::SeqCst), 2);

        // Dropping `negotiate` while stalled closes the QUIC connection via HandshakeGuard.
        let pair = quic_pair().await;
        let target = Target::parse("https://localhost/session").unwrap();
        let deadline = tokio::time::Instant::now() + Duration::from_secs(10);
        let stalled = negotiate(pair._client_endpoint, pair.client, &target, &[], deadline);
        let dropped = tokio::time::timeout(Duration::from_millis(20), stalled).await;
        assert!(
            dropped.is_err(),
            "negotiate should be cancelled while stalled"
        );
        tokio::time::timeout(Duration::from_secs(2), pair.server.closed())
            .await
            .expect("HandshakeGuard closes connection when negotiate is cancelled");
    }
}
