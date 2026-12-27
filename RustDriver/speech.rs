use super::owned_string;
use std::ffi::{c_char, CStr};
use std::panic::catch_unwind;
use std::ptr::null_mut;
use std::sync::{Mutex, MutexGuard};
use transcribe_cpp::{CancelToken, Model, RunOptions};

const SAMPLE_RATE: usize = 16_000;

static WHISPER: Mutex<Option<Model>> = Mutex::new(None);

extern "C" fn release_whisper() {
    // Wait for any final decode before Metal destroys its shared device.
    WHISPER
        .lock()
        .unwrap_or_else(|error| error.into_inner())
        .take();
}

fn whisper(path: &str) -> Option<MutexGuard<'static, Option<Model>>> {
    extern "C" {
        fn atexit(callback: extern "C" fn()) -> i32;
    }
    let mut cached = WHISPER.lock().ok()?;
    if cached.is_none() {
        let model = Model::load(path).ok()?;
        // Rust statics have no destructor. Register after Metal initializes so we run first.
        if unsafe { atexit(release_whisper) } != 0 {
            return None;
        }
        *cached = Some(model);
    }
    Some(cached)
}

/// # Safety
/// The model path must remain a valid NUL-terminated string throughout preparation.
#[no_mangle]
pub unsafe extern "C" fn tiptour_speech_prepare(path: *const c_char) -> bool {
    catch_unwind(|| {
        !path.is_null()
            && CStr::from_ptr(path)
                .to_str()
                .ok()
                .and_then(whisper)
                .is_some()
    })
    .unwrap_or(false)
}

#[no_mangle]
pub extern "C" fn tiptour_speech_job() -> *mut CancelToken {
    Box::into_raw(Box::new(CancelToken::new()))
}

/// # Safety
/// The job must remain live until all cancellation and transcription calls finish.
#[no_mangle]
pub unsafe extern "C" fn tiptour_speech_cancel(job: *const CancelToken) {
    if let Some(token) = job.as_ref() {
        token.cancel();
    }
}

/// # Safety
/// Pass a unique job from tiptour_speech_job once, after its final use.
#[no_mangle]
pub unsafe extern "C" fn tiptour_speech_release(job: *mut CancelToken) {
    if !job.is_null() {
        drop(Box::from_raw(job));
    }
}

// Prefer a pause near the end of a window so longer requests don't split words.
fn chunk_length(samples: &[f32], limit: usize) -> usize {
    let interval = SAMPLE_RATE / 50;
    if samples.len() <= limit || limit < interval * 4 {
        return samples.len().min(limit);
    }
    let start = limit - SAMPLE_RATE.min(limit / 4);
    let energy = |chunk: &[f32]| chunk.iter().map(|value| value * value).sum::<f32>();
    let quietest = samples[start..limit]
        .chunks_exact(interval)
        .enumerate()
        .min_by(|left, right| energy(left.1).total_cmp(&energy(right.1)))
        .map(|(index, _)| index)
        .unwrap_or(0);
    start + quietest * interval + interval / 2
}

fn has_signal(samples: &[f32]) -> bool {
    samples.chunks_exact(SAMPLE_RATE / 50).any(|frame| {
        frame.iter().map(|sample| sample * sample).sum::<f32>() > 0.000004 * frame.len() as f32
    })
}

fn transcribe(
    path: &str,
    language: &str,
    mut samples: &[f32],
    token: &CancelToken,
) -> Option<String> {
    if token.is_cancelled() {
        return None;
    }
    if !has_signal(samples) {
        return Some(String::new());
    }
    let model = whisper(path)?;
    if token.is_cancelled() {
        return None;
    }
    let mut session = model.as_ref()?.session().ok()?;
    session.set_cancel_token(token);
    let model_limit = session.limits().ok()?.effective_max_audio_ms;
    let window_ms = if model_limit > 0 {
        model_limit.min(30_000)
    } else {
        30_000
    };
    let limit = window_ms as usize * (SAMPLE_RATE / 1000);
    let options = RunOptions {
        language: (!language.is_empty()).then(|| language.to_owned()),
        ..RunOptions::default()
    };
    let mut parts = Vec::new();
    while !samples.is_empty() {
        if token.is_cancelled() {
            return None;
        }
        let (chunk, remaining) = samples.split_at(chunk_length(samples, limit));
        samples = remaining;
        if !has_signal(chunk) {
            continue;
        }
        let result = session.run(chunk, &options).ok()?;
        let text = result.text.trim();
        if !text.is_empty() {
            parts.push(text.to_owned());
        }
    }
    if token.is_cancelled() {
        return None;
    }
    Some(parts.join(" "))
}

/// # Safety
/// The caller lends a UTF-8 C path and language hint, a contiguous buffer of 16 kHz mono
/// samples and a live job for the full call. Release returned text with tiptour_free.
#[no_mangle]
pub unsafe extern "C" fn tiptour_transcribe(
    path: *const c_char,
    language: *const c_char,
    samples: *const f32,
    count: usize,
    job: *const CancelToken,
) -> *mut c_char {
    catch_unwind(|| {
        if language.is_null()
            || path.is_null()
            || samples.is_null()
            || job.is_null()
            || count > isize::MAX as usize / 4
        {
            return null_mut();
        }
        let Ok(path) = CStr::from_ptr(path).to_str() else {
            return null_mut();
        };
        let Ok(language) = CStr::from_ptr(language).to_str() else {
            return null_mut();
        };
        owned_string(transcribe(
            path,
            language,
            std::slice::from_raw_parts(samples, count),
            &*job,
        ))
    })
    .unwrap_or(null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn silence_and_cancel_never_load_weights() {
        let token = CancelToken::new();
        assert_eq!(
            transcribe("missing", "", &[0.0; 16000], &token),
            Some(String::new())
        );
        token.cancel();
        assert!(transcribe("missing", "", &[0.5; 16000], &token).is_none());
    }

    #[test]
    fn long_recordings_split_in_a_quiet_interval() {
        let mut samples = vec![0.3; SAMPLE_RATE * 3];
        samples[30_000..31_000].fill(0.);
        assert!((30_000..31_000).contains(&chunk_length(&samples, SAMPLE_RATE * 2)));
        assert_eq!(chunk_length(&samples, samples.len()), samples.len());
    }
}
