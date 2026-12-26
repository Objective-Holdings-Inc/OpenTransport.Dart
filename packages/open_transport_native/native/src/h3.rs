//! The minimal HTTP/3 (RFC 9114), QPACK (RFC 9204) and WebTransport over HTTP/3 wire pieces a
//! client needs: variable-length integers, frames, a static-table-only QPACK encoder for the
//! extended CONNECT and a decoder for the response status.

use std::collections::HashMap;

use tokio::io::AsyncReadExt;

use crate::huffman;

pub const CONTROL_STREAM: u64 = 0x00;
pub const QPACK_ENCODER_STREAM: u64 = 0x02;
pub const QPACK_DECODER_STREAM: u64 = 0x03;
pub const WT_BIDI_SIGNAL: u64 = 0x41;

pub const DATA_FRAME: u64 = 0x00;
pub const HEADERS_FRAME: u64 = 0x01;
pub const SETTINGS_FRAME: u64 = 0x04;

/// CLOSE_WEBTRANSPORT_SESSION (draft-ietf-webtrans-http3).
pub const CAPSULE_CLOSE: u64 = 0x2843;

/// The reason of a CLOSE capsule is at most this many UTF-8 bytes.
pub const MAX_CLOSE_REASON: usize = 1024;

/// First HTTP/3 code of a WebTransport application error (draft section 4.4).
pub const WT_APP_FIRST: u64 = 0x52E4A40FA8DB;
/// Last HTTP/3 code of that range.
pub const WT_APP_LAST: u64 = 0x52E5AC983162;

const SETTINGS_QPACK_MAX_TABLE_CAPACITY: u64 = 0x01;
const SETTINGS_QPACK_BLOCKED_STREAMS: u64 = 0x07;
const SETTINGS_ENABLE_CONNECT_PROTOCOL: u64 = 0x08;
/// RFC 9297.
const SETTINGS_H3_DATAGRAM: u64 = 0x33;
/// draft-ietf-masque-h3-datagram; Kestrel (.NET 11) only recognizes this one.
const SETTINGS_H3_DATAGRAM_DRAFT04: u64 = 0xffd277;
/// draft-ietf-webtrans-http3-02.
pub const SETTINGS_ENABLE_WEBTRANSPORT_DRAFT02: u64 = 0x2b603742;

pub const H3_NO_ERROR: u32 = 0x100;
/// HTTP/3 `H3_SETTINGS_ERROR` (RFC 9114 Section 8.1): `0x109` (265).
pub const H3_SETTINGS_ERROR: u64 = 0x109;

const MAX_FRAME: u64 = 64 * 1024;

pub fn put_varint(out: &mut Vec<u8>, value: u64) {
    match value {
        0..=63 => out.push(value as u8),
        64..=16_383 => out.extend_from_slice(&((value as u16) | 0x4000).to_be_bytes()),
        16_384..=1_073_741_823 => {
            out.extend_from_slice(&((value as u32) | 0x8000_0000).to_be_bytes())
        }
        _ => out.extend_from_slice(&(value | 0xC000_0000_0000_0000).to_be_bytes()),
    }
}

/// Reads one varint, or `None` at a clean end of stream.
pub async fn read_varint<R: AsyncReadExt + Unpin>(reader: &mut R) -> std::io::Result<Option<u64>> {
    let mut first = [0u8; 1];
    if reader.read(&mut first).await? == 0 {
        return Ok(None);
    }
    let length = 1usize << (first[0] >> 6);
    let mut value = (first[0] & 0x3F) as u64;
    if length > 1 {
        let mut rest = [0u8; 7];
        reader.read_exact(&mut rest[..length - 1]).await?;
        for byte in &rest[..length - 1] {
            value = (value << 8) | *byte as u64;
        }
    }
    Ok(Some(value))
}

fn take_varint(source: &mut &[u8]) -> Result<u64, String> {
    let first = *source.first().ok_or("truncated HTTP/3 varint")?;
    let length = 1usize << (first >> 6);
    if source.len() < length {
        return Err("truncated HTTP/3 varint".into());
    }
    let mut value = (first & 0x3F) as u64;
    for byte in &source[1..length] {
        value = (value << 8) | *byte as u64;
    }
    *source = &source[length..];
    Ok(value)
}

fn frame(frame_type: u64, payload: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(payload.len() + 16);
    put_varint(&mut out, frame_type);
    put_varint(&mut out, payload.len() as u64);
    out.extend_from_slice(payload);
    out
}

/// Error from reading one HTTP/3 frame.
#[derive(Debug)]
pub enum ReadFrameError {
    /// Underlying stream I/O error (preserves `quinn::ReadError` inside `std::io::Error`).
    Io(std::io::Error),
    /// Malformed or oversized HTTP/3 frame header.
    Protocol(String),
}

impl std::fmt::Display for ReadFrameError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Io(error) => error.fmt(f),
            Self::Protocol(message) => f.write_str(message),
        }
    }
}

impl std::error::Error for ReadFrameError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Self::Io(error) => error.source(),
            Self::Protocol(_) => None,
        }
    }
}

/// Reads one frame, or `None` at a clean end of stream.
pub async fn read_frame<R: AsyncReadExt + Unpin>(
    reader: &mut R,
) -> Result<Option<(u64, Vec<u8>)>, ReadFrameError> {
    let Some(frame_type) = read_varint(reader).await.map_err(ReadFrameError::Io)? else {
        return Ok(None);
    };
    let length = read_varint(reader)
        .await
        .map_err(ReadFrameError::Io)?
        .ok_or_else(|| ReadFrameError::Protocol("HTTP/3 frame is missing its length".into()))?;
    if length > MAX_FRAME {
        return Err(ReadFrameError::Protocol(format!(
            "HTTP/3 frame of type {frame_type} is {length} bytes"
        )));
    }
    let mut payload = vec![0u8; length as usize];
    reader
        .read_exact(&mut payload)
        .await
        .map_err(ReadFrameError::Io)?;
    Ok(Some((frame_type, payload)))
}

/// Control stream preamble + SETTINGS. Both H3_DATAGRAM codepoints are sent, as browsers do.
pub fn client_control_stream() -> Vec<u8> {
    let mut settings = Vec::new();
    for (id, value) in [
        (SETTINGS_QPACK_MAX_TABLE_CAPACITY, 0),
        (SETTINGS_QPACK_BLOCKED_STREAMS, 0),
        (SETTINGS_ENABLE_CONNECT_PROTOCOL, 1),
        (SETTINGS_H3_DATAGRAM, 1),
        (SETTINGS_H3_DATAGRAM_DRAFT04, 1),
        (SETTINGS_ENABLE_WEBTRANSPORT_DRAFT02, 1),
    ] {
        put_varint(&mut settings, id);
        put_varint(&mut settings, value);
    }
    let mut out = Vec::new();
    put_varint(&mut out, CONTROL_STREAM);
    out.extend(frame(SETTINGS_FRAME, &settings));
    out
}

pub fn parse_settings(mut payload: &[u8]) -> Result<HashMap<u64, u64>, String> {
    let mut settings = HashMap::new();
    while !payload.is_empty() {
        let id = take_varint(&mut payload)?;
        let value = take_varint(&mut payload)?;
        settings.insert(id, value);
    }
    Ok(settings)
}

// RFC 9204 Appendix A.
const QPACK_AUTHORITY: usize = 0;
const QPACK_PATH: usize = 1;
const QPACK_METHOD_CONNECT: usize = 15;
const QPACK_SCHEME_HTTPS: usize = 23;

fn status_for_static_index(index: usize) -> Option<u16> {
    Some(match index {
        24 => 103,
        25 => 200,
        26 => 304,
        27 => 404,
        28 => 503,
        63 => 100,
        64 => 204,
        65 => 206,
        66 => 302,
        67 => 400,
        68 => 403,
        69 => 421,
        70 => 425,
        71 => 500,
        _ => return None,
    })
}

fn put_prefixed(out: &mut Vec<u8>, prefix: u8, bits: u32, mut value: usize) {
    let max = (1usize << bits) - 1;
    if value < max {
        out.push(prefix | value as u8);
        return;
    }
    out.push(prefix | max as u8);
    value -= max;
    while value >= 0x80 {
        out.push((value & 0x7F) as u8 | 0x80);
        value >>= 7;
    }
    out.push(value as u8);
}

fn put_string(out: &mut Vec<u8>, prefix: u8, bits: u32, value: &str) {
    put_prefixed(out, prefix, bits, value.len());
    out.extend_from_slice(value.as_bytes());
}

/// Extended CONNECT (RFC 9220) as a HEADERS frame. Static table only, no Huffman.
pub fn connect_request(authority: &str, path: &str, headers: &[(String, String)]) -> Vec<u8> {
    let mut fields = vec![0x00, 0x00];
    put_prefixed(&mut fields, 0xC0, 6, QPACK_METHOD_CONNECT);
    put_prefixed(&mut fields, 0xC0, 6, QPACK_SCHEME_HTTPS);
    put_prefixed(&mut fields, 0x50, 4, QPACK_AUTHORITY);
    put_string(&mut fields, 0x00, 7, authority);
    put_prefixed(&mut fields, 0x50, 4, QPACK_PATH);
    put_string(&mut fields, 0x00, 7, path);
    let mut literal = |name: &str, value: &str| {
        put_string(&mut fields, 0x20, 3, name);
        put_string(&mut fields, 0x00, 7, value);
    };
    literal(":protocol", "webtransport");
    literal("sec-webtransport-http3-draft02", "1");
    for (name, value) in headers {
        literal(&name.to_ascii_lowercase(), value);
    }
    frame(HEADERS_FRAME, &fields)
}

struct Reader<'a>(&'a [u8]);

impl<'a> Reader<'a> {
    fn prefixed(&mut self, bits: u32) -> Result<usize, String> {
        let max = (1usize << bits) - 1;
        let first = *self.0.first().ok_or("truncated QPACK integer")?;
        self.0 = &self.0[1..];
        let mut value = first as usize & max;
        if value < max {
            return Ok(value);
        }
        let mut shift = 0;
        loop {
            let next = *self.0.first().ok_or("truncated QPACK integer")?;
            self.0 = &self.0[1..];
            value += ((next & 0x7F) as usize) << shift;
            if next & 0x80 == 0 {
                return Ok(value);
            }
            shift += 7;
            if shift > 28 {
                return Err("QPACK integer is too large".into());
            }
        }
    }

    /// Decodes one QPACK string. Huffman-coded values are decoded (RFC 7541).
    fn string(&mut self, bits: u32) -> Result<Vec<u8>, String> {
        let huffman = self.0.first().is_some_and(|b| b & (1 << bits) != 0);
        let length = self.prefixed(bits)?;
        if length > self.0.len() {
            return Err("QPACK string literal is truncated".into());
        }
        let (value, rest) = self.0.split_at(length);
        self.0 = rest;
        if huffman {
            huffman::decode(value)
        } else {
            Ok(value.to_vec())
        }
    }
}

fn parse_status(value: &[u8]) -> Result<u16, String> {
    std::str::from_utf8(value)
        .ok()
        .and_then(|v| v.parse::<u16>().ok())
        .ok_or_else(|| "HTTP/3 response has an invalid :status".into())
}

fn utf8_field(bytes: &[u8]) -> Result<String, String> {
    std::str::from_utf8(bytes)
        .map(str::to_string)
        .map_err(|_| "QPACK field is not UTF-8".into())
}

/// A response field section: `:status` and the other fields. The dynamic table is disabled.
pub struct ResponseHeaders {
    pub status: u16,
    pub fields: Vec<(String, String)>,
}

/// Decodes a response field section.
pub fn decode_response(section: &[u8]) -> Result<ResponseHeaders, String> {
    let mut reader = Reader(section);
    if reader.prefixed(8)? != 0 {
        return Err("QPACK response references the dynamic table".into());
    }
    reader.prefixed(7)?;
    let mut status = None;
    let mut fields = Vec::new();
    while let Some(&first) = reader.0.first() {
        if first & 0x80 != 0 {
            let is_static = first & 0x40 != 0;
            let index = reader.prefixed(6)?;
            if !is_static {
                return Err("QPACK response references the dynamic table".into());
            }
            if let Some(code) = status_for_static_index(index) {
                if status.is_some() {
                    return Err("HTTP/3 response has more than one :status".into());
                }
                status = Some(code);
                fields.push((":status".to_string(), code.to_string()));
            }
        } else if first & 0x40 != 0 {
            let is_static = first & 0x10 != 0;
            let index = reader.prefixed(4)?;
            let value = reader.string(7)?;
            if !is_static {
                return Err("QPACK response references the dynamic table".into());
            }
            if status_for_static_index(index).is_some() {
                let code = parse_status(&value)?;
                if status.is_some() {
                    return Err("HTTP/3 response has more than one :status".into());
                }
                status = Some(code);
                fields.push((":status".to_string(), utf8_field(&value)?));
            }
        } else if first & 0x20 != 0 {
            let name = utf8_field(&reader.string(3)?)?;
            let value = utf8_field(&reader.string(7)?)?;
            if name == ":status" {
                let code = parse_status(value.as_bytes())?;
                if status.is_some() {
                    return Err("HTTP/3 response has more than one :status".into());
                }
                status = Some(code);
            }
            fields.push((name, value));
        } else {
            return Err("QPACK response uses post-base references".into());
        }
    }
    let status = status.ok_or("HTTP/3 response has no :status")?;
    Ok(ResponseHeaders { status, fields })
}

/// The :status of a response field section.
#[cfg(test)]
pub fn response_status(section: &[u8]) -> Result<u16, String> {
    Ok(decode_response(section)?.status)
}

/// Maps a WebTransport application error into the HTTP/3 range (draft section 4.4).
pub fn webtransport_application_code(code: u32) -> u64 {
    let code = u64::from(code);
    WT_APP_FIRST + code + (code / 0x1E)
}

/// The application error a mapped HTTP/3 code carries, or `None` outside the range or on a reserved code.
pub fn application_code_from_http3(http3: u64) -> Option<u32> {
    if !(WT_APP_FIRST..=WT_APP_LAST).contains(&http3) {
        return None;
    }
    // A reserved code (0x1f * N + 0x21) is not a valid mapping.
    if http3 >= 0x21 && (http3 - 0x21).is_multiple_of(0x1F) {
        return None;
    }
    let shifted = http3 - WT_APP_FIRST;
    Some((shifted - (shifted / 0x1F)) as u32)
}

fn capsule(capsule_type: u64, value: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(value.len() + 16);
    put_varint(&mut out, capsule_type);
    put_varint(&mut out, value.len() as u64);
    out.extend_from_slice(value);
    out
}

/// An HTTP/3 DATA frame carrying one CLOSE_WEBTRANSPORT_SESSION capsule.
pub fn encode_close_frame(code: u32, reason: &[u8]) -> Result<Vec<u8>, String> {
    if reason.len() > MAX_CLOSE_REASON {
        return Err("close reason is longer than 1024 bytes".into());
    }
    if std::str::from_utf8(reason).is_err() {
        return Err("close reason is not UTF-8".into());
    }
    let mut value = Vec::with_capacity(4 + reason.len());
    value.extend_from_slice(&code.to_be_bytes());
    value.extend_from_slice(reason);
    Ok(frame(DATA_FRAME, &capsule(CAPSULE_CLOSE, &value)))
}

/// Pulls complete capsules out of `buffer`. Returns the first CLOSE capsule.
///
/// An unknown capsule is skipped. A CLOSE capsule is the last capsule: bytes after it are an error.
/// `buffer` keeps an incomplete tail. The buffer is refused once it would pass 2048 bytes, so a
/// capsule larger than that is not stored.
pub fn push_capsule_bytes(
    buffer: &mut Vec<u8>,
    chunk: &[u8],
) -> Result<Option<(u32, Vec<u8>)>, String> {
    if buffer.len().saturating_add(chunk.len()) > 2048 {
        return Err("CONNECT capsule is too large".into());
    }
    buffer.extend_from_slice(chunk);
    let mut close = None;
    let mut position = 0;
    while position < buffer.len() {
        let mut rest = &buffer[position..];
        let start = rest.len();
        let Ok(capsule_type) = take_varint(&mut rest) else {
            break;
        };
        let Ok(length) = take_varint(&mut rest) else {
            break;
        };
        let header = start - rest.len();
        if length > 2048 {
            return Err("CONNECT capsule is too large".into());
        }
        if rest.len() < length as usize {
            break;
        }
        let value = &rest[..length as usize];
        position += header + length as usize;
        if close.is_some() {
            return Err("data follows the CLOSE_WEBTRANSPORT_SESSION capsule".into());
        }
        if capsule_type == CAPSULE_CLOSE {
            if value.len() < 4 || value.len() > 4 + MAX_CLOSE_REASON {
                return Err("invalid CLOSE_WEBTRANSPORT_SESSION capsule".into());
            }
            if std::str::from_utf8(&value[4..]).is_err() {
                return Err("close reason is not UTF-8".into());
            }
            let mut code_bytes = [0u8; 4];
            code_bytes.copy_from_slice(&value[..4]);
            close = Some((u32::from_be_bytes(code_bytes), value[4..].to_vec()));
        }
    }
    if close.is_some() && position < buffer.len() {
        return Err("data follows the CLOSE_WEBTRANSPORT_SESSION capsule".into());
    }
    buffer.drain(..position);
    Ok(close)
}

/// The protocols a `wt-available-protocols` list offers. Parameters are refused.
pub fn structured_field_strings(input: &str) -> Result<Vec<String>, String> {
    let mut rest = input.trim_start_matches([' ', '\t']);
    if rest.is_empty() {
        return Ok(Vec::new());
    }
    let mut items = Vec::new();
    loop {
        let (item, used) = structured_field_string(rest)?;
        items.push(item);
        rest = rest[used..].trim_start_matches([' ', '\t']);
        if rest.starts_with(';') {
            return Err("structured field parameters are refused".into());
        }
        if rest.is_empty() {
            return Ok(items);
        }
        if !rest.starts_with(',') {
            return Err("structured field list is not comma-separated".into());
        }
        rest = rest[1..].trim_start_matches([' ', '\t']);
        if rest.is_empty() {
            return Err("structured field list has a trailing comma".into());
        }
    }
}

fn structured_field_string(input: &str) -> Result<(String, usize), String> {
    let bytes = input.as_bytes();
    if bytes.first() != Some(&b'"') {
        return Err("structured field is not a string".into());
    }
    let mut out = String::new();
    let mut index = 1;
    while index < bytes.len() {
        match bytes[index] {
            b'"' => return Ok((out, index + 1)),
            b'\\' => {
                index += 1;
                let Some(&escaped) = bytes.get(index) else {
                    return Err("structured field escape is truncated".into());
                };
                if escaped != b'"' && escaped != b'\\' {
                    return Err("structured field escape is invalid".into());
                }
                out.push(escaped as char);
            }
            byte if (0x20..=0x7E).contains(&byte) => out.push(byte as char),
            _ => return Err("structured field is not printable ASCII".into()),
        }
        index += 1;
    }
    Err("structured field string is unterminated".into())
}

/// Checks `wt-protocol` against the protocols the request offered.
///
/// No offer and no answer is success. An answer that was not offered, a second answer, or an offer
/// with no answer is refused.
pub fn negotiated_protocol(
    request: &[(String, String)],
    response: &[(String, String)],
) -> Result<(), String> {
    let mut offered = Vec::new();
    for (name, value) in request {
        if name.eq_ignore_ascii_case("wt-available-protocols") {
            offered.extend(structured_field_strings(value)?);
        }
    }
    let mut selected = None;
    for (name, value) in response {
        if !name.eq_ignore_ascii_case("wt-protocol") {
            continue;
        }
        if selected.is_some() {
            return Err("the response has more than one wt-protocol field".into());
        }
        let mut items = structured_field_strings(value)?;
        let item = items.pop().ok_or("wt-protocol is empty")?;
        if !items.is_empty() {
            return Err("wt-protocol is not one string".into());
        }
        // `structured_field_strings` accepts a list. One item is the only legal item form.
        selected = Some(item);
    }
    match selected {
        None if offered.is_empty() => Ok(()),
        None => Err("the response has no wt-protocol".into()),
        Some(token) if offered.iter().any(|offered| offered == &token) => Ok(()),
        Some(_) => Err("the server picked a protocol the client did not offer".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn varint_boundaries_round_trip() {
        for value in [0u64, 63, 64, 16_383, 16_384, 1_073_741_823, 1_073_741_824] {
            let mut out = Vec::new();
            put_varint(&mut out, value);
            let mut slice = out.as_slice();
            assert_eq!(take_varint(&mut slice).unwrap(), value);
            assert!(slice.is_empty());
        }
    }

    #[test]
    fn settings_carry_both_datagram_codepoints() {
        let control = client_control_stream();
        let mut slice = &control[..];
        assert_eq!(take_varint(&mut slice).unwrap(), CONTROL_STREAM);
        assert_eq!(take_varint(&mut slice).unwrap(), SETTINGS_FRAME);
        let length = take_varint(&mut slice).unwrap() as usize;
        let settings = parse_settings(&slice[..length]).unwrap();
        assert_eq!(settings[&SETTINGS_H3_DATAGRAM], 1);
        assert_eq!(settings[&SETTINGS_H3_DATAGRAM_DRAFT04], 1);
        assert_eq!(settings[&SETTINGS_ENABLE_CONNECT_PROTOCOL], 1);
        assert_eq!(settings[&SETTINGS_ENABLE_WEBTRANSPORT_DRAFT02], 1);
    }

    #[test]
    fn decodes_indexed_and_literal_status() {
        assert_eq!(response_status(&[0x00, 0x00, 0xC0 | 25]).unwrap(), 200);
        // Literal with static name ref :status (index 24), value "401".
        assert_eq!(
            response_status(&[0x00, 0x00, 0x5F, 0x09, 0x03, b'4', b'0', b'1']).unwrap(),
            401
        );
        assert!(response_status(&[0x00, 0x00, 0x80 | 1]).is_err());
    }

    #[test]
    fn application_codes_round_trip() {
        for code in [0u32, 6, 30, 31, 60] {
            let mapped = webtransport_application_code(code);
            assert_eq!(application_code_from_http3(mapped), Some(code));
        }
        assert!(application_code_from_http3(0x100).is_none());
        let mut reserved = WT_APP_FIRST;
        while !(reserved - 0x21).is_multiple_of(0x1F) {
            reserved += 1;
        }
        assert!(application_code_from_http3(reserved).is_none());
    }

    #[test]
    fn close_capsule_round_trips() {
        let frame = encode_close_frame(0, b"done").unwrap();
        let mut slice = frame.as_slice();
        assert_eq!(take_varint(&mut slice).unwrap(), DATA_FRAME);
        let length = take_varint(&mut slice).unwrap() as usize;
        let mut buffer = Vec::new();
        let close = push_capsule_bytes(&mut buffer, &slice[..length]).unwrap();
        assert_eq!(close, Some((0, b"done".to_vec())));
        assert!(buffer.is_empty());
        assert!(encode_close_frame(0, &vec![0xFF; 1025]).is_err());
    }

    #[test]
    fn protocol_must_be_one_that_was_offered() {
        let request = vec![(
            "wt-available-protocols".to_string(),
            "\"opentransport.1.msgpack\"".to_string(),
        )];
        let ok = vec![(
            "wt-protocol".to_string(),
            "\"opentransport.1.msgpack\"".to_string(),
        )];
        assert!(negotiated_protocol(&request, &ok).is_ok());
        let missing = vec![(":status".to_string(), "200".to_string())];
        assert!(negotiated_protocol(&request, &missing).is_err());
        let other = vec![("wt-protocol".to_string(), "\"other\"".to_string())];
        assert!(negotiated_protocol(&request, &other).is_err());
        assert!(negotiated_protocol(&[], &[]).is_ok());
    }

    #[test]
    fn literal_protocol_header_is_decoded() {
        let mut full = vec![0x00, 0x00, 0xC0 | 25];
        put_string(&mut full, 0x20, 3, "wt-protocol");
        put_string(&mut full, 0x00, 7, "\"ab\"");
        let response = decode_response(&full).unwrap();
        assert_eq!(response.status, 200);
        assert!(response
            .fields
            .iter()
            .any(|(name, value)| name == "wt-protocol" && value == "\"ab\""));
    }
}
