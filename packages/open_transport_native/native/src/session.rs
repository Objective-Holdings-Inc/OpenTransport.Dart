// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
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

/// Idle timeout bounds of OT-SES-021, in milliseconds: 30 s through 1 h.
pub const IDLE_MIN_MS: u128 = 30_000;
pub const IDLE_MAX_MS: u128 = 3_600_000;
/// Keep-alive bounds of OT-SES-021, in milliseconds: 1 s through 10 s.
pub const KEEP_ALIVE_MIN_MS: u128 = 1_000;
pub const KEEP_ALIVE_MAX_MS: u128 = 10_000;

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
    /// The first WebTransport bidirectional stream, opened during connect. Taken once.
    control: Mutex<Option<(quinn::SendStream, quinn::RecvStream)>>,
    _endpoint: quinn::Endpoint,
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

        let dial_host = options.connect_host.as_deref().unwrap_or(&target.host);
        let (endpoint, connection) = dial(dial_host, target.port, &target.host, client).await?;

        let mut control_out = connection.open_uni().await?;
        control_out.write_all(&h3::client_control_stream()).await?;

        let (settings_tx, mut settings_rx) = watch::channel(None);
        tokio::spawn(accept_uni_streams(
            connection.clone(),
            settings_tx,
            control_out,
        ));

        let settings = tokio::time::timeout(ADDRESS_TIMEOUT, async {
            loop {
                let current = settings_rx.borrow().clone();
                if let Some(settings) = current {
                    return Ok(settings);
                }
                if settings_rx.changed().await.is_err() {
                    return Err(ConnectError::Failed(
                        "connection closed before HTTP/3 SETTINGS".into(),
                    ));
                }
            }
        })
        .await
        .map_err(|_| ConnectError::Failed("timed out waiting for HTTP/3 SETTINGS".into()))??;
        if settings.get(&h3::SETTINGS_ENABLE_WEBTRANSPORT_DRAFT02) != Some(&1) {
            return Err(ConnectError::Failed(
                "the server's HTTP/3 SETTINGS do not enable WebTransport".into(),
            ));
        }

        let (mut connect_send, mut connect_recv) = connection.open_bi().await?;
        let session_id = quinn::VarInt::from(connect_send.id()).into_inner();
        connect_send
            .write_all(&h3::connect_request(
                &target.authority,
                &target.path,
                &options.headers,
            ))
            .await?;

        let (status, response_fields) = loop {
            match h3::read_frame(&mut connect_recv).await? {
                None => {
                    return Err(ConnectError::Failed(
                        "server closed the CONNECT stream without a response".into(),
                    ))
                }
                Some((h3::HEADERS_FRAME, payload)) => {
                    let response = h3::decode_response(&payload)?;
                    if response.status >= 200 {
                        break (response.status, response.fields);
                    }
                }
                Some(_) => {}
            }
        };
        if !(200..300).contains(&status) {
            connection.close(quinn::VarInt::from_u32(h3::H3_NO_ERROR), b"");
            return Err(ConnectError::Rejected(status));
        }
        if let Err(error) = h3::negotiated_protocol(&options.headers, &response_fields) {
            connection.close(quinn::VarInt::from_u32(h3::H3_NO_ERROR), b"");
            return Err(ConnectError::Failed(error));
        }

        let (mut control_send, control_recv) = connection.open_bi().await?;
        let mut header = Vec::with_capacity(9);
        h3::put_varint(&mut header, h3::WT_BIDI_SIGNAL);
        h3::put_varint(&mut header, session_id);
        control_send
            .write_all(&header)
            .await
            .map_err(|error| ConnectError::Failed(crate::describe(&error)))?;

        let (closed_tx, closed) = watch::channel(CloseEvent::Pending);
        let connect_send = Arc::new(Mutex::new(connect_send));
        let watched = connection.clone();
        let capsule_tx = closed_tx.clone();
        tokio::spawn(async move {
            tokio::select! {
                biased;
                found = read_connect_capsules(connect_recv) => {
                    match found {
                        Ok(Some((code, reason))) => {
                            publish(&capsule_tx, CloseEvent::Capsule { code, reason });
                        }
                        _ => publish(&capsule_tx, CloseEvent::Abrupt),
                    }
                }
                _ = watched.closed() => publish(&capsule_tx, CloseEvent::Abrupt),
            }
            watched.close(quinn::VarInt::from_u32(h3::H3_NO_ERROR), b"");
        });
        let datagrams = connection.clone();
        let datagram_send = Arc::clone(&connect_send);
        tokio::spawn(async move {
            refuse_datagrams(datagrams, datagram_send, closed_tx).await;
        });

        Ok(Session {
            connection,
            session_id,
            connect_send,
            closed,
            control: Mutex::new(Some((control_send, control_recv))),
            _endpoint: endpoint,
        })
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

    /// Writes a CLOSE_WEBTRANSPORT_SESSION capsule, waits up to 5 s for the peer to acknowledge
    /// it, then closes the QUIC connection with HTTP/3 NO_ERROR.
    ///
    /// The 5 s bound matches the reference binding's close acknowledgement wait. The capsule is
    /// the application close. The QUIC close carries no application reason.
    pub async fn close(&self, code: u32, reason: &[u8]) {
        close_connection(&self.connection, &self.connect_send, code, reason).await;
    }
}

/// Application close code `protocol-violation` (OT-SES-240). The reason is the code's name.
const PROTOCOL_VIOLATION: u32 = 1;
const PROTOCOL_VIOLATION_REASON: &[u8] = b"protocol-violation";

/// The first QUIC datagram closes the session. The receive buffer stays open so a peer that
/// requires the HTTP/3 datagram settings still accepts the CONNECT.
async fn refuse_datagrams(
    connection: quinn::Connection,
    connect_send: Arc<Mutex<quinn::SendStream>>,
    closed: watch::Sender<CloseEvent>,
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
        PROTOCOL_VIOLATION,
        PROTOCOL_VIOLATION_REASON,
    )
    .await;
}

async fn close_connection(
    connection: &quinn::Connection,
    connect_send: &Mutex<quinn::SendStream>,
    code: u32,
    reason: &[u8],
) {
    if let Ok(frame) = h3::encode_close_frame(code, reason) {
        let mut send = connect_send.lock().await;
        if send.write_all(&frame).await.is_ok() {
            let _ = send.finish();
            let _ = tokio::time::timeout(CLOSE_ACK_TIMEOUT, send.stopped()).await;
        }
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
        match h3::read_frame(&mut recv).await? {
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

/// Tries every resolved address in order (IPv6 first when that is what the resolver returns).
async fn dial(
    host: &str,
    port: u16,
    server_name: &str,
    client: quinn::ClientConfig,
) -> Result<(quinn::Endpoint, quinn::Connection), ConnectError> {
    let resolved = tokio::net::lookup_host((host, port))
        .await
        .map(|found| found.collect());
    let addresses = with_localhost_fallback(host, port, resolved)?;
    let mut last_error = format!("{host} did not resolve");
    for address in addresses {
        let bind: SocketAddr = if address.is_ipv6() {
            "[::]:0".parse()?
        } else {
            "0.0.0.0:0".parse()?
        };
        let endpoint = quinn::Endpoint::client(bind)?;
        let attempt = async {
            endpoint
                .connect_with(client.clone(), address, server_name)
                .map_err(|error| error.to_string())?
                .await
                .map_err(|error| error.to_string())
        };
        match tokio::time::timeout(ADDRESS_TIMEOUT, attempt).await {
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
mod tests {
    use super::{
        check_timeouts, refuse_datagrams, with_localhost_fallback, CloseEvent, PinnedVerifier,
        Target, IDLE_MAX_MS, IDLE_MIN_MS, PROTOCOL_VIOLATION, PROTOCOL_VIOLATION_REASON,
    };
    use std::io::{Error, ErrorKind};
    use std::net::SocketAddr;
    use std::sync::Arc;
    use std::time::Duration;

    fn failed() -> std::io::Result<Vec<SocketAddr>> {
        Err(Error::new(ErrorKind::Other, "failed to lookup address"))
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
        let connection = pair.client.clone();
        tokio::spawn(async move {
            refuse_datagrams(connection, send, tx).await;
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

    struct QuicPair {
        client: quinn::Connection,
        server: quinn::Connection,
        _client_endpoint: quinn::Endpoint,
        _server_endpoint: quinn::Endpoint,
    }

    async fn quic_pair() -> QuicPair {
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
        let server_config = quinn::ServerConfig::with_crypto(Arc::new(
            quinn::crypto::rustls::QuicServerConfig::try_from(server_crypto).unwrap(),
        ));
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
}
