use axum_server::tls_rustls::RustlsConfig;
use sha2::{Digest, Sha256};
use std::{
    fs,
    io::{self, Write},
    path::Path,
};

fn identity(path: &Path) -> io::Result<(Vec<u8>, Vec<u8>)> {
    match fs::read(path) {
        Ok(data) => serde_json::from_slice(&data).map_err(io::Error::other),
        Err(e) if e.kind() == io::ErrorKind::NotFound => {
            let pair = rcgen::generate_simple_self_signed(vec!["open-remote.local".into()])
                .map_err(io::Error::other)?;
            let id = (pair.cert.der().to_vec(), pair.key_pair.serialize_der());
            let mut opts = fs::OpenOptions::new();
            opts.write(true).create_new(true);
            #[cfg(unix)]
            std::os::unix::fs::OpenOptionsExt::mode(&mut opts, 0o600);
            let mut file = opts.open(path)?;
            file.write_all(&serde_json::to_vec(&id)?)?;
            file.sync_all()?;
            Ok(id)
        }
        Err(e) => Err(e),
    }
}

pub async fn load(dir: &Path) -> io::Result<(RustlsConfig, String)> {
    if !dir.is_absolute() {
        return Err(io::Error::other("Kein Benutzerprofil"));
    }
    fs::create_dir_all(dir)?;
    let (cert, key) = identity(&dir.join("identity.json"))?;
    let hash = format!("{:x}", Sha256::digest(&cert));
    let config = RustlsConfig::from_der(vec![cert], key).await?;
    Ok((config, hash))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn stable_identity_fail_closed() {
        let path = std::env::temp_dir().join(crate::auth::random_hex());
        let first = identity(&path).unwrap();
        assert_eq!(identity(&path).unwrap(), first);
        fs::write(&path, b"invalid").unwrap();
        assert!(identity(&path).is_err());
        fs::remove_file(path).unwrap();
    }
}
