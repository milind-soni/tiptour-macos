mod speech;
use cua_driver_core::security_prompt::PromptInput;
use platform_macos::{input, security_prompt};
use std::ffi::{c_char, CStr};
use std::panic::catch_unwind;

const REFUSE_PROMPTS: PromptInput = PromptInput::Refuse;

#[no_mangle]
pub extern "C" fn tiptour_check_target(pid: i32) -> bool {
    catch_unwind(|| pid > 0 && security_prompt::refuse_pid(REFUSE_PROMPTS, pid).is_ok())
        .unwrap_or(false)
}

#[no_mangle]
pub extern "C" fn tiptour_click(
    pid: i32,
    horizontal: f64,
    vertical: f64,
    count: i32,
    right: bool,
) -> bool {
    catch_unwind(|| {
        if !tiptour_check_target(pid)
            || !horizontal.is_finite()
            || !vertical.is_finite()
            || !(1..=2).contains(&count)
        {
            return false;
        }
        input::mouse::click_at_xy_desktop(
            REFUSE_PROMPTS,
            horizontal,
            vertical,
            count as usize,
            if right { "right" } else { "left" },
        )
        .is_ok()
    })
    .unwrap_or(false)
}

/// # Safety
/// Swift passes a non-null NUL-terminated UTF-8 string for the duration of the call.
#[no_mangle]
pub unsafe extern "C" fn tiptour_key(pid: i32, key: *const c_char, modifiers: u8) -> bool {
    catch_unwind(|| {
        if !tiptour_check_target(pid) || key.is_null() || modifiers > 31 {
            return false;
        }
        let Ok(key) = CStr::from_ptr(key).to_str() else {
            return false;
        };
        let names = ["cmd", "shift", "option", "ctrl", "fn"];
        let pressed: Vec<_> = names
            .iter()
            .enumerate()
            .filter(|(index, _)| modifiers & (1 << index) != 0)
            .map(|(_, name)| *name)
            .collect();
        if pressed.contains(&"cmd") {
            // AppKit routes menu equivalents through sendEvent. Keep the event PID-scoped.
            input::keyboard::press_key_no_auth(pid, key, &pressed).is_ok()
        } else {
            input::keyboard::press_key(pid, key, &pressed).is_ok()
        }
    })
    .unwrap_or(false)
}

use platform_macos::browser::CdpClient;
use std::ffi::CString;
use std::ptr::null_mut;
use std::time::Duration;

fn owned_string(value: Option<String>) -> *mut c_char {
    value
        .and_then(|text| CString::new(text).ok())
        .map(CString::into_raw)
        .unwrap_or(null_mut())
}

#[no_mangle]
pub extern "C" fn tiptour_windows() -> *mut c_char {
    catch_unwind(|| {
        owned_string(serde_json::to_string(&platform_macos::windows::visible_windows()).ok())
    })
    .unwrap_or(null_mut())
}

/// # Safety
/// The DOM matching expression is a borrowed NUL-terminated string.
#[no_mangle]
pub unsafe extern "C" fn tiptour_match_dom(expression: *const c_char) -> *mut c_char {
    catch_unwind(|| {
        if expression.is_null() {
            return null_mut();
        }
        let Ok(script) = CStr::from_ptr(expression).to_str() else {
            return null_mut();
        };
        let Ok(runtime) = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
        else {
            return null_mut();
        };
        owned_string(runtime.block_on(async {
            tokio::time::timeout(Duration::from_secs(3), async {
                let port = CdpClient::find_page_target(&[9222, 9223, 9224, 9225, 9230]).await?;
                CdpClient::evaluate(script, port).await.ok()
            })
            .await
            .ok()
            .flatten()
        }))
    })
    .unwrap_or(null_mut())
}

/// # Safety
/// The pointer must have been returned by owned_string and may be released only once.
#[no_mangle]
pub unsafe extern "C" fn tiptour_free(value: *mut c_char) {
    if !value.is_null() {
        drop(CString::from_raw(value));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refuses_invalid_input_before_posting_events() {
        assert!(!tiptour_check_target(0));
        assert!(!tiptour_click(-1, 0.0, 0.0, 1, false));
        assert!(!unsafe { tiptour_key(0, std::ptr::null(), 0) });
    }

    #[test]
    fn bridge_owns_utf8_until_explicit_release() {
        let text = owned_string(Some("TipTour 🎤".into()));
        assert_eq!(
            unsafe { CStr::from_ptr(text) }.to_str().unwrap(),
            "TipTour 🎤"
        );
        unsafe {
            tiptour_free(text);
        }
        assert!(owned_string(None).is_null());
    }
}
