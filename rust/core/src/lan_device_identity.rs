//! Bounded interpretation of device-declared LAN metadata.
//! The caller owns acquisition and must keep advertisements tied to their device.

use std::ffi::{c_char, CStr};

struct NamedModel {
    codes: &'static [&'static str],
    name: &'static CStr,
    kind: DeviceKind,
    manufacturers: &'static [&'static str],
}

// Source: Sony support, KDL-55W800B product page.
const UPNP_MODELS: &[NamedModel] = &[NamedModel {
    codes: &["KDL-55W800B"],
    name: c"Sony KDL-55W800B",
    kind: DeviceKind::Television,
    manufacturers: &["Sony", "Sony Corporation"],
}];

// Sources: Apple Support articles 102231, 102852 and 108052.
// These model codes are only interpreted in Apple Companion evidence.
const APPLE_MODELS: &[NamedModel] = &[
    NamedModel {
        codes: &["Mac14,13", "Mac14,14"],
        name: c"Mac Studio (2023)",
        kind: DeviceKind::Desktop,
        manufacturers: &[],
    },
    NamedModel {
        codes: &["Mac13,1", "Mac13,2"],
        name: c"Mac Studio (2022)",
        kind: DeviceKind::Desktop,
        manufacturers: &[],
    },
    NamedModel {
        codes: &["Mac14,3", "Mac14,12"],
        name: c"Mac mini (2023)",
        kind: DeviceKind::Desktop,
        manufacturers: &[],
    },
    NamedModel {
        codes: &["Macmini9,1"],
        name: c"Mac mini (M1, 2020)",
        kind: DeviceKind::Desktop,
        manufacturers: &[],
    },
    NamedModel {
        codes: &["MacBookPro18,3", "MacBookPro18,4"],
        name: c"MacBook Pro (14-inch, 2021)",
        kind: DeviceKind::Laptop,
        manufacturers: &[],
    },
];

fn exact_model<'a>(
    catalog: &'a [NamedModel],
    model: &str,
    maker: Option<&str>,
) -> Option<&'a NamedModel> {
    catalog.iter().find(|entry| {
        entry
            .codes
            .iter()
            .any(|code| model.trim().eq_ignore_ascii_case(code))
            && match maker {
                Some(maker) => entry
                    .manufacturers
                    .iter()
                    .any(|name| maker.trim().eq_ignore_ascii_case(name)),
                None => entry.manufacturers.is_empty(),
            }
    })
}

#[repr(C)]
pub struct AppleModel {
    name: *const c_char,
    kind: u32,
}

/// Interprets the model field from an Apple Companion advertisement only.
/// The returned name is static, null if unknown, and must not be freed.
///
/// # Safety
/// A non-empty buffer must be valid for model_len readable bytes for this call.
#[no_mangle]
pub unsafe extern "C" fn wifi_lens_lan_apple_companion_model(
    model: *const u8,
    model_len: usize,
) -> AppleModel {
    let unknown = AppleModel {
        name: std::ptr::null(),
        kind: DeviceKind::Unknown as u32,
    };
    if model.is_null() || model_len == 0 || model_len > 384 {
        return unknown;
    }
    let bytes = unsafe { std::slice::from_raw_parts(model, model_len) };
    let Some(entry) = std::str::from_utf8(bytes)
        .ok()
        .and_then(|model| exact_model(APPLE_MODELS, model, None))
    else {
        return unknown;
    };
    AppleModel {
        name: entry.name.as_ptr(),
        kind: entry.kind as u32,
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(u32)]
pub enum DeviceKind {
    Unknown = 0,
    Television = 1,
    NetworkGateway = 2,
    Desktop = 3,
    Laptop = 4,
}

pub fn classify(manufacturer: &str, model: &str, declares_internet_gateway: bool) -> DeviceKind {
    match (
        exact_model(UPNP_MODELS, model, Some(manufacturer)),
        declares_internet_gateway,
    ) {
        (Some(entry), false) => entry.kind,
        (None, true) => DeviceKind::NetworkGateway,
        _ => DeviceKind::Unknown,
    }
}

/// Recognize a claimed Linux kernel, not a distribution or verified OS.
pub fn claims_linux_kernel(server: &str) -> bool {
    fn version(token: &str) -> bool {
        let mut components = token.split('.');
        let valid = |part: &str| {
            !part.is_empty() && part.len() <= 5 && part.bytes().all(|b| b.is_ascii_digit())
        };
        matches!((components.next(), components.next()), (Some(a), Some(b)) if valid(a) && valid(b))
            && components.all(valid)
    }
    let mut parts = server.split_ascii_whitespace();
    let (Some(platform), Some(protocol), Some(_product)) =
        (parts.next(), parts.next(), parts.next())
    else {
        return false;
    };
    let linux = platform.strip_prefix("Linux/").is_some_and(version);
    let upnp = protocol.strip_prefix("UPnP/").is_some_and(version);
    linux && upnp
}

/// # Safety
/// A non-empty buffer must be valid for server_len readable bytes for this call.
#[no_mangle]
pub unsafe extern "C" fn wifi_lens_lan_claims_linux_kernel(
    server: *const u8,
    server_len: usize,
) -> u8 {
    if server.is_null() || server_len == 0 || server_len > 384 {
        return 0;
    }
    let bytes = unsafe { std::slice::from_raw_parts(server, server_len) };
    u8::from(std::str::from_utf8(bytes).is_ok_and(claims_linux_kernel))
}

/// # Safety
///
/// A non-empty input must point to that many readable bytes for this call.
/// The caller retains both buffers. Invalid or oversized fields yield unknown.
#[no_mangle]
pub unsafe extern "C" fn wifi_lens_lan_device_kind(
    manufacturer: *const u8,
    manufacturer_len: usize,
    model: *const u8,
    model_len: usize,
    declares_internet_gateway: u8,
) -> u32 {
    fn read(bytes: *const u8, len: usize) -> Option<String> {
        if len == 0 {
            return Some(String::new());
        }
        if bytes.is_null() || len > 384 {
            return None;
        }
        let input = unsafe { std::slice::from_raw_parts(bytes, len) };
        std::str::from_utf8(input).ok().map(str::to_owned)
    }
    let Some(manufacturer) = read(manufacturer, manufacturer_len) else {
        return DeviceKind::Unknown as u32;
    };
    let Some(model) = read(model, model_len) else {
        return DeviceKind::Unknown as u32;
    };
    if declares_internet_gateway > 1 {
        return DeviceKind::Unknown as u32;
    }
    classify(&manufacturer, &model, declares_internet_gateway == 1) as u32
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exact_model_can_identify_the_television_but_not_an_os() {
        assert_eq!(
            classify(" Sony Corporation ", "KDL-55W800B", false),
            DeviceKind::Television
        );
        assert_eq!(
            classify("Sony", "KDL-55W800B-emulator", false),
            DeviceKind::Unknown
        );
        assert_eq!(classify("Other", "KDL-55W800B", false), DeviceKind::Unknown);
    }

    #[test]
    fn apple_companion_models_cover_every_verified_alias_without_prefix_matching() {
        for (id, expected_name, expected_kind) in [
            ("Mac14,13", "Mac Studio (2023)", DeviceKind::Desktop),
            ("Mac14,14", "Mac Studio (2023)", DeviceKind::Desktop),
            ("Mac13,1", "Mac Studio (2022)", DeviceKind::Desktop),
            ("Mac13,2", "Mac Studio (2022)", DeviceKind::Desktop),
            ("Mac14,3", "Mac mini (2023)", DeviceKind::Desktop),
            ("Mac14,12", "Mac mini (2023)", DeviceKind::Desktop),
            ("Macmini9,1", "Mac mini (M1, 2020)", DeviceKind::Desktop),
            (
                "MacBookPro18,3",
                "MacBook Pro (14-inch, 2021)",
                DeviceKind::Laptop,
            ),
            (
                "MacBookPro18,4",
                "MacBook Pro (14-inch, 2021)",
                DeviceKind::Laptop,
            ),
        ] {
            let result = unsafe { wifi_lens_lan_apple_companion_model(id.as_ptr(), id.len()) };
            assert_eq!(result.kind, expected_kind as u32);
            assert_eq!(
                unsafe { CStr::from_ptr(result.name) }.to_str(),
                Ok(expected_name)
            );
            assert_eq!(classify("Apple", id, false), DeviceKind::Unknown);
        }
        for id in [
            "Mac14,15",
            "Mac14,13-proxy",
            "Desk Mac14,13",
            "",
            "Mac14, 13",
        ] {
            let result = unsafe { wifi_lens_lan_apple_companion_model(id.as_ptr(), id.len()) };
            assert!(result.name.is_null());
            assert_eq!(result.kind, DeviceKind::Unknown as u32);
        }
        let bad = [0xff];
        assert!(
            unsafe { wifi_lens_lan_apple_companion_model(bad.as_ptr(), bad.len()) }
                .name
                .is_null()
        );
    }

    #[test]
    fn only_a_declaration_can_identify_a_gateway_and_conflicts_fail_closed() {
        assert_eq!(classify("", "", true), DeviceKind::NetworkGateway);
        assert_eq!(classify("Gateway", "", false), DeviceKind::Unknown);
        assert_eq!(classify("Sony", "KDL-55W800B", true), DeviceKind::Unknown);
    }

    #[test]
    fn distinguishes_a_structured_kernel_claim_from_a_product_banner() {
        assert!(claims_linux_kernel("Linux/2.6 UPnP/1.0 Product/1.7"));
        assert!(!claims_linux_kernel("SmartShare"));
        assert!(!claims_linux_kernel("Something/1.0 UPnP/1.1 Linux/6.2"));
        assert!(!claims_linux_kernel("Linux/name UPnP/1.1 Product/1"));
    }

    #[test]
    fn ffi_accepts_empty_borrowed_fields_and_rejects_invalid_arguments() {
        let null = std::ptr::null();
        assert_eq!(unsafe { wifi_lens_lan_device_kind(null, 0, null, 0, 1) }, 2);
        assert_eq!(unsafe { wifi_lens_lan_device_kind(null, 1, null, 0, 1) }, 0);
        assert_eq!(unsafe { wifi_lens_lan_device_kind(null, 0, null, 0, 2) }, 0);
    }
}

/// A low-confidence candidate from the actual reply and observed services.
/// The caller must omit TTL unless the responding address is on-link.
/// The low nibble carries platform candidates, the high nibble device candidates.
#[no_mangle]
pub extern "C" fn wifi_lens_lan_fingerprint(reply_ttl: u8, observed: u8) -> u8 {
    let linux_claim = observed & 1 != 0;
    let media = observed & 2 != 0;
    let print = observed & 4 != 0;
    let apple = observed & 8 != 0;
    let android_tv = observed & 16 != 0;
    let xiaomi_media = observed & 32 != 0 && media;
    let android = android_tv || xiaomi_media;
    let platform = match (reply_ttl, linux_claim, apple, android) {
        (_, _, true, true) | (_, true, true, false) => 0,
        (128, _, true, _) | (128, _, _, true) => 0,
        (_, _, true, false) => 4,
        (_, _, false, true) => 5,
        (64, true, false, false) => 3,
        (64, false, false, false) => 1,
        (128, false, false, false) => 2,
        _ => 0,
    };
    let device = match (media || android_tv, print, xiaomi_media) {
        (true, false, true) => 4,  // Vendor-correlated streaming box candidate.
        (true, false, false) => 2, // Media endpoint, not proof of a TV.
        (false, true, false) => 3, // Printing endpoint; may be a print server.
        _ => 0,
    };
    (device << 4) | platform
}

#[cfg(test)]
mod fingerprint_tests {
    use super::wifi_lens_lan_fingerprint as classify;

    #[test]
    fn matches_observed_local_reply_ttl_without_using_rtt_or_inventing_a_family() {
        assert_eq!(classify(64, 0), 1);
        assert_eq!(classify(128, 0), 2);
        assert_eq!(classify(255, 0), 0);
        assert_eq!(classify(0, 0), 0);
        assert_eq!(classify(63, 0), 0);
    }

    #[test]
    fn explicit_protocols_refine_stack_candidates_but_conflicts_do_not() {
        assert_eq!(classify(64, 8), 4);
        assert_eq!(classify(0, 16), 0x25);
        assert_eq!(classify(64, 2 | 32), 0x45);
        assert_eq!(classify(64, 32), 1);
        assert_eq!(classify(64, 8 | 16) & 0xf, 0);
        assert_eq!(classify(128, 8) & 0xf, 0);
    }

    #[test]
    fn corroborates_a_linux_claim_without_turning_incompatible_evidence_into_fact() {
        assert_eq!(classify(64, 1 | 2), 0x23);
        assert_eq!(classify(128, 1), 0);
        assert_eq!(classify(64, 2 | 4), 1);
        assert_eq!(classify(0, 4), 0x30);
    }
}
