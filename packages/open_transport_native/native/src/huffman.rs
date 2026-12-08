// The code table below is transcribed from RFC 7541, Appendix B.
// Copyright (c) 2015 IETF Trust and the persons identified as the document authors. All rights reserved.
// Code Components of an RFC are licensed under the BSD License of the IETF Trust's Legal Provisions; the
// text is in THIRD-PARTY-NOTICES.md at the root of the repository.

//! HPACK Huffman coding (RFC 7541, Appendix B), which QPACK uses.
//!
//! The tables are the code and bit length of each symbol, including EOS (256). A code is aligned to
//! the most significant bit of a `u32`. The decoding tree is built once from those tables.

const EOS: i32 = 256;

const CODES: [u32; 257] = [
    0xFFC00000, 0xFFFFB000, 0xFFFFFE20, 0xFFFFFE30, 0xFFFFFE40, 0xFFFFFE50, 0xFFFFFE60, 0xFFFFFE70,
    0xFFFFFE80, 0xFFFFEA00, 0xFFFFFFF0, 0xFFFFFE90, 0xFFFFFEA0, 0xFFFFFFF4, 0xFFFFFEB0, 0xFFFFFEC0,
    0xFFFFFED0, 0xFFFFFEE0, 0xFFFFFEF0, 0xFFFFFF00, 0xFFFFFF10, 0xFFFFFF20, 0xFFFFFFF8, 0xFFFFFF30,
    0xFFFFFF40, 0xFFFFFF50, 0xFFFFFF60, 0xFFFFFF70, 0xFFFFFF80, 0xFFFFFF90, 0xFFFFFFA0, 0xFFFFFFB0,
    0x50000000, 0xFE000000, 0xFE400000, 0xFFA00000, 0xFFC80000, 0x54000000, 0xF8000000, 0xFF400000,
    0xFE800000, 0xFEC00000, 0xF9000000, 0xFF600000, 0xFA000000, 0x58000000, 0x5C000000, 0x60000000,
    0x00000000, 0x08000000, 0x10000000, 0x64000000, 0x68000000, 0x6C000000, 0x70000000, 0x74000000,
    0x78000000, 0x7C000000, 0xB8000000, 0xFB000000, 0xFFF80000, 0x80000000, 0xFFB00000, 0xFF000000,
    0xFFD00000, 0x84000000, 0xBA000000, 0xBC000000, 0xBE000000, 0xC0000000, 0xC2000000, 0xC4000000,
    0xC6000000, 0xC8000000, 0xCA000000, 0xCC000000, 0xCE000000, 0xD0000000, 0xD2000000, 0xD4000000,
    0xD6000000, 0xD8000000, 0xDA000000, 0xDC000000, 0xDE000000, 0xE0000000, 0xE2000000, 0xE4000000,
    0xFC000000, 0xE6000000, 0xFD000000, 0xFFD80000, 0xFFFE0000, 0xFFE00000, 0xFFF00000, 0x88000000,
    0xFFFA0000, 0x18000000, 0x8C000000, 0x20000000, 0x90000000, 0x28000000, 0x94000000, 0x98000000,
    0x9C000000, 0x30000000, 0xE8000000, 0xEA000000, 0xA0000000, 0xA4000000, 0xA8000000, 0x38000000,
    0xAC000000, 0xEC000000, 0xB0000000, 0x40000000, 0x48000000, 0xB4000000, 0xEE000000, 0xF0000000,
    0xF2000000, 0xF4000000, 0xF6000000, 0xFFFC0000, 0xFF800000, 0xFFF40000, 0xFFE80000, 0xFFFFFFC0,
    0xFFFE6000, 0xFFFF4800, 0xFFFE7000, 0xFFFE8000, 0xFFFF4C00, 0xFFFF5000, 0xFFFF5400, 0xFFFFB200,
    0xFFFF5800, 0xFFFFB400, 0xFFFFB600, 0xFFFFB800, 0xFFFFBA00, 0xFFFFBC00, 0xFFFFEB00, 0xFFFFBE00,
    0xFFFFEC00, 0xFFFFED00, 0xFFFF5C00, 0xFFFFC000, 0xFFFFEE00, 0xFFFFC200, 0xFFFFC400, 0xFFFFC600,
    0xFFFFC800, 0xFFFEE000, 0xFFFF6000, 0xFFFFCA00, 0xFFFF6400, 0xFFFFCC00, 0xFFFFCE00, 0xFFFFEF00,
    0xFFFF6800, 0xFFFEE800, 0xFFFE9000, 0xFFFF6C00, 0xFFFF7000, 0xFFFFD000, 0xFFFFD200, 0xFFFEF000,
    0xFFFFD400, 0xFFFF7400, 0xFFFF7800, 0xFFFFF000, 0xFFFEF800, 0xFFFF7C00, 0xFFFFD600, 0xFFFFD800,
    0xFFFF0000, 0xFFFF0800, 0xFFFF8000, 0xFFFF1000, 0xFFFFDA00, 0xFFFF8400, 0xFFFFDC00, 0xFFFFDE00,
    0xFFFEA000, 0xFFFF8800, 0xFFFF8C00, 0xFFFF9000, 0xFFFFE000, 0xFFFF9400, 0xFFFF9800, 0xFFFFE200,
    0xFFFFF800, 0xFFFFF840, 0xFFFEB000, 0xFFFE2000, 0xFFFF9C00, 0xFFFFE400, 0xFFFFA000, 0xFFFFF600,
    0xFFFFF880, 0xFFFFF8C0, 0xFFFFF900, 0xFFFFFBC0, 0xFFFFFBE0, 0xFFFFF940, 0xFFFFF100, 0xFFFFF680,
    0xFFFE4000, 0xFFFF1800, 0xFFFFF980, 0xFFFFFC00, 0xFFFFFC20, 0xFFFFF9C0, 0xFFFFFC40, 0xFFFFF200,
    0xFFFF2000, 0xFFFF2800, 0xFFFFFA00, 0xFFFFFA40, 0xFFFFFFD0, 0xFFFFFC60, 0xFFFFFC80, 0xFFFFFCA0,
    0xFFFEC000, 0xFFFFF300, 0xFFFED000, 0xFFFF3000, 0xFFFFA400, 0xFFFF3800, 0xFFFF4000, 0xFFFFE600,
    0xFFFFA800, 0xFFFFAC00, 0xFFFFF700, 0xFFFFF780, 0xFFFFF400, 0xFFFFF500, 0xFFFFFA80, 0xFFFFE800,
    0xFFFFFAC0, 0xFFFFFCC0, 0xFFFFFB00, 0xFFFFFB40, 0xFFFFFCE0, 0xFFFFFD00, 0xFFFFFD20, 0xFFFFFD40,
    0xFFFFFD60, 0xFFFFFFE0, 0xFFFFFD80, 0xFFFFFDA0, 0xFFFFFDC0, 0xFFFFFDE0, 0xFFFFFE00, 0xFFFFFB80,
    0xFFFFFFFC,
];

const BIT_LENGTHS: [u8; 257] = [
    13, 23, 28, 28, 28, 28, 28, 28, 28, 24, 30, 28, 28, 30, 28, 28, 28, 28, 28, 28, 28, 28, 30, 28,
    28, 28, 28, 28, 28, 28, 28, 28, 6, 10, 10, 12, 13, 6, 8, 11, 10, 10, 8, 11, 8, 6, 6, 6, 5, 5,
    5, 6, 6, 6, 6, 6, 6, 6, 7, 8, 15, 6, 12, 10, 13, 6, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7,
    7, 7, 7, 7, 7, 7, 7, 7, 8, 7, 8, 13, 19, 13, 14, 6, 15, 5, 6, 5, 6, 5, 6, 6, 6, 5, 7, 7, 6, 6,
    6, 5, 6, 7, 6, 5, 5, 6, 7, 7, 7, 7, 7, 15, 11, 14, 13, 28, 20, 22, 20, 20, 22, 22, 22, 23, 22,
    23, 23, 23, 23, 23, 24, 23, 24, 24, 22, 23, 24, 23, 23, 23, 23, 21, 22, 23, 22, 23, 23, 24, 22,
    21, 20, 22, 22, 23, 23, 21, 23, 22, 22, 24, 21, 22, 23, 23, 21, 21, 22, 21, 23, 22, 23, 23, 20,
    22, 22, 22, 23, 22, 22, 23, 26, 26, 20, 19, 22, 23, 22, 25, 26, 26, 26, 27, 27, 26, 24, 25, 19,
    21, 26, 27, 27, 26, 27, 24, 21, 21, 26, 26, 28, 27, 27, 27, 20, 24, 20, 21, 22, 21, 21, 23, 22,
    22, 25, 25, 24, 24, 26, 23, 26, 27, 26, 26, 27, 27, 27, 27, 27, 28, 27, 27, 27, 27, 27, 26, 30,
];

/// Decodes one Huffman string. Padding must be a prefix of EOS shorter than 8 bits.
pub fn decode(encoded: &[u8]) -> Result<Vec<u8>, String> {
    let tree = tree();
    let mut out = Vec::with_capacity(encoded.len());
    let mut node = 0usize;
    let mut depth = 0u32;
    let mut padding_is_ones = true;
    for byte in encoded {
        for shift in (0..8).rev() {
            let bit = (byte >> shift) & 1;
            let child = tree[(2 * node) + bit as usize];
            if child == 0 {
                return Err("invalid Huffman code".into());
            }
            if child < 0 {
                let symbol = !child;
                if symbol == EOS {
                    return Err("Huffman string contains EOS".into());
                }
                out.push(symbol as u8);
                node = 0;
                depth = 0;
                padding_is_ones = true;
            } else {
                node = child as usize;
                depth += 1;
                padding_is_ones &= bit == 1;
            }
        }
    }
    if depth > 7 || !padding_is_ones {
        return Err("invalid Huffman padding".into());
    }
    Ok(out)
}

/// Encodes one string. Used by tests and by nothing on the request path (requests are raw strings).
#[cfg(test)]
pub fn encode(value: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    let mut acc: u64 = 0;
    let mut bits = 0u32;
    for &b in value {
        let len = BIT_LENGTHS[b as usize] as u32;
        acc = (acc << len) | (CODES[b as usize] as u64 >> (32 - len));
        bits += len;
        while bits >= 8 {
            bits -= 8;
            out.push((acc >> bits) as u8);
        }
    }
    if bits > 0 {
        out.push(((acc << (8 - bits)) as u8) | (0xFFu8 >> bits));
    }
    out
}

fn tree() -> &'static [i32] {
    use std::sync::OnceLock;
    static TREE: OnceLock<Vec<i32>> = OnceLock::new();
    TREE.get_or_init(|| {
        let mut tree = vec![0i32; 2];
        let mut node_count = 1i32;
        for symbol in 0..=256 {
            let code = CODES[symbol];
            let length = BIT_LENGTHS[symbol] as u32;
            let mut node = 0i32;
            for i in 0..length {
                let bit = ((code >> (31 - i)) & 1) as usize;
                let slot = (2 * node as usize) + bit;
                if slot >= tree.len() {
                    tree.resize(slot + 1, 0);
                }
                if i + 1 == length {
                    // `~symbol` in two's complement: a leaf. 0 is an empty internal slot.
                    tree[slot] = !(symbol as i32);
                } else if tree[slot] == 0 {
                    tree[slot] = node_count;
                    node_count += 1;
                    node = node_count - 1;
                } else {
                    node = tree[slot];
                }
            }
        }
        tree
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trips_a_protocol_token() {
        let token = br#""opentransport.1.msgpack""#;
        assert_eq!(decode(&encode(token)).unwrap(), token);
    }
}
