// SPDX-License-Identifier: AGPL-3.0-or-later
//! Local selection identities. Reading sysfs never opens or claims an interface.
use super::PlankTangentChoice;
use crate::tangent::element::Panels;
use ring::digest::{Context, SHA256};
use std::{collections::BTreeMap, fs, io, path::Path};

pub(super) type Key = [u8; 32];

pub(super) struct Panel {
    pub product: u16,
    port: String,
    knob: bool,
    pub(super) by_port: Key,
    by_serial: Option<Key>,
    unique_serial: bool,
}

impl Panel {
    pub(super) fn preferred(&self) -> Key {
        self.by_serial
            .filter(|_| self.unique_serial)
            .unwrap_or(self.by_port)
    }

    pub fn selected(&self, keys: &BTreeMap<Key, fs::File>) -> bool {
        keys.contains_key(&self.by_port) || keys.contains_key(&self.preferred())
    }

    pub fn choice(&self) -> PlankTangentChoice {
        let mut port = [0; 32];
        port[..self.port.len()].copy_from_slice(self.port.as_bytes());
        PlankTangentChoice {
            key: self.preferred(),
            port_key: self.by_port,
            product: self.product,
            knob: self.knob.into(),
            port,
        }
    }
}

fn digest(product: u16, serial: &[u8], location: &[u8]) -> Key {
    let mut hash = Context::new(&SHA256);
    hash.update(b"PLANK local Tangent selection v1\0");
    hash.update(&product.to_be_bytes());
    hash.update(serial);
    hash.update(&[0]);
    hash.update(location);
    hash.finish().as_ref().try_into().unwrap()
}

fn read_panel(path: &Path) -> Option<(u32, Panel)> {
    let port = path.file_name()?.to_str()?;
    let (bus, chain) = port.split_once('-')?;
    if port.len() >= 32
        || chain.is_empty()
        || !chain.bytes().all(|b| b.is_ascii_digit() || b == b'.')
    {
        return None;
    }
    let bus: u8 = bus.parse().ok()?;
    let attr = |name: &str| fs::read_to_string(path.join(name)).ok();
    let vendor = u16::from_str_radix(attr("idVendor")?.trim(), 16).ok()?;
    let product = u16::from_str_radix(attr("idProduct")?.trim(), 16).ok()?;
    if !Panels::Element.allows(vendor, product) {
        return None;
    }
    let address: u8 = attr("devnum")?.trim().parse().ok()?;
    let serial = attr("serial").unwrap_or_default();
    let serial = serial.trim().as_bytes();
    let canonical = path.canonicalize().ok()?;
    let root_hub = format!("usb{bus}");
    let controller = canonical
        .ancestors()
        .find(|p| p.file_name().is_some_and(|n| n == root_hub.as_str()))?
        .parent()?;
    // Bus and device numbers can change on reboot/replug. The host controller
    // and downstream port chain identify the physical connector across both.
    use std::os::unix::ffi::OsStrExt;
    let location = controller.join(chain);
    let by_port = digest(product, serial, location.as_os_str().as_bytes());
    let by_serial = (!serial.is_empty()).then(|| digest(product, serial, &[]));
    let knob = product == 0xfa1a
        && attr("product").is_some_and(|v| v.to_ascii_lowercase().contains("knobx1"));
    Some((
        (u32::from(bus) << 16) | u32::from(address),
        Panel {
            product,
            port: port.to_owned(),
            knob,
            by_port,
            by_serial,
            unique_serial: false,
        },
    ))
}

pub(super) fn scan(root: &Path) -> io::Result<BTreeMap<u32, Panel>> {
    let mut panels = BTreeMap::new();
    let mut counts = BTreeMap::new();
    for entry in fs::read_dir(root)? {
        if let Some((address, panel)) = entry.ok().and_then(|e| read_panel(&e.path())) {
            if let Some(serial) = panel.by_serial {
                *counts.entry(serial).or_insert(0usize) += 1;
            }
            panels.insert(address, panel);
        }
    }
    for panel in panels.values_mut() {
        panel.unique_serial = panel
            .by_serial
            .is_some_and(|id| counts.get(&id) == Some(&1));
    }
    Ok(panels)
}

pub(super) const SYSFS_USB: &str = "/sys/bus/usb/devices";

#[cfg(test)]
mod tests {
    use super::*;
    use std::{os::unix::fs::symlink, time::SystemTime};

    #[test]
    fn selection_survives_renumbering_and_distinguishes_same_model_panels() {
        let temp = std::env::temp_dir().join(format!(
            "plank-panel-inventory-{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(SystemTime::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let bus = temp.join("devices");
        let hub = temp.join("pci-controller/usb4");
        fs::create_dir_all(&hub).unwrap();
        fs::create_dir(&bus).unwrap();
        let add = |port: &str, address: &str, vid: &str, pid: &str, serial: &str| {
            let physical = hub.join(port);
            fs::create_dir(&physical).unwrap();
            for (name, value) in [
                ("idVendor", vid),
                ("idProduct", pid),
                ("devnum", address),
                ("serial", serial),
            ] {
                fs::write(physical.join(name), value).unwrap();
            }
            symlink(&physical, bus.join(port)).unwrap();
        };
        add("4-1", "10", "04d8", "fa1a", "fixture-a");
        add("4-2", "11", "04d8", "fa1a", "fixture-b");
        add("4-3", "12", "04d8", "fa1c", "");
        add("4-4", "13", "056a", "0315", "wacom");
        add("4-5", "14", "04d8", "ffff", "unrelated");
        let first = scan(&bus).unwrap();
        assert_eq!(first.len(), 3);
        let a = &first[&0x4000a];
        let b = &first[&0x4000b];
        assert_ne!(a.preferred(), b.preferred());
        assert_eq!(first[&0x4000c].preferred(), first[&0x4000c].by_port);
        let selected = BTreeMap::from([(a.preferred(), fs::File::open("/dev/null").unwrap())]);
        assert!(a.selected(&selected) && !b.selected(&selected));
        fs::write(hub.join("4-1/devnum"), "51").unwrap();
        assert!(scan(&bus).unwrap()[&0x40033].selected(&selected));
        fs::write(hub.join("4-2/serial"), "fixture-a").unwrap();
        let twins = scan(&bus).unwrap();
        assert!(!twins[&0x40033].selected(&selected) && !twins[&0x4000b].selected(&selected));
        let port = twins[&0x40033].preferred();
        let selected_port = BTreeMap::from([(port, fs::File::open("/dev/null").unwrap())]);
        assert!(
            twins[&0x40033].selected(&selected_port) && !twins[&0x4000b].selected(&selected_port)
        );
        fs::remove_file(bus.join("4-2")).unwrap();
        assert!(scan(&bus).unwrap()[&0x40033].selected(&selected_port));
        // Moving the uniquely identified device to a different port preserves its serial key.
        fs::remove_file(bus.join("4-1")).unwrap();
        add("4-6", "52", "04d8", "fa1a", "fixture-a");
        let moved = scan(&bus).unwrap();
        assert!(moved[&0x40034].selected(&selected));
        assert!(!moved[&0x40034].selected(&selected_port));
        // An overlapping port-based bookmark cannot claim the same physical panel
        // while a serial-based logical session survives a QUIC reconnect.
        use super::super::{PanelLeases, claim_client_lease};
        use std::os::unix::fs::PermissionsExt;
        let runtime = temp.join("runtime");
        fs::create_dir(&runtime).unwrap();
        fs::set_permissions(&runtime, fs::Permissions::from_mode(0o700)).unwrap();
        let moved_panel = &moved[&0x40034];
        let leases = PanelLeases {
            _session_guard: claim_client_lease(&runtime, None).unwrap(),
            directory: runtime.clone(),
            physical: std::sync::Mutex::default(),
            panels: BTreeMap::from([(
                moved_panel.preferred(),
                claim_client_lease(&runtime, Some(&moved_panel.preferred())).unwrap(),
            )]),
        };
        assert!(leases.claim_physical(moved_panel));
        assert!(leases.claim_physical(moved_panel));
        assert!(claim_client_lease(&runtime, Some(&moved_panel.by_port)).is_err());
        assert!(!leases.claim_physical(&moved[&0x4000c]));
        drop(leases);
        drop(claim_client_lease(&runtime, Some(&moved_panel.by_port)).unwrap());
        fs::remove_dir_all(temp).unwrap();
    }
}
