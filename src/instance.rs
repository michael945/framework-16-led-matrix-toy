use crate::tray::TrayUiBridge;
use std::sync::Arc;
use std::time::Duration;

#[cfg(windows)]
mod win_instance {
    use super::*;
    use std::sync::Mutex;
    use std::thread::{self, JoinHandle};
    use std::time::Instant;
    use windows::core::{w, PCWSTR};
    use windows::Win32::Foundation::{
        CloseHandle, GetLastError, ERROR_ALREADY_EXISTS, HANDLE, WAIT_OBJECT_0,
    };
    use windows::Win32::System::Threading::{
        CreateEventW, CreateMutexW, OpenEventW, SetEvent, WaitForMultipleObjects,
        EVENT_MODIFY_STATE, INFINITE,
    };

    /// Named Windows kernel objects used to coordinate single-instance behavior
    /// and graceful shutdown from the Windows installer/uninstaller (`--quit`).
    const MUTEX_NAME: PCWSTR = w!("Local\\Framework16LedMatrixController_SingleInstance");
    const SHUTDOWN_EVENT_NAME: PCWSTR = w!("Local\\Framework16LedMatrixController_ShutdownEvent");
    const SHOW_EVENT_NAME: PCWSTR = w!("Local\\Framework16LedMatrixController_ShowEvent");

    #[derive(Clone, Copy)]
    struct SendHandle(isize);

    impl SendHandle {
        fn new(h: HANDLE) -> Self {
            Self(h.0 as isize)
        }

        fn as_handle(self) -> HANDLE {
            HANDLE(self.0 as *mut std::ffi::c_void)
        }
    }

    pub struct InstanceGuard {
        mutex: SendHandle,
        shutdown_event: SendHandle,
        show_event: SendHandle,
        stop_watcher_event: SendHandle,
        watcher: Mutex<Option<JoinHandle<()>>>,
    }

    impl InstanceGuard {
        /// Acquires the single-instance mutex and creates IPC events.
        /// Returns `None` if another instance is already running (after asking it
        /// to restore its window to the foreground).
        pub fn acquire() -> Option<Self> {
            unsafe {
                let mutex = match CreateMutexW(None, false, MUTEX_NAME) {
                    Ok(h) => h,
                    Err(err) => {
                        log::warn!("CreateMutexW failed: {err}; continuing without single-instance guard");
                        return Some(Self {
                            mutex: SendHandle(0),
                            shutdown_event: SendHandle(0),
                            show_event: SendHandle(0),
                            stop_watcher_event: SendHandle(0),
                            watcher: Mutex::new(None),
                        });
                    }
                };

                if GetLastError() == ERROR_ALREADY_EXISTS {
                    log::info!("Another instance is already running; signaling it to show window.");
                    signal_named_event(SHOW_EVENT_NAME);
                    let _ = CloseHandle(mutex);
                    return None;
                }

                let shutdown_event = CreateEventW(None, false, false, SHUTDOWN_EVENT_NAME)
                    .map(SendHandle::new)
                    .unwrap_or(SendHandle(0));
                let show_event = CreateEventW(None, false, false, SHOW_EVENT_NAME)
                    .map(SendHandle::new)
                    .unwrap_or(SendHandle(0));
                let stop_watcher_event = CreateEventW(None, true, false, PCWSTR::null())
                    .map(SendHandle::new)
                    .unwrap_or(SendHandle(0));

                Some(Self {
                    mutex: SendHandle::new(mutex),
                    shutdown_event,
                    show_event,
                    stop_watcher_event,
                    watcher: Mutex::new(None),
                })
            }
        }

        /// Starts a background listener thread that handles external shutdown (`--quit`)
        /// and show-window requests from secondary launches.
        pub fn start_listener(
            &self,
            main_hwnd: isize,
            bridge: Arc<TrayUiBridge>,
            egui_ctx: egui::Context,
        ) {
            if self.shutdown_event.0 == 0 || self.show_event.0 == 0 || self.stop_watcher_event.0 == 0
            {
                return;
            }

            let mut guard = self.watcher.lock().expect("watcher lock poisoned");
            if guard.is_some() {
                return;
            }

            let shutdown_ev = self.shutdown_event;
            let show_ev = self.show_event;
            let stop_ev = self.stop_watcher_event;

            let handle = thread::Builder::new()
                .name("instance-ipc-listener".into())
                .spawn(move || {
                    let handles = [
                        shutdown_ev.as_handle(),
                        show_ev.as_handle(),
                        stop_ev.as_handle(),
                    ];
                    loop {
                        let wait = unsafe { WaitForMultipleObjects(&handles, false, INFINITE) };
                        if wait == WAIT_OBJECT_0 {
                            log::info!("External graceful shutdown signal received.");
                            crate::tray::request_exit_app(main_hwnd, &bridge, &egui_ctx);
                            break;
                        } else if wait.0 == WAIT_OBJECT_0.0 + 1 {
                            log::info!("Secondary instance requested showing the control panel.");
                            crate::tray::request_show_window(main_hwnd, &bridge, &egui_ctx);
                        } else {
                            // stop_watcher_event signaled or wait failed
                            break;
                        }
                    }
                })
                .ok();

            *guard = handle;
        }
    }

    impl Drop for InstanceGuard {
        fn drop(&mut self) {
            unsafe {
                if self.stop_watcher_event.0 != 0 {
                    let _ = SetEvent(self.stop_watcher_event.as_handle());
                }
            }
            if let Ok(mut guard) = self.watcher.lock() {
                if let Some(h) = guard.take() {
                    let _ = h.join();
                }
            }
            unsafe {
                for h in [
                    self.stop_watcher_event,
                    self.show_event,
                    self.shutdown_event,
                    self.mutex,
                ] {
                    if h.0 != 0 {
                        let _ = CloseHandle(h.as_handle());
                    }
                }
            }
        }
    }

    fn signal_named_event(name: PCWSTR) -> bool {
        unsafe {
            match OpenEventW(EVENT_MODIFY_STATE, false, name) {
                Ok(h) => {
                    let ok = SetEvent(h).is_ok();
                    let _ = CloseHandle(h);
                    ok
                }
                Err(_) => false,
            }
        }
    }

    /// Signals a running instance to shut down gracefully (clearing LEDs, closing COM ports,
    /// and removing the system tray icon) and waits up to `timeout` for it to exit.
    pub fn signal_shutdown_and_wait(timeout: Duration) -> bool {
        if !signal_named_event(SHUTDOWN_EVENT_NAME) {
            return true;
        }

        let deadline = Instant::now() + timeout;
        while Instant::now() < deadline {
            thread::sleep(Duration::from_millis(50));
            let still_running = unsafe {
                match OpenEventW(EVENT_MODIFY_STATE, false, SHUTDOWN_EVENT_NAME) {
                    Ok(h) => {
                        let _ = CloseHandle(h);
                        true
                    }
                    Err(_) => false,
                }
            };
            if !still_running {
                return true;
            }
        }
        false
    }
}

#[cfg(not(windows))]
mod stub_instance {
    use super::*;

    pub struct InstanceGuard;

    impl InstanceGuard {
        pub fn acquire() -> Option<Self> {
            Some(Self)
        }

        pub fn start_listener(
            &self,
            _main_hwnd: isize,
            _bridge: Arc<TrayUiBridge>,
            _egui_ctx: egui::Context,
        ) {
        }
    }

    pub fn signal_shutdown_and_wait(_timeout: Duration) -> bool {
        true
    }
}

#[cfg(windows)]
pub use win_instance::{signal_shutdown_and_wait, InstanceGuard};
#[cfg(not(windows))]
pub use stub_instance::{signal_shutdown_and_wait, InstanceGuard};
