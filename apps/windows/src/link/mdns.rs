//! macOS `BonjourLink`'s Bonjour half: the player is advertised as `<trainer UUID>.<service>.local` with a TXT record
//! (`id`, `name`, `look`, and `v` for battles), and nearby trainers are found the same way. Windows has DNS-SD in
//! dnsapi from Windows 10 1809; it is looked up with `GetProcAddress`, so older builds only lack nearby play.

use std::net::SocketAddr;

use super::message::Trainer;

pub const TRADE_SERVICE: &str = "_pokeailday-trade._tcp";
pub const BATTLE_SERVICE: &str = "_pokeailday-battle._tcp";

#[derive(Clone, Debug, PartialEq)]
pub struct Peer {
    pub trainer: Trainer,
    pub addr: SocketAddr,
    /// `v`: the app version a battle compares.
    pub version: Option<String>,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Found {
    Added(Peer),
    /// The trainer's ID, once its advertisement says goodbye.
    Removed(String),
}

/// The TXT record of the player.
pub fn record(me: &Trainer, version: Option<&str>) -> Vec<(&'static str, String)> {
    let mut fields = vec![
        ("id", me.id.clone()),
        ("name", me.name.clone()),
        ("look", me.appearance.clone()),
    ];
    if let Some(v) = version {
        fields.push(("v", v.into()));
    }
    fields
}

/// `BonjourLink.trainer(id:name:look:)`: a TXT record is untrusted, so the card goes through the same decoding as
/// a message. The instance name must be the card's ID.
pub fn trainer(instance: &str, fields: &[(String, String)]) -> Option<(Trainer, Option<String>)> {
    let get = |key: &str| {
        fields
            .iter()
            .find(|(k, _)| k.eq_ignore_ascii_case(key))
            .map(|(_, v)| v.clone())
    };
    let card: Trainer = serde_json::from_value(serde_json::json!({
        "id": get("id")?, "name": get("name")?, "appearance": get("look")?,
    }))
    .ok()?;
    card.id
        .eq_ignore_ascii_case(instance)
        .then(|| (card, get("v")))
}

/// `"<id>._pokeailday-trade._tcp.local"` → the instance's first label.
pub fn instance_id(full_name: &str) -> &str {
    full_name.split('.').next().unwrap_or_default()
}

#[cfg(windows)]
pub use windows::{Advert, Browser};

#[cfg(windows)]
mod windows {
    use std::collections::HashSet;
    use std::ffi::c_void;
    use std::net::{Ipv4Addr, Ipv6Addr, SocketAddr};
    use std::sync::{Arc, Mutex, OnceLock};

    use windows_sys::Win32::NetworkManagement::Dns::{
        DNS_QUERY_REQUEST_VERSION1, DNS_RECORDW, DNS_SERVICE_BROWSE_REQUEST, DNS_SERVICE_CANCEL,
        DNS_SERVICE_INSTANCE, DNS_SERVICE_REGISTER_REQUEST, DNS_SERVICE_RESOLVE_REQUEST,
        DNS_TYPE_PTR, DnsFree, DnsFreeRecordList, IP6_ADDRESS,
    };
    use windows_sys::Win32::System::LibraryLoader::{GetProcAddress, LoadLibraryW};
    use windows_sys::Win32::System::SystemInformation::{
        ComputerNameDnsHostname, GetComputerNameExW,
    };
    use windows_sys::core::{PCWSTR, PWSTR};

    use super::{Found, Peer, instance_id, trainer};
    use crate::link::message::Trainer;

    const DNS_REQUEST_PENDING: u32 = 9506;
    const ERROR_CANCELLED: u32 = 1223;

    type Construct = unsafe extern "system" fn(
        PCWSTR,
        PCWSTR,
        *const u32,
        *const IP6_ADDRESS,
        u16,
        u16,
        u16,
        u32,
        *const PCWSTR,
        *const PCWSTR,
    ) -> *mut DNS_SERVICE_INSTANCE;
    type Register = unsafe extern "system" fn(
        *const DNS_SERVICE_REGISTER_REQUEST,
        *mut DNS_SERVICE_CANCEL,
    ) -> u32;
    type FreeInstance = unsafe extern "system" fn(*const DNS_SERVICE_INSTANCE);
    type Browse = unsafe extern "system" fn(
        *const DNS_SERVICE_BROWSE_REQUEST,
        *mut DNS_SERVICE_CANCEL,
    ) -> i32;
    type Cancel = unsafe extern "system" fn(*const DNS_SERVICE_CANCEL) -> i32;
    type Resolve = unsafe extern "system" fn(
        *const DNS_SERVICE_RESOLVE_REQUEST,
        *mut DNS_SERVICE_CANCEL,
    ) -> i32;

    struct Api {
        construct: Construct,
        register: Register,
        deregister: Register,
        free_instance: FreeInstance,
        browse: Browse,
        browse_cancel: Cancel,
        resolve: Resolve,
    }

    fn api() -> Option<&'static Api> {
        static API: OnceLock<Option<Api>> = OnceLock::new();
        API.get_or_init(|| {
            let name: Vec<u16> = "dnsapi.dll\0".encode_utf16().collect();
            // SAFETY: a system library by name; each symbol is cast to the signature windns.h gives it.
            unsafe {
                let module = LoadLibraryW(name.as_ptr());
                if module.is_null() {
                    return None;
                }
                macro_rules! get {
                    ($name:literal, $ty:ty) => {
                        std::mem::transmute::<unsafe extern "system" fn() -> isize, $ty>(
                            GetProcAddress(module, concat!($name, "\0").as_ptr())?,
                        )
                    };
                }
                Some(Api {
                    construct: get!("DnsServiceConstructInstance", Construct),
                    register: get!("DnsServiceRegister", Register),
                    deregister: get!("DnsServiceDeRegister", Register),
                    free_instance: get!("DnsServiceFreeInstance", FreeInstance),
                    browse: get!("DnsServiceBrowse", Browse),
                    browse_cancel: get!("DnsServiceBrowseCancel", Cancel),
                    resolve: get!("DnsServiceResolve", Resolve),
                })
            }
        })
        .as_ref()
    }

    fn wide(text: &str) -> Vec<u16> {
        text.encode_utf16().chain([0]).collect()
    }

    /// SAFETY: `p` is null or a NUL-terminated UTF-16 string.
    unsafe fn text(p: *const u16) -> String {
        if p.is_null() {
            return String::new();
        }
        let mut n = 0;
        // SAFETY: as the caller promises, the string ends with a NUL.
        unsafe {
            while *p.add(n) != 0 {
                n += 1;
            }
            String::from_utf16_lossy(std::slice::from_raw_parts(p, n))
        }
    }

    fn host_name() -> Option<String> {
        let mut buffer = [0u16; 256];
        let mut size = buffer.len() as u32;
        // SAFETY: the buffer and its length in characters.
        let ok =
            unsafe { GetComputerNameExW(ComputerNameDnsHostname, buffer.as_mut_ptr(), &mut size) };
        (ok != 0 && size > 0).then(|| {
            format!(
                "{}.local",
                String::from_utf16_lossy(&buffer[..size as usize])
            )
        })
    }

    struct Registration {
        request: DNS_SERVICE_REGISTER_REQUEST,
        instance: *mut DNS_SERVICE_INSTANCE,
        leaving: bool,
    }

    /// The player's advertisement; dropping it says goodbye.
    pub struct Advert(*mut Registration);

    // SAFETY: the registration is only touched by the owner and, after `Drop` hands it over, by the completion.
    unsafe impl Send for Advert {}

    unsafe extern "system" fn registered(
        _: u32,
        context: *const c_void,
        _: *const DNS_SERVICE_INSTANCE,
    ) {
        let registration = context as *mut Registration;
        // SAFETY: the context is the `Registration` `Advert::new` leaked; once leaving, this is its last use.
        unsafe {
            if (*registration).leaving {
                free(registration);
            }
        }
    }

    /// SAFETY: `registration` came from `Box::into_raw` and is no longer used by dnsapi.
    unsafe fn free(registration: *mut Registration) {
        // SAFETY: as the caller promises.
        unsafe {
            let registration = Box::from_raw(registration);
            if let Some(api) = api() {
                (api.free_instance)(registration.instance);
            }
        }
    }

    impl Advert {
        pub fn new(service: &str, port: u16, fields: &[(&str, String)]) -> Option<Advert> {
            let api = api()?;
            let id = fields.iter().find(|(k, _)| *k == "id")?.1.clone();
            let (name, host) = (wide(&format!("{id}.{service}.local")), wide(&host_name()?));
            let keys: Vec<Vec<u16>> = fields.iter().map(|(k, _)| wide(k)).collect();
            let values: Vec<Vec<u16>> = fields.iter().map(|(_, v)| wide(v)).collect();
            let key_ptrs: Vec<PCWSTR> = keys.iter().map(|k| k.as_ptr()).collect();
            let value_ptrs: Vec<PCWSTR> = values.iter().map(|v| v.as_ptr()).collect();
            // SAFETY: every string is NUL-terminated and outlives the call, which copies them.
            let instance = unsafe {
                (api.construct)(
                    name.as_ptr(),
                    host.as_ptr(),
                    std::ptr::null(),
                    std::ptr::null(),
                    port,
                    0,
                    0,
                    key_ptrs.len() as u32,
                    key_ptrs.as_ptr(),
                    value_ptrs.as_ptr(),
                )
            };
            if instance.is_null() {
                return None;
            }
            let registration = Box::into_raw(Box::new(Registration {
                request: DNS_SERVICE_REGISTER_REQUEST {
                    Version: DNS_QUERY_REQUEST_VERSION1,
                    pServiceInstance: instance,
                    pRegisterCompletionCallback: Some(registered),
                    ..Default::default()
                },
                instance,
                leaving: false,
            }));
            // SAFETY: the request and its context live until `Drop` hands them to the deregistration.
            unsafe {
                (*registration).request.pQueryContext = registration.cast();
                if (api.register)(&(*registration).request, std::ptr::null_mut())
                    != DNS_REQUEST_PENDING
                {
                    free(registration);
                    return None;
                }
            }
            Some(Advert(registration))
        }
    }

    impl Drop for Advert {
        fn drop(&mut self) {
            let Some(api) = api() else { return };
            // SAFETY: the registration is still ours; the completion frees it, or this does when none will come.
            unsafe {
                (*self.0).leaving = true;
                if (api.deregister)(&(*self.0).request, std::ptr::null_mut()) != DNS_REQUEST_PENDING
                {
                    free(self.0);
                }
            }
        }
    }

    type Sink = Arc<dyn Fn(Found) + Send + Sync>;

    struct Search {
        own: String,
        send: Sink,
        known: Mutex<HashSet<String>>,
    }

    /// Finds nearby trainers on one service until dropped.
    pub struct Browser {
        cancel: Box<DNS_SERVICE_CANCEL>,
        _name: Vec<u16>,
    }

    // SAFETY: the cancel handle is only passed back to dnsapi.
    unsafe impl Send for Browser {}

    unsafe extern "system" fn browsed(
        status: u32,
        context: *const c_void,
        records: *const DNS_RECORDW,
    ) {
        let search = context as *const Search;
        if status == ERROR_CANCELLED {
            // SAFETY: the `Arc` `Browser::new` leaked for the browse; the cancellation is its last call.
            unsafe { drop(Arc::from_raw(search)) };
            return;
        }
        // SAFETY: the browse keeps its `Arc` until cancelled; the record list is ours to read and free.
        unsafe {
            let mut record = records;
            while !record.is_null() {
                if (*record).wType == DNS_TYPE_PTR {
                    let full = text((*record).Data.PTR.pNameHost);
                    seen(&search, &full, (*record).dwTtl == 0);
                }
                record = (*record).pNext;
            }
            if !records.is_null() {
                DnsFree(records.cast(), DnsFreeRecordList);
            }
        }
    }

    /// SAFETY: `search` is alive for the call.
    unsafe fn seen(search: &*const Search, full: &str, gone: bool) {
        // SAFETY: as the caller promises.
        let s = unsafe { &**search };
        let id = instance_id(full).to_ascii_uppercase();
        if id.is_empty() || id.eq_ignore_ascii_case(&s.own) {
            return;
        }
        let Ok(mut known) = s.known.lock() else {
            return;
        };
        if gone {
            if known.remove(&id) {
                (s.send)(Found::Removed(id));
            }
            return;
        }
        if !known.insert(id) {
            return;
        }
        drop(known);
        // SAFETY: a new `Arc` for the resolve, released by its completion.
        unsafe {
            Arc::increment_strong_count(*search);
            resolve(Arc::from_raw(*search), full);
        }
    }

    struct Lookup {
        search: Arc<Search>,
        name: Vec<u16>,
        request: DNS_SERVICE_RESOLVE_REQUEST,
        cancel: DNS_SERVICE_CANCEL,
    }

    fn resolve(search: Arc<Search>, full: &str) {
        let Some(api) = api() else { return };
        let lookup = Box::into_raw(Box::new(Lookup {
            search,
            name: wide(full),
            request: DNS_SERVICE_RESOLVE_REQUEST::default(),
            cancel: DNS_SERVICE_CANCEL::default(),
        }));
        // SAFETY: the lookup lives until its completion frees it, or here when none will come.
        unsafe {
            (*lookup).request = DNS_SERVICE_RESOLVE_REQUEST {
                Version: DNS_QUERY_REQUEST_VERSION1,
                QueryName: (*lookup).name.as_mut_ptr() as PWSTR,
                pResolveCompletionCallback: Some(resolved),
                pQueryContext: lookup.cast(),
                ..Default::default()
            };
            if (api.resolve)(&(*lookup).request, &mut (*lookup).cancel) as u32
                != DNS_REQUEST_PENDING
            {
                forget(lookup);
            }
        }
    }

    /// The resolve failed: the trainer may be found again on its next announcement.
    ///
    /// SAFETY: `lookup` came from `Box::into_raw` and dnsapi is done with it.
    unsafe fn forget(lookup: *mut Lookup) {
        // SAFETY: as the caller promises.
        let lookup = unsafe { Box::from_raw(lookup) };
        let id = instance_id(&String::from_utf16_lossy(&lookup.name))
            .trim_end_matches('\0')
            .to_ascii_uppercase();
        if let Ok(mut known) = lookup.search.known.lock() {
            known.remove(&id);
        }
    }

    unsafe extern "system" fn resolved(
        status: u32,
        context: *const c_void,
        instance: *const DNS_SERVICE_INSTANCE,
    ) {
        let lookup = context as *mut Lookup;
        // SAFETY: the completion is the lookup's last call; the instance is ours to read and free.
        unsafe {
            let peer = (status == 0 && !instance.is_null())
                .then(|| peer(&*instance))
                .flatten();
            if !instance.is_null()
                && let Some(api) = api()
            {
                (api.free_instance)(instance);
            }
            match peer {
                Some(peer) => {
                    let lookup = Box::from_raw(lookup);
                    (lookup.search.send)(Found::Added(peer));
                }
                None => forget(lookup),
            }
        }
    }

    /// SAFETY: `instance` is a filled `DNS_SERVICE_INSTANCE`.
    unsafe fn peer(instance: &DNS_SERVICE_INSTANCE) -> Option<Peer> {
        // SAFETY: the arrays hold `dwPropertyCount` strings and the addresses are null or valid.
        unsafe {
            let fields: Vec<(String, String)> = (0..instance.dwPropertyCount as usize)
                .map(|i| (text(*instance.keys.add(i)), text(*instance.values.add(i))))
                .collect();
            let (card, version) = trainer(instance_id(&text(instance.pszInstanceName)), &fields)?;
            let ip = if !instance.ip4Address.is_null() {
                Ipv4Addr::from((*instance.ip4Address).to_ne_bytes()).into()
            } else if !instance.ip6Address.is_null() {
                Ipv6Addr::from((*instance.ip6Address).IP6Byte).into()
            } else {
                return None;
            };
            Some(Peer {
                trainer: card,
                addr: SocketAddr::new(ip, instance.wPort),
                version,
            })
        }
    }

    impl Browser {
        /// `send` runs on a dnsapi thread.
        pub fn new(service: &str, me: &Trainer, send: Sink) -> Option<Browser> {
            let api = api()?;
            let search = Arc::into_raw(Arc::new(Search {
                own: me.id.clone(),
                send,
                known: Mutex::new(HashSet::new()),
            }));
            let name = wide(&format!("{service}.local"));
            let mut request = DNS_SERVICE_BROWSE_REQUEST {
                Version: DNS_QUERY_REQUEST_VERSION1,
                QueryName: name.as_ptr(),
                pQueryContext: search as *mut c_void,
                ..Default::default()
            };
            request.Anonymous.pBrowseCallback = Some(browsed);
            let mut cancel = Box::new(DNS_SERVICE_CANCEL::default());
            // SAFETY: the request is read during the call; the context lives until the cancellation callback.
            unsafe {
                if (api.browse)(&request, &mut *cancel) as u32 != DNS_REQUEST_PENDING {
                    drop(Arc::from_raw(search));
                    return None;
                }
            }
            Some(Browser {
                cancel,
                _name: name,
            })
        }
    }

    impl Drop for Browser {
        fn drop(&mut self) {
            if let Some(api) = api() {
                // SAFETY: the handle the browse filled in.
                unsafe { (api.browse_cancel)(&*self.cancel) };
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn me() -> Trainer {
        serde_json::from_value(serde_json::json!({
            "id": "0A1B2C3D-0000-4000-8000-00000000ABCD", "name": "Gold", "appearance": "male"
        }))
        .expect("card")
    }

    #[test]
    fn a_txt_record_reads_back_as_the_same_card_and_a_forged_one_does_not() {
        let fields: Vec<(String, String)> = record(&me(), Some("0.1.0"))
            .into_iter()
            .map(|(k, v)| (k.to_string(), v))
            .collect();
        let instance =
            instance_id("0a1b2c3d-0000-4000-8000-00000000abcd._pokeailday-trade._tcp.local");
        assert_eq!(
            trainer(instance, &fields),
            Some((me(), Some("0.1.0".into())))
        );
        // The instance name is the card's ID; a record that claims another is not a trainer.
        assert_eq!(
            trainer("FFFFFFFF-0000-4000-8000-00000000ABCD", &fields),
            None
        );
        let mut bad = fields.clone();
        bad[2].1 = "robot".into();
        assert_eq!(trainer(instance, &bad), None);
        assert_eq!(trainer(instance, &fields[..2]), None);
    }
}
