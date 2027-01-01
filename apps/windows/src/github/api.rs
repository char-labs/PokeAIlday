//! macOS `GitHubClient` and `GitHubPetPublisher`: device-flow login and refresh without a client secret, the
//! installation check, and the Contents API on `<login>/<login>`.

use super::readme;
use crate::l10n::Language;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::cell::Cell;

const COMMIT_MESSAGE: &str = "chore: update PokeAIlday pet";
/// Refresh a little before the access token's end so a request never starts with a dying token.
const REFRESH_MARGIN: i64 = 60;
const README: &str = "README.md";
type Target = (&'static str, Option<&'static str>);
const PROFILE: Target = (README, None);
const PET: Target = (readme::GIF_PATH, Some(readme::BRANCH));
const MARKER: Target = (".pokeailday", Some(readme::BRANCH));
const SIGNATURE: &str = "PokeAIlday profile pet v1\n";

fn author() -> Value {
    json!({"name":"pokeailday[bot]", "email":"371698300+pokeailday[bot]@users.noreply.github.com"})
}

/// Not `Debug`: its headers carry the token.
pub struct Request {
    pub method: &'static str,
    pub host: &'static str,
    pub path: String,
    /// Each `Name: value`.
    pub headers: Vec<String>,
    pub body: Vec<u8>,
}

pub struct Response {
    pub status: u16,
    pub body: Vec<u8>,
}

/// Where requests go: WinHTTP in the app, a script in tests. None when no answer came.
pub trait Transport {
    fn send(&self, request: &Request) -> Option<Response>;
}

/// An 8-hour access and a 6-month refresh token; expiries in unix seconds.
#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Tokens {
    pub access: String,
    pub access_expiry: i64,
    pub refresh: String,
    pub refresh_expiry: i64,
}

/// A device-flow code the user types at `verification_url`.
#[derive(Clone, PartialEq, Eq)]
pub struct DeviceCode {
    pub device_code: String,
    pub user_code: String,
    pub verification_url: String,
    pub interval: i64,
    pub expiry: i64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    AuthorizationPending,
    SlowDown,
    Expired,
    Denied,
    BadRefreshToken,
    Unauthorized,
    Forbidden,
    NotFound,
    Conflict,
    Http(u16),
    Offline,
    Malformed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    /// The first connection and 지금 반영: the GIF, the README block if missing, and this device as its owner.
    FirstOrManual,
    /// A change of the public pet: the GIF only, and only while no other device connected later.
    Automatic,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Outcome {
    Published,
    Unchanged,
    NeedsReconnect,
    TakenOver,
    NeedsProfileRepo(String),
    NeedsInstall(String),
    Failed(Error),
}

/// A file in the profile repository; GitHub leaves the content out above 1 MB.
struct File {
    content: Option<Vec<u8>>,
    sha: String,
}

pub struct Client<T> {
    pub client_id: String,
    pub transport: T,
    /// Whether the README still showed the GIF at the last publish; None before one.
    pub readme_shows_pet: Cell<Option<bool>>,
}

impl<T: Transport> Client<T> {
    pub fn start_device_login(&self, now: i64) -> Result<DeviceCode, Error> {
        let json = self.oauth("/login/device/code", &[("client_id", &self.client_id)])?;
        let url = text(&json, "verification_uri")?;
        if !url.starts_with("https://github.com/") {
            return Err(Error::Malformed);
        }
        Ok(DeviceCode {
            device_code: text(&json, "device_code")?,
            user_code: text(&json, "user_code")?,
            verification_url: url,
            interval: json["interval"].as_i64().unwrap_or(5).max(1),
            expiry: now + json["expires_in"].as_i64().ok_or(Error::Malformed)?,
        })
    }

    /// One poll for the user's approval: `AuthorizationPending` or `SlowDown` until they decide.
    pub fn poll_token(&self, code: &DeviceCode, now: i64) -> Result<Tokens, Error> {
        self.token(
            &[
                ("client_id", &self.client_id),
                ("device_code", &code.device_code),
                ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
            ],
            now,
        )
    }

    fn refresh(&self, tokens: &Tokens, now: i64) -> Result<Tokens, Error> {
        self.token(
            &[
                ("client_id", &self.client_id),
                ("grant_type", "refresh_token"),
                ("refresh_token", &tokens.refresh),
            ],
            now,
        )
    }

    fn token(&self, form: &[(&str, &str)], now: i64) -> Result<Tokens, Error> {
        let json = self.oauth("/login/oauth/access_token", form)?;
        if !json["error"].is_null() {
            return Err(match json["error"].as_str() {
                Some("authorization_pending") => Error::AuthorizationPending,
                Some("slow_down") => Error::SlowDown,
                Some("expired_token") => Error::Expired,
                Some("access_denied") => Error::Denied,
                Some("bad_refresh_token") => Error::BadRefreshToken,
                _ => Error::Malformed,
            });
        }
        let seconds = |key: &str| json[key].as_i64().ok_or(Error::Malformed);
        Ok(Tokens {
            access: text(&json, "access_token")?,
            access_expiry: now + seconds("expires_in")?,
            refresh: text(&json, "refresh_token")?,
            refresh_expiry: now + seconds("refresh_token_expires_in")?,
        })
    }

    fn oauth(&self, path: &str, form: &[(&str, &str)]) -> Result<Value, Error> {
        let body: Vec<String> = form
            .iter()
            .map(|(k, v)| format!("{k}={}", percent(v)))
            .collect();
        self.json(&Request {
            method: "POST",
            host: "github.com",
            path: path.to_owned(),
            headers: vec![
                "Accept: application/json".into(),
                "Content-Type: application/x-www-form-urlencoded".into(),
            ],
            body: body.join("&").into_bytes(),
        })
    }

    pub fn login(&self, token: &str) -> Result<String, Error> {
        let login = text(&self.api("GET", "/user", token, None)?, "login")?;
        // It becomes part of addresses the app opens.
        let plain = |c: char| c.is_ascii_alphanumeric() || c == '-' || c == '_';
        (!login.is_empty() && login.chars().all(plain))
            .then_some(login)
            .ok_or(Error::Malformed)
    }

    fn repo_exists(&self, token: &str, login: &str) -> Result<bool, Error> {
        match self.api("GET", &format!("/repos/{login}/{login}"), token, None) {
            Ok(_) => Ok(true),
            Err(Error::NotFound) => Ok(false),
            Err(e) => Err(e),
        }
    }

    /// Whether the user installed the app on their profile repository.
    // ponytail: the first 100 installations and 100 repositories of each, as on macOS.
    fn installed(&self, token: &str, login: &str) -> Result<bool, Error> {
        let page = self.api("GET", "/user/installations?per_page=100", token, None)?;
        let ids = page["installations"].as_array().into_iter().flatten();
        for id in ids.filter_map(|i| i["id"].as_i64()) {
            let path = format!("/user/installations/{id}/repositories?per_page=100");
            let page = self.api("GET", &path, token, None)?;
            let mut repos = page["repositories"].as_array().into_iter().flatten();
            let wanted = format!("{login}/{login}");
            if repos.any(|r| {
                r["full_name"]
                    .as_str()
                    .is_some_and(|n| n.eq_ignore_ascii_case(&wanted))
            }) {
                return Ok(true);
            }
        }
        Ok(false)
    }

    // A root commit keeps the user's files out of the pet branch. Never move an existing ref.
    fn pet_branch(
        &self,
        token: &str,
        login: &str,
        create: bool,
        initialize: bool,
    ) -> Result<bool, Error> {
        let repo = format!("/repos/{login}/{login}");
        let metadata = self.api("GET", &repo, token, None)?;
        if text(&metadata, "default_branch")? == readme::BRANCH {
            return Err(Error::Conflict);
        }
        if let Some(file) = self.file(token, login, MARKER)? {
            return if file.content.as_deref() == Some(SIGNATURE.as_bytes()) {
                Ok(true)
            } else {
                Err(Error::Conflict)
            };
        }
        if !create {
            return Ok(false);
        }
        if initialize {
            match self.api("GET", &format!("{repo}/commits/HEAD"), token, None) {
                Err(Error::Conflict) => {
                    self.change("PUT", token, login, PROFILE, Some(b"\n"), None)?
                }
                answer => {
                    answer?;
                }
            }
        }
        let post = |path: &str, body: Value| {
            self.api("POST", &format!("{repo}/git/{path}"), token, Some(&body))
        };
        let tree = post(
            "trees",
            json!({"tree":[{"path":MARKER.0,"mode":"100644","type":"blob","content":SIGNATURE}]}),
        )?;
        let commit = post(
            "commits",
            json!({"message":"chore: initialize PokeAIlday pet branch","author":author(),"tree":text(&tree,"sha")?,"parents":[]}),
        )?;
        match post(
            "refs",
            json!({"ref":format!("refs/heads/{}",readme::BRANCH),"sha":text(&commit,"sha")?}),
        ) {
            Err(Error::Conflict) => {
                if self
                    .file(token, login, MARKER)?
                    .and_then(|f| f.content)
                    .as_deref()
                    != Some(SIGNATURE.as_bytes())
                {
                    return Err(Error::Conflict);
                }
            }
            answer => {
                answer?;
            }
        }
        Ok(true)
    }

    fn file(
        &self,
        token: &str,
        login: &str,
        (path, branch): Target,
    ) -> Result<Option<File>, Error> {
        let mut url = contents(login, path);
        if let Some(branch) = branch {
            url.push_str(&format!("?ref={branch}"));
        }
        let json = match self.api("GET", &url, token, None) {
            Err(Error::NotFound) => return Ok(None),
            answer => answer?,
        };
        let content = if json["encoding"] == "base64" {
            Some(decode_base64(&text(&json, "content")?).ok_or(Error::Malformed)?)
        } else {
            None
        };
        Ok(Some(File {
            content,
            sha: text(&json, "sha")?,
        }))
    }

    fn change(
        &self,
        method: &'static str,
        token: &str,
        login: &str,
        (path, branch): Target,
        content: Option<&[u8]>,
        sha: Option<&str>,
    ) -> Result<(), Error> {
        // The GitHub App's bot, so the app's commits do not count on the user's contribution graph.
        let mut body = json!({
            "message": COMMIT_MESSAGE,
            "author": author(),
        });
        if let Some(branch) = branch {
            body["branch"] = branch.into();
        }
        if let Some(content) = content {
            body["content"] = encode_base64(content).into();
        }
        if let Some(sha) = sha {
            body["sha"] = sha.into();
        }
        self.api(method, &contents(login, path), token, Some(&body))
            .map(|_| ())
    }

    fn api(
        &self,
        method: &'static str,
        path: &str,
        token: &str,
        body: Option<&Value>,
    ) -> Result<Value, Error> {
        self.json(&Request {
            method,
            host: "api.github.com",
            path: path.to_owned(),
            headers: vec![
                "Accept: application/vnd.github+json".into(),
                "X-GitHub-Api-Version: 2022-11-28".into(),
                format!("Authorization: Bearer {token}"),
            ],
            body: body.map(|b| b.to_string().into_bytes()).unwrap_or_default(),
        })
    }

    fn json(&self, request: &Request) -> Result<Value, Error> {
        let response = self.transport.send(request).ok_or(Error::Offline)?;
        match response.status {
            200..300 => Ok(serde_json::from_slice(&response.body).unwrap_or(Value::Null)),
            401 => Err(Error::Unauthorized),
            403 => Err(Error::Forbidden),
            404 => Err(Error::NotFound),
            409 | 422 => Err(Error::Conflict),
            status => Err(Error::Http(status)),
        }
    }

    /// Replaces a file with what `next` makes of the current one (None: leave it), re-reading once on a conflict.
    fn write(
        &self,
        token: &str,
        login: &str,
        path: Target,
        next: impl Fn(Option<&File>) -> Result<Option<Vec<u8>>, Error>,
    ) -> Result<bool, Error> {
        let mut retried = false;
        loop {
            let current = self.file(token, login, path)?;
            let Some(content) = next(current.as_ref())? else {
                return Ok(false);
            };
            let sha = current.as_ref().map(|f| f.sha.as_str());
            // A file over 1 MB comes without its content, so the same GIF is recognised by its blob SHA.
            if sha == Some(blob_sha(&content).as_str()) {
                return Ok(false);
            }
            match self.change("PUT", token, login, path, Some(&content), sha) {
                Err(Error::Conflict) if !retried => retried = true,
                answer => return answer.map(|()| true),
            }
        }
    }

    pub fn publish(
        &self,
        tokens: &mut dyn TokenStore,
        owner: &str,
        gif: &[u8],
        language: Language,
        mode: Mode,
        now: i64,
    ) -> Outcome {
        self.run(tokens, now, &|token, login| {
            let file = self.file(token, login, PROFILE)?;
            let text = file.as_ref().map(readme_text).transpose()?.unwrap_or("");
            if mode == Mode::Automatic {
                if readme::is_owned_by_another(text, owner) {
                    return Ok(Outcome::TakenOver);
                }
                self.readme_shows_pet
                    .set(Some(text.contains(readme::GIF_PATH)));
            }
            self.pet_branch(
                token,
                login,
                true,
                file.is_none() && mode == Mode::FirstOrManual,
            )?;
            let mut changed = self.write(token, login, PET, |_| Ok(Some(gif.to_vec())))?;
            if mode == Mode::FirstOrManual || readme::migrated(text, login).is_some() {
                changed |= self.write(token, login, PROFILE, |current| {
                    let text = current.map(readme_text).transpose()?;
                    if mode == Mode::Automatic
                        && readme::is_owned_by_another(text.unwrap_or(""), owner)
                    {
                        return Ok(None);
                    }
                    let inserted = if mode == Mode::FirstOrManual {
                        readme::inserting(text, language, owner, gif)
                    } else {
                        None
                    };
                    let migrated =
                        readme::migrated(inserted.as_deref().or(text).unwrap_or(""), login);
                    Ok(migrated.or(inserted).map(String::into_bytes))
                })?;
                if mode == Mode::FirstOrManual {
                    self.readme_shows_pet.set(Some(true));
                }
            }
            Ok(if changed {
                Outcome::Published
            } else {
                Outcome::Unchanged
            })
        })
    }

    /// Takes the README block and the GIF off the profile; earlier commits keep them in history.
    pub fn remove(&self, tokens: &mut dyn TokenStore, now: i64) -> Outcome {
        self.run(tokens, now, &|token, login| {
            let mut changed = self.write(token, login, PROFILE, |current| {
                let text = current.map(readme_text).transpose()?;
                Ok(text.and_then(readme::removing).map(String::into_bytes))
            })?;
            let managed = self.pet_branch(token, login, false, false)?;
            for target in [PET, (readme::GIF_PATH, None)] {
                if target == PET && !managed {
                    continue;
                }
                if let Some(gif) = self.file(token, login, target)? {
                    self.change("DELETE", token, login, target, None, Some(&gif.sha))?;
                    changed = true;
                }
            }
            Ok(if changed {
                Outcome::Published
            } else {
                Outcome::Unchanged
            })
        })
    }

    /// Runs `body` with a live token on an installed profile repository, refreshing once on expiry or a 401.
    fn run(&self, store: &mut dyn TokenStore, now: i64, body: Body) -> Outcome {
        let Some(mut current) = store.load() else {
            return Outcome::NeedsReconnect;
        };
        let mut attempt = || {
            let fresh = |old: &Tokens, store: &mut dyn TokenStore| {
                let tokens = self.refresh(old, now)?;
                // GitHub has already retired the old pair, so losing the new one would end the connection.
                if store.save(&tokens) {
                    Ok(tokens)
                } else {
                    Err(Error::Malformed)
                }
            };
            if current.access_expiry < now + REFRESH_MARGIN {
                current = fresh(&current, store)?;
            }
            match self.on_profile(&current.access, body) {
                Err(Error::Unauthorized) => {
                    current = fresh(&current, store)?;
                    self.on_profile(&current.access, body)
                }
                answer => answer,
            }
        };
        match attempt() {
            Ok(outcome) => outcome,
            Err(Error::BadRefreshToken | Error::Unauthorized) => {
                store.delete();
                Outcome::NeedsReconnect
            }
            Err(error) => Outcome::Failed(error),
        }
    }

    fn on_profile(&self, token: &str, body: Body) -> Result<Outcome, Error> {
        let login = self.login(token)?;
        if self.installed(token, &login)? {
            body(token, &login)
        } else if self.repo_exists(token, &login)? {
            Ok(Outcome::NeedsInstall(login))
        } else {
            Ok(Outcome::NeedsProfileRepo(login))
        }
    }
}

type Body<'a> = &'a dyn Fn(&str, &str) -> Result<Outcome, Error>;

/// Where the tokens live; `save` is false when they could not be written.
pub trait TokenStore {
    fn load(&self) -> Option<Tokens>;
    fn save(&mut self, tokens: &Tokens) -> bool;
    fn delete(&mut self);
}

/// The README as text. One GitHub gave no content for (over 1 MB) or that is not UTF-8 is refused: treating it as
/// empty would replace the user's file.
fn readme_text(file: &File) -> Result<&str, Error> {
    let bytes = file.content.as_deref().ok_or(Error::Malformed)?;
    std::str::from_utf8(bytes).map_err(|_| Error::Malformed)
}

fn contents(login: &str, path: &str) -> String {
    format!("/repos/{login}/{login}/contents/{path}")
}

fn text(json: &Value, key: &str) -> Result<String, Error> {
    json[key]
        .as_str()
        .map(str::to_owned)
        .ok_or(Error::Malformed)
}

fn percent(value: &str) -> String {
    let mut out = String::new();
    for b in value.bytes() {
        if b.is_ascii_alphanumeric() || b"-._~".contains(&b) {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

const ALPHABET: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

fn encode_base64(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let at = |i: usize| u32::from(chunk.get(i).copied().unwrap_or(0));
        let group = at(0) << 16 | at(1) << 8 | at(2);
        for i in 0..4 {
            out.push(if i <= chunk.len() {
                ALPHABET[(group >> (18 - 6 * i) & 63) as usize] as char
            } else {
                '='
            });
        }
    }
    out
}

/// Base64 with GitHub's line breaks.
fn decode_base64(text: &str) -> Option<Vec<u8>> {
    let mut out = Vec::with_capacity(text.len() / 4 * 3);
    let (mut group, mut bits) = (0u32, 0);
    for b in text.bytes().filter(|b| !b.is_ascii_whitespace()) {
        if b == b'=' {
            break;
        }
        group = group << 6 | ALPHABET.iter().position(|a| *a == b)? as u32;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((group >> bits) as u8);
            group &= (1 << bits) - 1;
        }
    }
    Some(out)
}

/// The SHA Git gives a file with these bytes.
fn blob_sha(content: &[u8]) -> String {
    let mut data = format!("blob {}\0", content.len()).into_bytes();
    data.extend_from_slice(content);
    sha1(data)
}

/// SHA-1 (RFC 3174), only to name Git blobs.
fn sha1(mut data: Vec<u8>) -> String {
    let bits = data.len() as u64 * 8;
    data.push(0x80);
    data.resize(data.len().next_multiple_of(64), 0);
    if data.len() as u64 * 8 < bits + 8 + 64 {
        data.resize(data.len() + 64, 0);
    }
    let end = data.len();
    data[end - 8..].copy_from_slice(&bits.to_be_bytes());
    let mut h = [
        0x6745_2301u32,
        0xEFCD_AB89,
        0x98BA_DCFE,
        0x1032_5476,
        0xC3D2_E1F0,
    ];
    let mut w = [0u32; 80];
    for block in data.as_chunks::<64>().0 {
        for (word, bytes) in w.iter_mut().zip(block.as_chunks::<4>().0) {
            *word = u32::from_be_bytes(*bytes);
        }
        for i in 16..80 {
            w[i] = (w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]).rotate_left(1);
        }
        let [mut a, mut b, mut c, mut d, mut e] = h;
        for (i, word) in w.iter().enumerate() {
            let (f, k) = match i {
                0..20 => (b & c | !b & d, 0x5A82_7999),
                20..40 => (b ^ c ^ d, 0x6ED9_EBA1),
                40..60 => (b & c | b & d | c & d, 0x8F1B_BCDC),
                _ => (b ^ c ^ d, 0xCA62_C1D6u32),
            };
            let next = a
                .rotate_left(5)
                .wrapping_add(f)
                .wrapping_add(e)
                .wrapping_add(k)
                .wrapping_add(*word);
            (e, d, c, b, a) = (d, c, b.rotate_left(30), a, next);
        }
        for (total, value) in h.iter_mut().zip([a, b, c, d, e]) {
            *total = total.wrapping_add(value);
        }
    }
    h.iter().map(|v| format!("{v:08x}")).collect()
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use std::cell::RefCell;
    use std::collections::BTreeMap;

    /// A small GitHub: one account whose profile repository holds `files`.
    pub struct Fake {
        pub files: RefCell<BTreeMap<String, Vec<u8>>>,
        pub sent: RefCell<Vec<String>>,
        /// Answers the token endpoint, in order.
        pub token: RefCell<Vec<Value>>,
        pub installed: RefCell<bool>,
        pub repo: bool,
        pub branch: Cell<bool>,
        pub unmanaged: bool,
        pub readme_protected: Cell<bool>,
        pub empty: bool,
        pub offline: RefCell<bool>,
        pub valid: RefCell<String>,
        pub conflicts: RefCell<u32>,
    }

    impl Default for Fake {
        fn default() -> Fake {
            Fake {
                files: RefCell::default(),
                sent: RefCell::default(),
                token: RefCell::default(),
                installed: RefCell::new(true),
                repo: true,
                branch: Cell::new(true),
                unmanaged: false,
                readme_protected: Cell::new(false),
                empty: false,
                offline: RefCell::new(false),
                valid: RefCell::new("a1".into()),
                conflicts: RefCell::new(0),
            }
        }
    }

    pub fn granted(n: u32) -> Value {
        json!({"access_token": format!("a{n}"), "expires_in": 28800, "refresh_token": format!("r{n}"),
               "refresh_token_expires_in": 15_897_600})
    }

    impl Transport for &Fake {
        fn send(&self, r: &Request) -> Option<Response> {
            if *self.offline.borrow() {
                return None;
            }
            self.sent
                .borrow_mut()
                .push(format!("{} {}", r.method, r.path));
            let ok = |v: Value| {
                Some(Response {
                    status: 200,
                    body: v.to_string().into_bytes(),
                })
            };
            let fail = |status| {
                Some(Response {
                    status,
                    body: Vec::new(),
                })
            };
            if r.host == "github.com" {
                return if r.path == "/login/device/code" {
                    ok(
                        json!({"device_code": "d", "user_code": "ABCD-1234", "interval": 5, "expires_in": 900,
                              "verification_uri": "https://github.com/login/device"}),
                    )
                } else {
                    ok(self.token.borrow_mut().remove(0))
                };
            }
            if !r
                .headers
                .contains(&format!("Authorization: Bearer {}", self.valid.borrow()))
            {
                return fail(401);
            }
            match r.path.as_str() {
                "/user" => ok(json!({"login": "me"})),
                "/user/installations?per_page=100" => ok(json!({"installations": [{"id": 7}]})),
                "/user/installations/7/repositories?per_page=100" => {
                    let name = if *self.installed.borrow() {
                        "Me/me"
                    } else {
                        "me/x"
                    };
                    ok(json!({"repositories": [{"full_name": name}]}))
                }
                "/repos/me/me/commits/HEAD" if self.empty => fail(409),
                "/repos/me/me/commits/HEAD" => ok(json!({})),
                "/repos/me/me/git/trees" => ok(json!({"sha":"tree"})),
                "/repos/me/me/git/commits" => ok(json!({"sha":"commit"})),
                "/repos/me/me/git/refs" => {
                    if self.branch.replace(true) {
                        return fail(422);
                    }
                    ok(json!({}))
                }
                "/repos/me/me/contents/.pokeailday?ref=pokeailday" => {
                    if !self.branch.get() || self.unmanaged {
                        return fail(404);
                    }
                    ok(
                        json!({"sha":"marker","encoding":"base64","content":encode_base64(SIGNATURE.as_bytes())}),
                    )
                }
                "/repos/me/me" => {
                    if self.repo {
                        ok(json!({"default_branch":"main"}))
                    } else {
                        fail(404)
                    }
                }
                path => {
                    let path = path.strip_prefix("/repos/me/me/contents/")?;
                    if r.method == "GET" && path == readme::GIF_PATH {
                        return fail(404);
                    }
                    let name = path
                        .strip_suffix("?ref=pokeailday")
                        .unwrap_or(path)
                        .to_owned();
                    let mut files = self.files.borrow_mut();
                    let sha = files.get(&name).map(|c| blob_sha(c));
                    if r.method == "GET" {
                        let Some(content) = files.get(&name) else {
                            return fail(404);
                        };
                        return if content.len() > 1_000_000 {
                            ok(json!({"sha": sha, "encoding": "none", "content": ""}))
                        } else {
                            ok(
                                json!({"sha": sha, "encoding": "base64", "content": encode_base64(content)}),
                            )
                        };
                    }
                    let body: Value = serde_json::from_slice(&r.body).ok()?;
                    assert_eq!(
                        body["branch"].as_str(),
                        if name == README {
                            None
                        } else {
                            Some(readme::BRANCH)
                        }
                    );
                    if name == README && self.readme_protected.get() {
                        return fail(403);
                    }
                    assert_eq!(body["message"], COMMIT_MESSAGE);
                    if *self.conflicts.borrow() > 0 {
                        *self.conflicts.borrow_mut() -= 1;
                        return fail(409);
                    }
                    if body["sha"].as_str() != sha.as_deref() {
                        return fail(422);
                    }
                    if r.method == "DELETE" {
                        files.remove(&name);
                    } else {
                        files.insert(name, decode_base64(body["content"].as_str()?)?);
                    }
                    ok(json!({}))
                }
            }
        }
    }

    #[derive(Default)]
    pub struct Memory(pub Option<Tokens>);

    impl TokenStore for Memory {
        fn load(&self) -> Option<Tokens> {
            self.0.clone()
        }
        fn save(&mut self, tokens: &Tokens) -> bool {
            self.0 = Some(tokens.clone());
            true
        }
        fn delete(&mut self) {
            self.0 = None;
        }
    }

    pub fn tokens(n: u32, expiry: i64) -> Memory {
        Memory(Some(Tokens {
            access: format!("a{n}"),
            access_expiry: expiry,
            refresh: format!("r{n}"),
            refresh_expiry: 1_000_000,
        }))
    }

    const GIF: &[u8] = b"GIF89a\x80\x02\x8e\x00picture";
    const KO: Language = Language::Korean;

    fn client(fake: &Fake) -> Client<&Fake> {
        Client {
            client_id: "id".into(),
            transport: fake,
            readme_shows_pet: Default::default(),
        }
    }

    #[test]
    fn hashes_and_base64_match_git_and_github() {
        assert_eq!(blob_sha(b""), "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391");
        assert_eq!(
            blob_sha(b"hello\n"),
            "ce013625030ba8dba906f756967f9e9ca394464a"
        );
        assert_eq!(
            sha1(b"abc".to_vec()),
            "a9993e364706816aba3e25717850c26c9cd0d89d"
        );
        assert_eq!(
            sha1(b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".to_vec()),
            "84983e441c3bd26ebaae4aa1f95129e5e54670f1"
        );
        assert_eq!(encode_base64(b"ab"), "YWI=");
        // Every padding length.
        for n in 0..70u8 {
            let data: Vec<u8> = (0..n).map(|i| i.wrapping_mul(37)).collect();
            assert_eq!(decode_base64(&encode_base64(&data)), Some(data));
        }
        assert_eq!(decode_base64("YW\nI=\n"), Some(b"ab".to_vec()));
        assert_eq!(decode_base64("*"), None);
    }

    #[test]
    fn the_first_publish_adds_the_gif_and_the_block_once() {
        let fake = Fake::default();
        fake.files
            .borrow_mut()
            .insert(README.into(), b"# Hi".to_vec());
        let (c, mut store) = (client(&fake), tokens(1, 10_000));
        let publish = |store: &mut Memory, mode| c.publish(store, "m1", GIF, KO, mode, 0);
        assert_eq!(publish(&mut store, Mode::FirstOrManual), Outcome::Published);
        assert_eq!(fake.files.borrow()[readme::GIF_PATH], GIF);
        assert!(fake.files.borrow()[README].ends_with(b"\n\n# Hi"));
        assert_eq!(publish(&mut store, Mode::FirstOrManual), Outcome::Unchanged);
        // An automatic update never puts a removed block back.
        fake.files
            .borrow_mut()
            .insert(README.into(), b"# Hi".to_vec());
        let other = b"GIF89a\x80\x02\x8e\x00other";
        assert_eq!(
            c.publish(&mut store, "m1", other, KO, Mode::Automatic, 0),
            Outcome::Published
        );
        assert_eq!(fake.files.borrow()[README], b"# Hi");
        assert_eq!(c.remove(&mut store, 0), Outcome::Published);
        assert!(!fake.files.borrow().contains_key(readme::GIF_PATH));
        assert_eq!(c.remove(&mut store, 0), Outcome::Unchanged);
    }

    #[test]
    fn migrates_once_without_touching_custom_layout() {
        let fake = Fake::default();
        fake.branch.set(false);
        let (c, mut store) = (client(&fake), tokens(1, 10_000));
        let old = readme::inserting(Some("outside ./pokeailday-pet.gif"), KO, "m1", GIF)
            .unwrap()
            .replace("center", "left");
        fake.files
            .borrow_mut()
            .insert(README.into(), old.as_bytes().to_vec());
        let publish =
            |store: &mut Memory, gif: &[u8]| c.publish(store, "m1", gif, KO, Mode::Automatic, 0);
        assert_eq!(publish(&mut store, GIF), Outcome::Published);
        assert_eq!(
            fake.files.borrow()[README],
            old.replace(
                "src=\"./",
                "src=\"https://raw.githubusercontent.com/me/me/refs/heads/pokeailday/"
            )
            .as_bytes()
        );
        assert_eq!(publish(&mut store, GIF), Outcome::Unchanged);
        assert_eq!(publish(&mut store, b"other"), Outcome::Published);
        assert_eq!(
            fake.sent
                .borrow()
                .iter()
                .filter(|s| s.as_str() == "PUT /repos/me/me/contents/README.md")
                .count(),
            1
        );
    }

    #[test]
    fn migration_resumes_after_a_protected_readme_without_rewriting_the_gif() {
        let fake = Fake::default();
        let (c, mut store) = (client(&fake), tokens(1, 10_000));
        let old = readme::inserting(None, KO, "m1", GIF).unwrap();
        fake.files
            .borrow_mut()
            .insert(README.into(), old.as_bytes().to_vec());
        fake.readme_protected.set(true);
        let publish = |store: &mut Memory| c.publish(store, "m1", GIF, KO, Mode::Automatic, 0);
        assert_eq!(publish(&mut store), Outcome::Failed(Error::Forbidden));
        assert_eq!(fake.files.borrow()[README], old.as_bytes());
        fake.readme_protected.set(false);
        fake.sent.borrow_mut().clear();
        assert_eq!(publish(&mut store), Outcome::Published);
        assert!(
            fake.sent
                .borrow()
                .iter()
                .all(|r| !r.starts_with("PUT") || r.ends_with(README))
        );
    }

    #[test]
    fn empty_repository_is_initialized_before_creating_a_ref() {
        let fake = Fake {
            empty: true,
            branch: Cell::new(false),
            ..Fake::default()
        };
        let (c, mut store) = (client(&fake), tokens(1, 10_000));
        assert_eq!(
            c.publish(&mut store, "m1", GIF, KO, Mode::FirstOrManual, 0),
            Outcome::Published
        );
        let sent = fake.sent.borrow();
        assert_eq!(
            sent.iter().find(|r| !r.starts_with("GET")).unwrap(),
            "PUT /repos/me/me/contents/README.md"
        );
        assert!(fake.branch.get());
        assert!(
            String::from_utf8_lossy(&fake.files.borrow()[README])
                .contains("/refs/heads/pokeailday/")
        );
    }

    #[test]
    fn an_unmanaged_branch_is_never_overwritten() {
        let fake = Fake {
            unmanaged: true,
            ..Fake::default()
        };
        let (c, mut store) = (client(&fake), tokens(1, 10_000));
        assert_eq!(
            c.publish(&mut store, "m1", GIF, KO, Mode::FirstOrManual, 0),
            Outcome::Failed(Error::Conflict)
        );
        assert!(fake.files.borrow().is_empty());
    }

    #[test]
    fn another_device_stops_automatic_updates() {
        let fake = Fake::default();
        let (c, mut store) = (client(&fake), tokens(1, 10_000));
        c.publish(&mut store, "mac", GIF, KO, Mode::FirstOrManual, 0);
        fake.sent.borrow_mut().clear();
        let auto = c.publish(&mut store, "pc", b"new", KO, Mode::Automatic, 0);
        assert_eq!(auto, Outcome::TakenOver);
        assert!(fake.sent.borrow().iter().all(|r| r.starts_with("GET")));
    }

    /// GitHub leaves out the content of a README over 1 MB: it must not be replaced by the block alone.
    #[test]
    fn an_unreadable_readme_is_left_alone() {
        for content in [vec![b'x'; 1_000_001], vec![0xFF, 0xFE, 0x41]] {
            let fake = Fake::default();
            fake.files
                .borrow_mut()
                .insert(README.into(), content.clone());
            let (c, mut store) = (client(&fake), tokens(1, 10_000));
            assert_eq!(
                c.publish(&mut store, "m1", GIF, KO, Mode::FirstOrManual, 0),
                Outcome::Failed(Error::Malformed)
            );
            assert_eq!(c.remove(&mut store, 0), Outcome::Failed(Error::Malformed));
            assert!(fake.files.borrow()[README] == content);
        }
    }

    #[test]
    fn a_large_gif_is_recognised_by_its_sha_and_a_conflict_is_retried_once() {
        let fake = Fake::default();
        let big = vec![7; 1_500_000];
        let (c, mut store) = (client(&fake), tokens(1, 10_000));
        let publish =
            |store: &mut Memory, gif: &[u8]| c.publish(store, "m1", gif, KO, Mode::Automatic, 0);
        *fake.conflicts.borrow_mut() = 1;
        assert_eq!(publish(&mut store, &big), Outcome::Published);
        assert_eq!(publish(&mut store, &big), Outcome::Unchanged);
        *fake.conflicts.borrow_mut() = 2;
        assert_eq!(publish(&mut store, GIF), Outcome::Failed(Error::Conflict));
    }

    #[test]
    fn tokens_refresh_on_expiry_and_on_a_401() {
        for expiry in [30, 10_000] {
            let fake = Fake::default();
            *fake.valid.borrow_mut() = "a2".into();
            fake.token.borrow_mut().push(granted(2));
            let mut store = tokens(1, expiry);
            let done = client(&fake).publish(&mut store, "m1", GIF, KO, Mode::Automatic, 0);
            assert_eq!(done, Outcome::Published);
            assert_eq!(store.0.map(|t| t.refresh), Some("r2".into()));
        }
        let fake = Fake::default();
        fake.token
            .borrow_mut()
            .push(json!({"error": "bad_refresh_token"}));
        let mut store = tokens(1, 0);
        let done = client(&fake).publish(&mut store, "m1", GIF, KO, Mode::Automatic, 0);
        assert_eq!(done, Outcome::NeedsReconnect);
        assert!(store.0.is_none());
    }

    #[test]
    fn a_missing_repository_or_installation_is_told_apart() {
        let mut fake = Fake::default();
        *fake.installed.borrow_mut() = false;
        let mut store = tokens(1, 10_000);
        assert_eq!(
            client(&fake).remove(&mut store, 0),
            Outcome::NeedsInstall("me".into())
        );
        fake.repo = false;
        assert_eq!(
            client(&fake).remove(&mut store, 0),
            Outcome::NeedsProfileRepo("me".into())
        );
    }

    #[test]
    fn the_device_flow_reads_each_answer() {
        let fake = Fake::default();
        let c = client(&fake);
        let code = c.start_device_login(100).ok().unwrap();
        assert_eq!((code.user_code.as_str(), code.expiry), ("ABCD-1234", 1000));
        for (answer, error) in [
            ("authorization_pending", Error::AuthorizationPending),
            ("slow_down", Error::SlowDown),
            ("expired_token", Error::Expired),
            ("access_denied", Error::Denied),
            ("something", Error::Malformed),
        ] {
            fake.token.borrow_mut().push(json!({"error": answer}));
            assert_eq!(c.poll_token(&code, 0).err(), Some(error));
        }
        fake.token.borrow_mut().push(granted(1));
        assert_eq!(c.poll_token(&code, 5).ok().unwrap().access_expiry, 28805);
        assert_eq!(percent("urn:a b"), "urn%3Aa%20b");
    }
}
