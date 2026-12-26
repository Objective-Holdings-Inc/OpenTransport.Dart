//! C ABI for the open_transport Dart package. Every async operation takes the caller's port and a
//! request id, and completes with a message posted (`Dart_PostCObject`) to that port: a
//! `Uint8List` of `request: i64, handle: i64, status: i32` in native byte order, then `data`.
//!
//! - `status == 0` (`OT_OK`): success. `handle` is the new session or stream handle when one was
//!   created. `data` is a received chunk for `ot_read`, or the control-stream handle (i64, native
//!   endian) for `ot_connect`.
//! - `status == 1` (`OT_END`): `ot_read` reached a clean end of the stream.
//! - `status == 2` (`OT_PEER_CLOSE`): `ot_wait_closed` observed the session end. `data` is one byte
//!   `0` when the connection ended with no capsule, or `1` followed by a big-endian `u32` code and
//!   the reason bytes when a CLOSE capsule was read.
//! - `status == 3` (`OT_CANCELLED`): `ot_cancel_read` or `ot_cancel_write` abandoned the in-flight
//!   call. A cancel with nothing in flight completes nothing.
//! - `status == 4` (`OT_RESET`): the peer reset or stopped the stream. `handle` is the application
//!   error code, or `-1` when the HTTP/3 code is not a mapped application code.
//! - `status == 5` (`OT_SESSION`): the connection was lost. The Dart side waits until the
//!   peer-close event has set the close code, then ends the read. This is not itself a close code.
//! - `status == -1` (`OT_ERROR`): `data` is a UTF-8 error message.
//! - `status == -2` (`OT_REJECTED`): `ot_connect` got a non-2xx response; `handle` is its status.
//!
//! Never a Dart callback pointer: the library outlives the isolate that loaded it, and calling a
//! dead isolate's callback is a use-after-free. The VM drops messages for a closed port instead.
//!
//! # Pointers
//!
//! Every pointer and length is checked before it is read: null with a positive length, a negative
//! length, a length above the cap, and any non-null address below `0x1000` (which includes the
//! non-null garbage `0x1`) are refused. `u8` alignment is 1 and is still checked. Bytes are copied
//! before the call returns. A high address that is not mapped can still fault; that is the residual
//! risk of a C ABI.
//!
//! # Ownership
//!
//! The library owns every session and stream in the handle table. `ot_close` and `ot_stream_free`
//! remove the handle before they return and finish the QUIC object in the background. A session
//! close also removes its streams, so the handle count returns to baseline synchronously.
//!
//! A finalizer token is one `i64` holding a handle. The library allocates it (`ot_token_new`) and
//! frees it, with one allocator, so the caller's allocator never frees it and this library never
//! frees the caller's memory. A token is freed exactly once: by a finalizer entry point
//! (`ot_finalize_session`, `ot_finalize_stream`), which also releases the handle and does not call
//! Dart, or by `ot_token_free`, after an explicit close has detached the finalizer.
//! `ot_token_count` is the number of live tokens, a diagnostic for tests and leak checks.

mod h3;
mod huffman;
mod session;

use std::collections::HashMap;
use std::ffi::c_char;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

use session::{ConnectError, ConnectOptions, Session};
use tokio::sync::Notify;

/// `bool Dart_PostCObject(Dart_Port port_id, Dart_CObject* message)` (`NativeApi.postCObject`).
pub type PostCObject = extern "C" fn(port: i64, message: *mut CObject) -> bool;

const DART_COBJECT_NULL: i32 = 0;
const DART_COBJECT_TYPED_DATA: i32 = 7;
const DART_TYPED_DATA_UINT8: i32 = 2;
const HEADER: usize = 20;

/// Addresses below this are refused. `0x1` is the non-null garbage a hot restart can leave behind.
const POINTER_FLOOR: usize = 0x1000;
const TEXT_CAP: usize = 8 * 1024;
const HEADER_CAP: usize = 8 * 1024;
const HASH_CAP: usize = 32 * 32;
const WRITE_CAP: usize = 16 * 1024 * 1024 + 16;
const REASON_CAP: usize = h3::MAX_CLOSE_REASON;

#[repr(C)]
#[derive(Clone, Copy)]
struct TypedData {
    kind: i32,
    length: isize,
    values: *const u8,
}

/// `Dart_CObject` from `dart_native_api.h`; only `as_typed_data` is used. The padding keeps the
/// union as large as the C one (`as_external_typed_data`, five words).
#[repr(C)]
union CObjectValue {
    typed_data: TypedData,
    _size: [usize; 5],
}

#[repr(C)]
pub struct CObject {
    kind: i32,
    value: CObjectValue,
}

const OT_OK: i32 = 0;
const OT_END: i32 = 1;
const OT_PEER_CLOSE: i32 = 2;
const OT_CANCELLED: i32 = 3;
const OT_RESET: i32 = 4;
const OT_SESSION: i32 = 5;
const OT_ERROR: i32 = -1;
const OT_REJECTED: i32 = -2;
const READ_CHUNK: usize = 64 * 1024;

struct Stream {
    /// Set by `ot_finish` before its task is spawned: the application finished its direction, so a release that wins the
    /// race against that task finishes the direction too, and does not reset it (which would drop what is unacknowledged).
    finished: AtomicBool,
    send: tokio::sync::Mutex<Option<quinn::SendStream>>,
    recv: tokio::sync::Mutex<Option<quinn::RecvStream>>,
    read_gen: AtomicU64,
    write_gen: AtomicU64,
    read_notify: Notify,
    write_notify: Notify,
}

impl Stream {
    fn new(send: quinn::SendStream, recv: quinn::RecvStream) -> Self {
        Self {
            finished: AtomicBool::new(false),
            send: tokio::sync::Mutex::new(Some(send)),
            recv: tokio::sync::Mutex::new(Some(recv)),
            read_gen: AtomicU64::new(0),
            write_gen: AtomicU64::new(0),
            read_notify: Notify::new(),
            write_notify: Notify::new(),
        }
    }
}

enum Entry {
    Session(Arc<Session>),
    Stream(Arc<Stream>),
}

/// A session or stream, the port of the isolate that opened it, and the parent session handle
/// (`0` when this slot is itself a session).
struct Slot {
    owner: i64,
    parent: i64,
    entry: Entry,
}

struct State {
    runtime: tokio::runtime::Runtime,
    post: PostCObject,
    handles: Mutex<HashMap<i64, Slot>>,
    next: AtomicI64,
}

static STATE: OnceLock<State> = OnceLock::new();

fn state() -> &'static State {
    STATE.get().expect("ot_init must be called first")
}

/// Where a request completes: the port of the isolate that started it.
#[derive(Clone, Copy)]
struct Reply {
    port: i64,
    request: i64,
}

impl Reply {
    fn complete(self, status: i32, handle: i64, data: &[u8]) {
        let mut bytes = Vec::with_capacity(HEADER + data.len());
        bytes.extend_from_slice(&self.request.to_ne_bytes());
        bytes.extend_from_slice(&handle.to_ne_bytes());
        bytes.extend_from_slice(&status.to_ne_bytes());
        bytes.extend_from_slice(data);
        let mut message = CObject {
            kind: DART_COBJECT_TYPED_DATA,
            value: CObjectValue {
                typed_data: TypedData {
                    kind: DART_TYPED_DATA_UINT8,
                    length: bytes.len() as isize,
                    values: bytes.as_ptr(),
                },
            },
        };
        // The VM copies the bytes. A closed port drops the message, so release a handle
        // this completion created (`ot_connect`, `ot_open_bi`). A reset code is not one.
        if !(state().post)(self.port, &mut message) && failed_post_releases(status, handle) {
            release(handle, 0, &[]);
        }
    }

    fn fail(self, message: impl AsRef<str>) {
        self.complete(OT_ERROR, 0, message.as_ref().as_bytes());
    }
}

/// The error and its cause chain, e.g. `connection lost: timed out`.
pub(crate) fn describe(error: &dyn std::error::Error) -> String {
    let mut message = error.to_string();
    let mut source = error.source();
    while let Some(cause) = source {
        message.push_str(": ");
        message.push_str(&cause.to_string());
        source = cause.source();
    }
    message
}

fn insert(owner: i64, parent: i64, entry: Entry) -> i64 {
    let state = state();
    let handle = state.next.fetch_add(1, Ordering::Relaxed);
    state.handles.lock().unwrap().insert(
        handle,
        Slot {
            owner,
            parent,
            entry,
        },
    );
    handle
}

fn session(handle: i64) -> Option<Arc<Session>> {
    match state().handles.lock().unwrap().get(&handle) {
        Some(Slot {
            entry: Entry::Session(session),
            ..
        }) => Some(session.clone()),
        _ => None,
    }
}

fn stream(handle: i64) -> Option<Arc<Stream>> {
    match state().handles.lock().unwrap().get(&handle) {
        Some(Slot {
            entry: Entry::Stream(stream),
            ..
        }) => Some(stream.clone()),
        _ => None,
    }
}

/// Runs `body` and turns a panic into an error completion instead of unwinding into Dart.
/// `request == 0` reports nothing.
fn guarded(reply: Reply, body: impl FnOnce()) {
    if catch_unwind(AssertUnwindSafe(body)).is_err() && reply.request != 0 {
        let _ = catch_unwind(|| reply.fail("open_transport native panic"));
    }
}

const QUIET: Reply = Reply {
    port: 0,
    request: 0,
};

fn spawn(reply: Reply, future: impl std::future::Future<Output = ()> + Send + 'static) {
    state().runtime.spawn(async move {
        if tokio::spawn(future).await.is_err() {
            reply.fail("open_transport native task panicked");
        }
    });
}

/// Copies `len` bytes. A length of 0 is empty and does not read `ptr`.
///
/// # Ownership
/// The returned buffer is owned by the caller. `ptr` is only borrowed for this call.
fn read_bytes(ptr: *const u8, len: i64, cap: usize) -> Result<Vec<u8>, &'static str> {
    if len < 0 {
        return Err("length is negative");
    }
    if len == 0 {
        return Ok(Vec::new());
    }
    if ptr.is_null() {
        return Err("null pointer with a positive length");
    }
    if (ptr as usize) < POINTER_FLOOR {
        return Err("pointer is not a valid address");
    }
    if !(ptr as usize).is_multiple_of(std::mem::align_of::<u8>()) {
        return Err("pointer is not aligned");
    }
    let len = len as usize;
    if len > cap {
        return Err("length exceeds the cap");
    }
    // SAFETY: non-null, address >= 0x1000, aligned for u8, and `len` <= `cap`. The bytes are
    // copied before return. A pointer that passes these checks and is still unmapped can fault.
    Ok(unsafe { std::slice::from_raw_parts(ptr, len) }.to_vec())
}

/// Copies a NUL-terminated UTF-8 string of at most `TEXT_CAP` bytes, or `None` for null.
///
/// # Ownership
/// The returned string is owned. The C string is only borrowed, and it is not read past its NUL
/// or past the cap.
fn read_text(ptr: *const c_char) -> Result<Option<String>, &'static str> {
    if ptr.is_null() {
        return Ok(None);
    }
    if (ptr as usize) < POINTER_FLOOR {
        return Err("pointer is not a valid address");
    }
    let mut bytes = Vec::new();
    // SAFETY: the address floor was checked. Bytes are read one at a time and the scan stops at
    // NUL or at the cap. It does not form a slice longer than the bytes already read.
    unsafe {
        let mut cursor = ptr as *const u8;
        for _ in 0..=TEXT_CAP {
            let byte = *cursor;
            if byte == 0 {
                return std::str::from_utf8(&bytes)
                    .map(|text| Some(text.to_string()))
                    .map_err(|_| "text is not UTF-8");
            }
            bytes.push(byte);
            cursor = cursor.add(1);
        }
    }
    Err("text exceeds the cap")
}

fn split_hashes(bytes: &[u8]) -> Result<Vec<[u8; 32]>, &'static str> {
    let (chunks, remainder) = bytes.as_chunks::<32>();
    if !remainder.is_empty() {
        return Err("certificate hashes must be a multiple of 32 bytes");
    }
    Ok(chunks.to_vec())
}

fn split_headers(bytes: &[u8]) -> Result<Vec<(String, String)>, &'static str> {
    if bytes.is_empty() {
        return Ok(Vec::new());
    }
    let Some(body) = bytes.strip_suffix(&[0]) else {
        return Err("headers must end with NUL");
    };
    if body.is_empty() {
        return Err("headers must be name, value pairs");
    }
    let mut parts = Vec::new();
    for part in body.split(|byte| *byte == 0) {
        let text = std::str::from_utf8(part).map_err(|_| "a header is not UTF-8")?;
        parts.push(text.to_string());
    }
    let (pairs, remainder) = parts.as_chunks::<2>();
    if !remainder.is_empty() {
        return Err("headers must be name, value pairs");
    }
    let mut out = Vec::with_capacity(pairs.len());
    for [name, value] in pairs {
        if name.is_empty() {
            return Err("header name must not be empty");
        }
        out.push((name.clone(), value.clone()));
    }
    Ok(out)
}

fn application_handle(code: u64) -> i64 {
    h3::application_code_from_http3(code)
        .map(i64::from)
        .unwrap_or(-1)
}

fn mapped_varint(code: u32) -> Result<quinn::VarInt, &'static str> {
    quinn::VarInt::from_u64(h3::webtransport_application_code(code))
        .map_err(|_| "application code does not fit a QUIC varint")
}

fn cancel_flag(flag: &AtomicU64, notify: &Notify) {
    flag.fetch_add(1, Ordering::AcqRel);
    notify.notify_waiters();
}

async fn cancelled(flag: &AtomicU64, start: u64, notify: &Notify) {
    loop {
        // Create the waiter before reading the flag so a cancel between the two is not lost.
        let notified = notify.notified();
        if flag.load(Ordering::Acquire) != start {
            return;
        }
        notified.await;
    }
}

/// Removes a handle. A session also removes its streams. The QUIC close runs after the map update,
/// so `ot_handle_count` is back to baseline before this returns.
fn release(handle: i64, code: u32, reason: &[u8]) {
    let Some(state) = STATE.get() else {
        return;
    };
    let removed = {
        let mut handles = state.handles.lock().unwrap();
        let Some(slot) = handles.remove(&handle) else {
            return;
        };
        match slot.entry {
            Entry::Session(session) => {
                let children: Vec<i64> = handles
                    .iter()
                    .filter(|(_, child)| child.parent == handle)
                    .map(|(id, _)| *id)
                    .collect();
                let mut streams = Vec::with_capacity(children.len());
                for id in children {
                    if let Some(Slot {
                        entry: Entry::Stream(stream),
                        ..
                    }) = handles.remove(&id)
                    {
                        streams.push(stream);
                    }
                }
                Some((Some(session), streams))
            }
            Entry::Stream(stream) => Some((None, vec![stream])),
        }
    };
    let Some((session, streams)) = removed else {
        return;
    };
    let reason = reason.to_vec();
    state.runtime.spawn(async move {
        if let Some(session) = session {
            session.close(code, &reason).await;
        }
        for stream in streams {
            end_stream(stream).await;
        }
    });
}

async fn end_stream(stream: Arc<Stream>) {
    cancel_flag(&stream.read_gen, &stream.read_notify);
    cancel_flag(&stream.write_gen, &stream.write_notify);
    #[cfg(feature = "kestrel_fin")]
    {
        if let Some(mut send) = stream.send.lock().await.take() {
            let _ = send.finish();
        }
        if let Some(mut recv) = stream.recv.lock().await.take() {
            let drain =
                async { while let Ok(Some(_)) = recv.read_chunk(READ_CHUNK, true).await {} };
            if tokio::time::timeout(std::time::Duration::from_secs(2), drain)
                .await
                .is_err()
            {
                let _ = recv.stop(0u32.into());
            }
        }
    }
    #[cfg(not(feature = "kestrel_fin"))]
    {
        let Ok(code) = mapped_varint(0) else {
            return;
        };
        if let Some(mut send) = stream.send.lock().await.take() {
            if stream.finished.load(Ordering::SeqCst) {
                let _ = send.finish();
            } else {
                let _ = send.reset(code);
            }
        }
        if let Some(mut recv) = stream.recv.lock().await.take() {
            let _ = recv.stop(code);
        }
    }
}

fn peer_close_payload(event: session::CloseEvent) -> (i32, Vec<u8>) {
    match event {
        session::CloseEvent::Capsule { code, reason } => {
            let mut data = Vec::with_capacity(5 + reason.len());
            data.push(1);
            data.extend_from_slice(&code.to_be_bytes());
            data.extend_from_slice(&reason);
            (OT_PEER_CLOSE, data)
        }
        session::CloseEvent::Abrupt | session::CloseEvent::Pending => (OT_PEER_CLOSE, vec![0]),
    }
}

fn read_outcome(error: quinn::ReadError) -> (i32, i64, Vec<u8>) {
    match error {
        quinn::ReadError::Reset(code) => {
            (OT_RESET, application_handle(code.into_inner()), Vec::new())
        }
        quinn::ReadError::ConnectionLost(_) => (OT_SESSION, 0, Vec::new()),
        other => (OT_ERROR, 0, describe(&other).into_bytes()),
    }
}

fn write_outcome(error: quinn::WriteError) -> (i32, i64, Vec<u8>) {
    match error {
        quinn::WriteError::Stopped(code) => {
            (OT_RESET, application_handle(code.into_inner()), Vec::new())
        }
        quinn::WriteError::ConnectionLost(_) => (OT_SESSION, 0, Vec::new()),
        other => (OT_ERROR, 0, describe(&other).into_bytes()),
    }
}

/// Starts the runtime on first use. Every isolate calls it once with its own port. Sessions and
/// streams whose isolate is gone are released here: a probe message to their port is refused.
///
/// # Ownership
/// `post` is a function pointer the VM keeps valid for the process. It is stored and not freed.
#[no_mangle]
pub extern "C" fn ot_init(post: PostCObject, port: i64) -> i32 {
    let started = catch_unwind(|| {
        let state = STATE.get_or_init(|| State {
            runtime: tokio::runtime::Builder::new_multi_thread()
                .worker_threads(2)
                .thread_name("open-transport")
                .enable_all()
                .build()
                .expect("tokio runtime"),
            post,
            handles: Mutex::new(HashMap::new()),
            next: AtomicI64::new(1),
        });
        let mut owners: Vec<i64> = {
            let handles = state.handles.lock().unwrap();
            handles.values().map(|slot| slot.owner).collect()
        };
        owners.sort_unstable();
        owners.dedup();
        for owner in owners.into_iter().filter(|owner| *owner != port) {
            let mut probe = CObject {
                kind: DART_COBJECT_NULL,
                value: CObjectValue { _size: [0; 5] },
            };
            if !(state.post)(owner, &mut probe) {
                let orphans: Vec<i64> = {
                    let handles = state.handles.lock().unwrap();
                    handles
                        .iter()
                        .filter(|(_, slot)| slot.owner == owner)
                        .map(|(handle, _)| *handle)
                        .collect()
                };
                // A reaped isolate did not send a reason. Code 0 with an empty reason is what the
                // reference binding's dispose sends; the peer maps it to going-away.
                orphans
                    .into_iter()
                    .for_each(|handle| release(handle, 0, &[]));
            }
        }
    });
    if started.is_ok() {
        OT_OK
    } else {
        OT_ERROR
    }
}

/// Opens a WebTransport session. `hashes` is concatenated SHA-256 digests, a multiple of 32.
/// `headers` is `name\0value\0` pairs. `idle_ms` and `keep_alive_ms` are OT-SES-021 bounds.
/// `connect_timeout_ms` bounds the dial, HTTP/3 SETTINGS, CONNECT, and control-stream handshake.
///
/// # Ownership
/// Every pointer is copied before this returns. The caller keeps and frees its own buffers.
/// On success the completion `handle` is the session and `data` is the control-stream handle.
#[no_mangle]
pub extern "C" fn ot_connect(
    port: i64,
    request: i64,
    url: *const c_char,
    connect_host: *const c_char,
    hashes: *const u8,
    hashes_len: i64,
    allow_any_certificate: i32,
    headers: *const u8,
    headers_len: i64,
    idle_ms: i64,
    keep_alive_ms: i64,
    connect_timeout_ms: i64,
) {
    let reply = Reply { port, request };
    guarded(reply, || {
        let url = match read_text(url) {
            Ok(Some(url)) => url,
            Ok(None) => return reply.fail("url is required"),
            Err(error) => return reply.fail(error),
        };
        let connect_host = match read_text(connect_host) {
            Ok(value) => value,
            Err(error) => return reply.fail(error),
        };
        let certificate_hashes =
            match read_bytes(hashes, hashes_len, HASH_CAP).and_then(|bytes| split_hashes(&bytes)) {
                Ok(hashes) => hashes,
                Err(error) => return reply.fail(error),
            };
        let headers = match read_bytes(headers, headers_len, HEADER_CAP)
            .and_then(|bytes| split_headers(&bytes))
        {
            Ok(headers) => headers,
            Err(error) => return reply.fail(error),
        };
        if idle_ms < 0 || keep_alive_ms < 0 {
            return reply.fail("a timeout is negative");
        }
        if connect_timeout_ms <= 0 {
            return reply.fail("connect timeout must be positive");
        }
        let idle = std::time::Duration::from_millis(idle_ms as u64);
        let keep_alive = std::time::Duration::from_millis(keep_alive_ms as u64);
        let connect_timeout = std::time::Duration::from_millis(connect_timeout_ms as u64);
        if let Err(error) = session::check_timeouts(idle, keep_alive) {
            return reply.fail(error);
        }
        let options = ConnectOptions {
            url,
            connect_host,
            certificate_hashes,
            allow_any_certificate: allow_any_certificate != 0,
            headers,
            idle,
            keep_alive,
            connect_timeout,
        };
        spawn(reply, async move {
            match Session::connect(options).await {
                Ok(session) => {
                    let Some((send, recv)) = session.take_control().await else {
                        reply.fail("the session has no control stream");
                        return;
                    };
                    let session_handle = insert(reply.port, 0, Entry::Session(Arc::new(session)));
                    let control_handle = insert(
                        reply.port,
                        session_handle,
                        Entry::Stream(Arc::new(Stream::new(send, recv))),
                    );
                    reply.complete(OT_OK, session_handle, &control_handle.to_ne_bytes());
                }
                Err(ConnectError::Rejected(status)) => {
                    reply.complete(OT_REJECTED, status as i64, &[])
                }
                Err(ConnectError::Failed(message)) => reply.fail(message),
            }
        });
    });
}

/// Completes with `OT_PEER_CLOSE` once the session ends.
///
/// # Ownership
/// No buffer crosses this call. The completion copies the close payload into the posted message.
#[no_mangle]
pub extern "C" fn ot_wait_closed(port: i64, request: i64, session_handle: i64) {
    let reply = Reply { port, request };
    guarded(reply, || {
        let Some(session) = session(session_handle) else {
            reply.complete(OT_PEER_CLOSE, 0, &[0]);
            return;
        };
        spawn(reply, async move {
            let event = session.wait_closed().await;
            let (status, data) = peer_close_payload(event);
            reply.complete(status, 0, &data);
        });
    });
}

/// Opens a bidirectional WebTransport stream on an existing session.
#[no_mangle]
pub extern "C" fn ot_open_bi(port: i64, request: i64, session_handle: i64) {
    let reply = Reply { port, request };
    guarded(reply, || {
        let Some(session) = session(session_handle) else {
            return reply.fail("session is closed");
        };
        spawn(reply, async move {
            match session.open_bi().await {
                Ok((send, recv)) => {
                    let handle = insert(
                        reply.port,
                        session_handle,
                        Entry::Stream(Arc::new(Stream::new(send, recv))),
                    );
                    reply.complete(OT_OK, handle, &[]);
                }
                Err(message) => reply.fail(message),
            }
        });
    });
}

/// Writes `len` bytes. One write is in flight per stream; QUIC is the bound.
///
/// # Ownership
/// `data` is copied before this returns. The caller keeps its buffer.
#[no_mangle]
pub extern "C" fn ot_write(port: i64, request: i64, stream_handle: i64, data: *const u8, len: i64) {
    let reply = Reply { port, request };
    guarded(reply, || {
        let Some(stream) = stream(stream_handle) else {
            return reply.fail("stream is closed");
        };
        let bytes = match read_bytes(data, len, WRITE_CAP) {
            Ok(bytes) => bytes,
            Err(error) => return reply.fail(error),
        };
        spawn(reply, async move {
            let generation = stream.write_gen.load(Ordering::Acquire);
            let write = async {
                let mut send = stream.send.lock().await;
                match send.as_mut() {
                    Some(send) => send.write_all(&bytes).await,
                    None => Err(quinn::WriteError::ClosedStream),
                }
            };
            tokio::select! {
                result = write => match result {
                    Ok(()) => reply.complete(OT_OK, 0, &[]),
                    Err(error) => {
                        let (status, handle, data) = write_outcome(error);
                        reply.complete(status, handle, &data);
                    }
                },
                _ = cancelled(&stream.write_gen, generation, &stream.write_notify) => {
                    reply.complete(OT_CANCELLED, 0, &[]);
                }
            }
        });
    });
}

/// Reads the next chunk.
#[no_mangle]
pub extern "C" fn ot_read(port: i64, request: i64, stream_handle: i64) {
    let reply = Reply { port, request };
    guarded(reply, || {
        let Some(stream) = stream(stream_handle) else {
            return reply.complete(OT_END, 0, &[]);
        };
        spawn(reply, async move {
            let generation = stream.read_gen.load(Ordering::Acquire);
            let read = async {
                let mut recv = stream.recv.lock().await;
                let Some(reader) = recv.as_mut() else {
                    return Err(quinn::ReadError::ClosedStream);
                };
                reader.read_chunk(READ_CHUNK, true).await
            };
            tokio::select! {
                result = read => match result {
                    Ok(Some(chunk)) => reply.complete(OT_OK, 0, &chunk.bytes),
                    Ok(None) => reply.complete(OT_END, 0, &[]),
                    Err(quinn::ReadError::ClosedStream) => reply.complete(OT_END, 0, &[]),
                    Err(error) => {
                        let (status, handle, data) = read_outcome(error);
                        reply.complete(status, handle, &data);
                    }
                },
                _ = cancelled(&stream.read_gen, generation, &stream.read_notify) => {
                    reply.complete(OT_CANCELLED, 0, &[]);
                }
            }
        });
    });
}

/// Finishes the send side (FIN). The receive side stays readable.
#[no_mangle]
pub extern "C" fn ot_finish(stream_handle: i64) {
    guarded(QUIET, || {
        if let Some(stream) = stream(stream_handle) {
            stream.finished.store(true, Ordering::SeqCst);
            state().runtime.spawn(async move {
                if let Some(mut send) = stream.send.lock().await.take() {
                    let _ = send.finish();
                }
            });
        }
    });
}

/// Abandons an in-flight `ot_read`. A stream with no read waiting is unchanged.
#[no_mangle]
pub extern "C" fn ot_cancel_read(stream_handle: i64) {
    guarded(QUIET, || {
        if let Some(stream) = stream(stream_handle) {
            cancel_flag(&stream.read_gen, &stream.read_notify);
        }
    });
}

/// Abandons an in-flight `ot_write` so a blocked write releases its send lock.
#[no_mangle]
pub extern "C" fn ot_cancel_write(stream_handle: i64) {
    guarded(QUIET, || {
        if let Some(stream) = stream(stream_handle) {
            cancel_flag(&stream.write_gen, &stream.write_notify);
        }
    });
}

/// Resets both directions with an application code (RESET_STREAM and STOP_SENDING).
#[no_mangle]
pub extern "C" fn ot_reset(port: i64, request: i64, stream_handle: i64, code: i64) {
    let reply = Reply { port, request };
    guarded(reply, || {
        if code < 0 || code > u32::MAX as i64 {
            return reply.fail("reset code is out of range");
        }
        let Some(stream) = stream(stream_handle) else {
            return reply.fail("stream is closed");
        };
        let Ok(varint) = mapped_varint(code as u32) else {
            return reply.fail("application code does not fit a QUIC varint");
        };
        spawn(reply, async move {
            // Cancel first, without the stream locks, so an in-flight read or write drops its
            // guard and this reset can take the streams.
            cancel_flag(&stream.read_gen, &stream.read_notify);
            cancel_flag(&stream.write_gen, &stream.write_notify);
            if let Some(mut send) = stream.send.lock().await.take() {
                let _ = send.reset(varint);
            }
            if let Some(mut recv) = stream.recv.lock().await.take() {
                let _ = recv.stop(varint);
            }
            // `code` is the application reset code. It is not a handle: a closed port
            // must not `release` it, or a code of 1 through 6 drops another isolate's slot.
            reply.complete(OT_OK, reset_success_handle(code), &[]);
        });
    });
}

/// Whether a failed post should release `handle`. Only an `OT_OK` completion that created a
/// session or stream does. `ot_reset` reports success with handle 0.
fn failed_post_releases(status: i32, handle: i64) -> bool {
    status == OT_OK && handle != 0
}

/// Handle field of a successful `ot_reset`. The application code stays out of this field.
fn reset_success_handle(_code: i64) -> i64 {
    0
}

/// Releases a stream. The default path resets both directions with application code cancel, except a send direction
/// that the application finished with `ot_finish`: that one is finished, not reset, so what it still has queued is
/// delivered. The `kestrel_fin` feature finishes and drains instead.
#[no_mangle]
pub extern "C" fn ot_stream_free(stream_handle: i64) {
    guarded(QUIET, || release(stream_handle, 0, &[]));
}

/// Live sessions and streams. 0 before `ot_init`, -1 if the table is poisoned.
#[no_mangle]
pub extern "C" fn ot_handle_count() -> i64 {
    STATE.get().map_or(0, |state| {
        state
            .handles
            .lock()
            .map_or(-1, |handles| handles.len() as i64)
    })
}

/// Ends the session with an application close code and a UTF-8 reason, and releases it.
///
/// # Ownership
/// `reason` is copied before this returns. Invalid arguments return `OT_ERROR` and do not close
/// and do not read a rejected pointer. `OT_OK` means the handle was removed.
#[no_mangle]
pub extern "C" fn ot_close(
    session_handle: i64,
    code: i64,
    reason: *const u8,
    reason_len: i64,
) -> i32 {
    let mut status = OT_ERROR;
    guarded(QUIET, || {
        if code < 0 || code > u32::MAX as i64 {
            return;
        }
        let Ok(bytes) = read_bytes(reason, reason_len, REASON_CAP) else {
            return;
        };
        if std::str::from_utf8(&bytes).is_err() {
            return;
        }
        let state = STATE.get();
        let exists = state.is_some_and(|state| {
            matches!(
                state.handles.lock().unwrap().get(&session_handle),
                Some(Slot {
                    entry: Entry::Session(_),
                    ..
                })
            )
        });
        if !exists {
            return;
        }
        release(session_handle, code as u32, &bytes);
        status = OT_OK;
    });
    status
}

/// Live finalizer tokens: allocated by `ot_token_new` and not yet freed.
static TOKENS: AtomicI64 = AtomicI64::new(0);

/// Allocates a finalizer token holding `handle`.
///
/// # Ownership
/// The caller owns the token until it passes it to exactly one of `ot_token_free`,
/// `ot_finalize_session` or `ot_finalize_stream`, which free it with the allocator that made it.
#[no_mangle]
pub extern "C" fn ot_token_new(handle: i64) -> *mut i64 {
    TOKENS.fetch_add(1, Ordering::Relaxed);
    Box::into_raw(Box::new(handle))
}

/// Frees a token without releasing its handle: the explicit close has released it already.
///
/// # Ownership
/// Takes the token from `ot_token_new`. A token that is null, below `0x1000`, or misaligned is
/// ignored and not freed.
#[no_mangle]
pub extern "C" fn ot_token_free(token: *mut i64) {
    let _ = catch_unwind(|| take_token(token));
}

/// Live tokens. A token bound to an object that was collected is freed by its finalizer. A diagnostic
/// for tests and leak checks: a binding never acts on it.
#[no_mangle]
pub extern "C" fn ot_token_count() -> i64 {
    TOKENS.load(Ordering::Relaxed)
}

/// Finalizer for a session token.
///
/// # Ownership
/// Takes the token from `ot_token_new` and frees it. It does not call Dart. The handle is closed
/// with code 0 and an empty reason, which the peer maps to going-away, matching dispose of the
/// reference binding. A token that is null, below `0x1000`, or misaligned is ignored and not
/// freed.
#[no_mangle]
pub extern "C" fn ot_finalize_session(token: *mut i64) {
    let _ = catch_unwind(|| finalize(token));
}

/// Finalizer for a stream token. Ownership is the same as [`ot_finalize_session`].
#[no_mangle]
pub extern "C" fn ot_finalize_stream(token: *mut i64) {
    let _ = catch_unwind(|| finalize(token));
}

fn finalize(token: *mut i64) {
    if let Some(handle) = take_token(token) {
        release(handle, 0, &[]);
    }
}

/// Frees a token and returns its handle, or `None` for a refused address.
fn take_token(token: *mut i64) -> Option<i64> {
    if token.is_null() || (token as usize) < POINTER_FLOOR {
        return None;
    }
    if !(token as usize).is_multiple_of(std::mem::align_of::<i64>()) {
        return None;
    }
    // SAFETY: the token passed the null, floor and alignment checks, and the caller passes only a
    // token from `ot_token_new`, once. `Box::from_raw` frees it with the allocator that made it.
    let handle = *unsafe { Box::from_raw(token) };
    TOKENS.fetch_sub(1, Ordering::Relaxed);
    Some(handle)
}

/// The allocator of the test binary: it counts the deallocations of one address that a test watches, on the thread of the
/// test only, so the other tests' threads cannot change the count. A token that is dropped by `Box::from_raw` is
/// deallocated once; one that is read and left behind is never deallocated, which the live-token counter cannot tell.
#[cfg(test)]
mod watched_allocator {
    use std::alloc::{GlobalAlloc, Layout, System};
    use std::cell::Cell;

    thread_local! {
        // Constant initialisers without a destructor: reading them never allocates, so the allocator may use them.
        static WATCHED: Cell<usize> = const { Cell::new(0) };
        static FREED: Cell<usize> = const { Cell::new(0) };
    }

    pub struct Watched;

    // SAFETY: every call is passed to the system allocator unchanged; the counting touches only thread-local cells.
    unsafe impl GlobalAlloc for Watched {
        unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
            unsafe { System.alloc(layout) }
        }

        unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
            WATCHED.with(|watched| {
                if watched.get() == ptr as usize {
                    FREED.with(|freed| freed.set(freed.get() + 1));
                }
            });
            unsafe { System.dealloc(ptr, layout) }
        }
    }

    /// Counts, from now on and on this thread, the deallocations of `address`.
    pub fn watch(address: usize) {
        WATCHED.set(address);
        FREED.set(0);
    }

    /// How many times the watched address was deallocated since `watch`.
    pub fn freed() -> usize {
        FREED.get()
    }
}

#[cfg(test)]
#[global_allocator]
static ALLOCATOR: watched_allocator::Watched = watched_allocator::Watched;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_null_and_low_pointers() {
        assert!(read_text(std::ptr::null()).unwrap().is_none());
        assert!(read_text(std::ptr::without_provenance::<c_char>(0x1)).is_err());
        assert!(read_bytes(std::ptr::null(), 0, 8).unwrap().is_empty());
        assert!(read_bytes(std::ptr::null(), 4, 8).is_err());
        assert!(read_bytes(std::ptr::without_provenance::<u8>(0x1), 4, 8).is_err());
        assert!(read_bytes(std::ptr::null(), -1, 8).is_err());
        let data = [1u8, 2, 3, 4];
        assert!(read_bytes(data.as_ptr(), 4, 3).is_err());
        assert_eq!(read_bytes(data.as_ptr(), 4, 4).unwrap(), data);
        let text = c"https://127.0.0.1/notes";
        assert_eq!(
            read_text(text.as_ptr()).unwrap().as_deref(),
            Some("https://127.0.0.1/notes")
        );
    }

    #[test]
    fn a_token_is_allocated_and_freed_once_by_this_library() {
        // The only test that touches tokens, so the count is not shared with another thread.
        let baseline = ot_token_count();
        let freed = ot_token_new(41);
        let finalized = ot_token_new(42);
        assert_eq!(ot_token_count(), baseline + 2);
        assert_eq!(unsafe { *freed }, 41);
        // The counter alone does not say that the memory was given back: the allocator does.
        watched_allocator::watch(freed as usize);
        ot_token_free(freed);
        assert_eq!(
            watched_allocator::freed(),
            1,
            "ot_token_free deallocates the token once"
        );
        assert_eq!(ot_token_count(), baseline + 1);
        // No runtime: the handle is not in a table, and finalize frees only the token (and allocates nothing that could
        // take the address of the freed token before the count is read).
        watched_allocator::watch(finalized as usize);
        ot_finalize_stream(finalized);
        assert_eq!(
            watched_allocator::freed(),
            1,
            "ot_finalize_stream deallocates the token once"
        );
        assert_eq!(ot_token_count(), baseline);
        for refused in [
            std::ptr::null_mut(),
            std::ptr::without_provenance_mut::<i64>(0x1),
            std::ptr::without_provenance_mut::<i64>(0x1001),
        ] {
            ot_token_free(refused);
            ot_finalize_session(refused);
            ot_finalize_stream(refused);
        }
        assert_eq!(ot_token_count(), baseline);
    }

    #[test]
    fn hashes_must_be_whole_digests() {
        assert!(split_hashes(&[0u8; 32]).is_ok());
        assert!(split_hashes(&[0u8; 31]).is_err());
        assert!(split_hashes(&[]).unwrap().is_empty());
    }

    #[test]
    fn headers_refuse_a_truncated_pair_and_bad_utf8() {
        assert_eq!(
            split_headers(b"name\0value\0").unwrap(),
            vec![("name".into(), "value".into())]
        );
        assert_eq!(
            split_headers(b"a\0\0").unwrap(),
            vec![("a".into(), String::new())]
        );
        assert_eq!(
            split_headers(b"a\0\0authorization\0Bearer T\0b\0\0").unwrap(),
            vec![
                ("a".into(), String::new()),
                ("authorization".into(), "Bearer T".into()),
                ("b".into(), String::new()),
            ]
        );
        assert!(split_headers(b"name\0").is_err());
        assert!(split_headers(b"\0val\0").is_err());
        assert!(split_headers(b"a\0b").is_err());
        assert!(split_headers(b"\0").is_err());
        assert!(split_headers(&[0xFF, 0]).is_err());
    }

    #[test]
    fn a_reset_code_is_not_a_handle() {
        // Wires 1 through 6 are the first ids the handle table issues.
        for code in 1..=6 {
            let handle = reset_success_handle(code);
            assert_eq!(handle, 0, "reset code {code} must not be released");
            assert!(!failed_post_releases(OT_OK, handle));
        }
        assert!(failed_post_releases(OT_OK, 1));
        assert!(!failed_post_releases(OT_RESET, 1));
        assert!(!failed_post_releases(OT_OK, 0));
    }

    /// A stream with the bytes of a request written, on a pair of connected endpoints; the peer's halves are returned.
    async fn written_stream() -> (
        Arc<Stream>,
        quinn::SendStream,
        quinn::RecvStream,
        session::tests::QuicPair,
    ) {
        let pair = session::tests::quic_pair().await;
        let (mut send, recv) = pair.client.open_bi().await.unwrap();
        send.write_all(b"request").await.unwrap();
        let (peer_send, peer_recv) = pair.server.accept_bi().await.unwrap();
        (
            Arc::new(Stream::new(send, recv)),
            peer_send,
            peer_recv,
            pair,
        )
    }

    #[cfg(not(feature = "kestrel_fin"))]
    #[tokio::test]
    async fn a_release_that_wins_the_race_against_the_finish_task_finishes_the_send_half() {
        // `ot_finish` set the flag and spawned its task; the release took the send half first. The peer must read what was
        // written and then the end of the stream, not a reset.
        let (stream, _peer_send, mut peer_recv, _pair) = written_stream().await;
        stream.finished.store(true, Ordering::SeqCst);
        end_stream(stream).await;
        let received = peer_recv.read_to_end(64).await;
        assert_eq!(
            received.expect("a finished stream is not reset"),
            b"request"
        );
    }

    #[cfg(not(feature = "kestrel_fin"))]
    #[tokio::test]
    async fn a_release_of_a_send_half_that_was_not_finished_resets_it() {
        let (stream, _peer_send, mut peer_recv, _pair) = written_stream().await;
        end_stream(stream).await;
        let received = peer_recv.read_to_end(64).await;
        assert!(
            matches!(
                received,
                Err(quinn::ReadToEndError::Read(quinn::ReadError::Reset(_)))
            ),
            "{received:?}"
        );
    }

    #[test]
    fn close_rejects_a_bad_reason_without_a_runtime() {
        // No ot_init: a rejected pointer must not be dereferenced and must not panic.
        assert_eq!(
            ot_close(1, 0, std::ptr::without_provenance::<u8>(0x1), 4),
            OT_ERROR
        );
        assert_eq!(ot_close(1, -1, std::ptr::null(), 0), OT_ERROR);
        assert_eq!(ot_close(1, 0, std::ptr::null(), 4), OT_ERROR);
    }

    #[test]
    fn ot_connect_refuses_non_positive_connect_timeout() {
        static REPLIES: Mutex<Vec<(i64, i32, String)>> = Mutex::new(Vec::new());

        extern "C" fn capture(port: i64, object: *mut CObject) -> bool {
            if port == 777 && !object.is_null() {
                let obj = unsafe { &*object };
                if obj.kind == DART_COBJECT_TYPED_DATA {
                    let td = unsafe { obj.value.typed_data };
                    let bytes =
                        unsafe { std::slice::from_raw_parts(td.values, td.length as usize) };
                    if bytes.len() >= HEADER {
                        let req = i64::from_ne_bytes(bytes[0..8].try_into().unwrap());
                        let status = i32::from_ne_bytes(bytes[16..20].try_into().unwrap());
                        let msg = String::from_utf8_lossy(&bytes[HEADER..]).into_owned();
                        REPLIES.lock().unwrap().push((req, status, msg));
                    }
                }
            }
            true
        }

        assert_eq!(ot_init(capture, 777), OT_OK);
        let url = c"https://unresolvable.invalid/";
        for (req, timeout_ms) in [(1, 0), (2, -1)] {
            ot_connect(
                777,
                req,
                url.as_ptr(),
                std::ptr::null(),
                std::ptr::null(),
                0,
                0,
                std::ptr::null(),
                0,
                30_000,
                10_000,
                timeout_ms,
            );
        }
        let replies = REPLIES.lock().unwrap();
        assert_eq!(
            *replies,
            vec![
                (1, OT_ERROR, "connect timeout must be positive".to_string()),
                (2, OT_ERROR, "connect timeout must be positive".to_string()),
            ]
        );
    }
}
