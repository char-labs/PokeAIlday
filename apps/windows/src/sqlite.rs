//! Read-only SQLite through the library the system already ships (`winsqlite3.dll` since Windows 10), so the app adds
//! no dependency. It is looked up at run time: a Windows build without it only lacks the tools that keep a database.

use std::ffi::{CString, c_char, c_int, c_void};
use std::path::Path;

const OK: c_int = 0;
const ROW: c_int = 100;
const DONE: c_int = 101;
const OPEN_READONLY: c_int = 1;
const OPEN_NOMUTEX: c_int = 0x8000;
/// Never make the agent wait; a busy database is read at the next look.
const BUSY_MS: c_int = 50;

type Handle = *mut c_void;

macro_rules! api {
    ($($field:ident $name:ident($($arg:ty),*) $(-> $ret:ty)?;)*) => {
        struct Api { $($field: unsafe extern "C" fn($($arg),*) $(-> $ret)?,)* }

        #[cfg(target_os = "macos")]
        fn load() -> Option<Api> {
            #[link(name = "sqlite3")]
            unsafe extern "C" { $(fn $name($(_: $arg),*) $(-> $ret)?;)* }
            Some(Api { $($field: $name,)* })
        }

        #[cfg(windows)]
        fn load() -> Option<Api> {
            use windows_sys::Win32::System::LibraryLoader::{
                GetProcAddress, LOAD_LIBRARY_SEARCH_SYSTEM32, LoadLibraryExW,
            };
            let name: Vec<u16> = "winsqlite3.dll\0".encode_utf16().collect();
            // SAFETY: a system DLL by name, from System32 only; it stays loaded for the process.
            let module = unsafe {
                LoadLibraryExW(name.as_ptr(), std::ptr::null_mut(), LOAD_LIBRARY_SEARCH_SYSTEM32)
            };
            if module.is_null() {
                return None;
            }
            // SAFETY: SQLite's C API is stable, and x64 and ARM64 have one calling convention.
            unsafe {
                Some(Api { $($field: std::mem::transmute::<
                    unsafe extern "system" fn() -> isize,
                    unsafe extern "C" fn($($arg),*) $(-> $ret)?,
                >(GetProcAddress(module, concat!(stringify!($name), "\0").as_ptr())?),)* })
            }
        }

        #[cfg(not(any(windows, target_os = "macos")))]
        fn load() -> Option<Api> {
            None
        }
    };
}

api! {
    open sqlite3_open_v2(*const c_char, *mut Handle, c_int, *const c_char) -> c_int;
    close sqlite3_close(Handle) -> c_int;
    busy_timeout sqlite3_busy_timeout(Handle, c_int) -> c_int;
    prepare sqlite3_prepare_v2(Handle, *const c_char, c_int, *mut Handle, *mut *const c_char) -> c_int;
    bind_int64 sqlite3_bind_int64(Handle, c_int, i64) -> c_int;
    bind_text sqlite3_bind_text(Handle, c_int, *const c_char, c_int, isize) -> c_int;
    step sqlite3_step(Handle) -> c_int;
    column_int64 sqlite3_column_int64(Handle, c_int) -> i64;
    column_blob sqlite3_column_blob(Handle, c_int) -> *const c_void;
    column_bytes sqlite3_column_bytes(Handle, c_int) -> c_int;
    finalize sqlite3_finalize(Handle) -> c_int;
}

fn api() -> Option<&'static Api> {
    static API: std::sync::OnceLock<Option<Api>> = std::sync::OnceLock::new();
    API.get_or_init(load).as_ref()
}

pub enum Arg<'a> {
    Int(i64),
    Text(&'a str),
}

pub struct Connection {
    api: &'static Api,
    handle: Handle,
}

impl Connection {
    pub fn read_only(path: &Path) -> Option<Connection> {
        Self::open(path, OPEN_READONLY | OPEN_NOMUTEX)
    }

    fn open(path: &Path, flags: c_int) -> Option<Connection> {
        let api = api()?;
        let name = CString::new(path.to_str()?).ok()?;
        let mut handle = std::ptr::null_mut();
        // SAFETY: `name` is NUL-terminated. A failed open can still give a handle, which Drop closes.
        let status = unsafe { (api.open)(name.as_ptr(), &mut handle, flags, std::ptr::null()) };
        let connection = Connection { api, handle };
        if status != OK || handle.is_null() {
            return None;
        }
        // SAFETY: the handle is open.
        unsafe { (api.busy_timeout)(handle, BUSY_MS) };
        Some(connection)
    }

    /// Calls `row` for each row of one statement; false when it could not run to its end.
    pub fn rows(&self, sql: &str, args: &[Arg], row: &mut dyn FnMut(&Row)) -> bool {
        let api = self.api;
        let mut statement = Row {
            api,
            statement: std::ptr::null_mut(),
        };
        // SAFETY: the texts outlive the statement, which Row's Drop finalizes before the connection closes.
        unsafe {
            if (api.prepare)(
                self.handle,
                sql.as_ptr().cast(),
                sql.len() as c_int,
                &mut statement.statement,
                std::ptr::null_mut(),
            ) != OK
            {
                return false;
            }
            for (i, arg) in (1..).zip(args) {
                let bound = match arg {
                    Arg::Int(value) => (api.bind_int64)(statement.statement, i, *value),
                    Arg::Text(text) => (api.bind_text)(
                        statement.statement,
                        i,
                        text.as_ptr().cast(),
                        text.len() as c_int,
                        0, // SQLITE_STATIC
                    ),
                };
                if bound != OK {
                    return false;
                }
            }
            loop {
                match (api.step)(statement.statement) {
                    ROW => row(&statement),
                    status => return status == DONE,
                }
            }
        }
    }
}

impl Drop for Connection {
    fn drop(&mut self) {
        // SAFETY: closes the handle this value owns; null is allowed.
        unsafe { (self.api.close)(self.handle) };
    }
}

/// The current row of a running statement.
pub struct Row {
    api: &'static Api,
    statement: Handle,
}

impl Row {
    pub fn int(&self, column: c_int) -> i64 {
        // SAFETY: the statement is on a row while `rows` calls back.
        unsafe { (self.api.column_int64)(self.statement, column) }
    }

    pub fn bytes(&self, column: c_int) -> &[u8] {
        // SAFETY: the bytes stay valid until the next step, which the borrow of this row outlasts.
        unsafe {
            let start = (self.api.column_blob)(self.statement, column);
            let count = (self.api.column_bytes)(self.statement, column);
            if start.is_null() || count <= 0 {
                return &[];
            }
            std::slice::from_raw_parts(start.cast(), count as usize)
        }
    }

    pub fn text(&self, column: c_int) -> String {
        String::from_utf8_lossy(self.bytes(column)).into_owned()
    }
}

impl Drop for Row {
    fn drop(&mut self) {
        // SAFETY: finalizes the statement this value owns; null is allowed.
        unsafe { (self.api.finalize)(self.statement) };
    }
}

#[cfg(test)]
impl Connection {
    /// A database the tests write, created when missing.
    pub fn writable(path: &Path) -> Connection {
        Self::open(path, 0x2 | 0x4).expect("open the test database")
    }

    pub fn execute(&self, sql: &str) {
        assert!(self.rows(sql, &[], &mut |_| {}), "{sql}");
    }
}
