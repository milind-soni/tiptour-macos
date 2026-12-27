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
        input::mouse::click_at_xy_desktop_with_modifiers_preserving_cursor(
            REFUSE_PROMPTS,
            horizontal,
            vertical,
            count as usize,
            if right { "right" } else { "left" },
            &[],
        )
        .is_ok()
    })
    .unwrap_or(false)
}

#[no_mangle]
pub extern "C" fn tiptour_scroll(pid: i32, horizontal: f64, vertical: f64, up: bool) -> bool {
    catch_unwind(|| {
        tiptour_check_target(pid)
            && horizontal.is_finite()
            && vertical.is_finite()
            && input::mouse::scroll_wheel_desktop(
                REFUSE_PROMPTS,
                horizontal,
                vertical,
                if up { 1200 } else { -1200 },
                0,
                4,
            )
            .is_ok()
    })
    .unwrap_or(false)
}

/// # Safety
/// Swift lends a NUL-terminated UTF-8 string for this call.
#[no_mangle]
pub unsafe extern "C" fn tiptour_type(pid: i32, text: *const c_char) -> bool {
    catch_unwind(|| {
        if text.is_null() || !tiptour_check_target(pid) {
            return false;
        }
        let Ok(text) = CStr::from_ptr(text).to_str() else {
            return false;
        };
        !text.is_empty()
            && text.len() <= 1024
            && !text.chars().any(char::is_control)
            && input::keyboard::type_text_batched(pid, text).is_ok()
    })
    .unwrap_or(false)
}

use std::ffi::CString;
use std::ptr::null_mut;

fn owned_string(value: Option<String>) -> *mut c_char {
    value
        .and_then(|text| CString::new(text).ok())
        .map(CString::into_raw)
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
        assert!(!tiptour_scroll(0, 0.0, 0.0, true));
        assert!(!tiptour_click(-1, 0.0, 0.0, 1, false));
        assert!(!unsafe { tiptour_type(0, std::ptr::null()) });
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
