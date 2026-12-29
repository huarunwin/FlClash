use std::process::{Command, Stdio};

use super::command::{self, ProxyCommand};
use super::{without_wininet_local, Target, PROXY_HOST};

const NETWORKSETUP: &str = "/usr/sbin/networksetup";

pub fn start(target: &Target) -> bool {
    if super::EMBEDDED {
        return owned::apply(target);
    }
    start_services(&network_services(), target, command::spawn)
}

pub fn stop() -> bool {
    if super::EMBEDDED {
        return owned::restore();
    }
    stop_services(&network_services(), command::spawn)
}

fn start_services(
    services: &[String],
    target: &Target,
    mut run: impl FnMut(&ProxyCommand) -> bool,
) -> bool {
    each_service(services, |service| {
        command::run_all(start_commands(service, target), &mut run)
    })
}

fn stop_services(services: &[String], mut run: impl FnMut(&ProxyCommand) -> bool) -> bool {
    each_service(services, |service| {
        command::run_each(stop_commands(service), &mut run)
    })
}

/// A service that refuses does not keep the others from being set.
fn each_service(services: &[String], mut apply: impl FnMut(&str) -> bool) -> bool {
    let mut all = true;
    for service in services {
        all &= apply(service);
    }
    !services.is_empty() && all
}

fn network_services() -> Vec<String> {
    let Ok(output) = Command::new(NETWORKSETUP)
        .arg("-listallnetworkservices")
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
    else {
        return Vec::new();
    };
    if !output.status.success() {
        return Vec::new();
    }
    parse_network_services(&String::from_utf8_lossy(&output.stdout))
}

fn parse_network_services(stdout: &str) -> Vec<String> {
    stdout
        .lines()
        .map(str::trim)
        .filter(|line| !line.is_empty())
        .filter(|line| !line.starts_with('*'))
        .filter(|line| !line.starts_with("An asterisk "))
        .map(str::to_owned)
        .collect()
}

fn networksetup(args: &[&str]) -> ProxyCommand {
    ProxyCommand::new(NETWORKSETUP, args.iter().copied())
}

fn start_commands(service: &str, target: &Target) -> Vec<ProxyCommand> {
    match target {
        Target::Manual {
            port,
            bypass_domain,
        } => manual_commands(service, *port, bypass_domain),
        Target::Pac { url } => vec![
            networksetup(&["-setwebproxystate", service, "off"]),
            networksetup(&["-setsecurewebproxystate", service, "off"]),
            networksetup(&["-setsocksfirewallproxystate", service, "off"]),
            networksetup(&["-setautoproxyurl", service, url]),
            networksetup(&["-setautoproxystate", service, "on"]),
        ],
    }
}

fn manual_commands(service: &str, port: u16, bypass_domain: &[String]) -> Vec<ProxyCommand> {
    let port = port.to_string();
    vec![
        networksetup(&["-setautoproxystate", service, "off"]),
        networksetup(&["-setwebproxy", service, PROXY_HOST, &port]),
        networksetup(&["-setsecurewebproxy", service, PROXY_HOST, &port]),
        networksetup(&["-setsocksfirewallproxy", service, PROXY_HOST, &port]),
        bypass_command(service, bypass_domain),
        networksetup(&["-setwebproxystate", service, "on"]),
        networksetup(&["-setsecurewebproxystate", service, "on"]),
        networksetup(&["-setsocksfirewallproxystate", service, "on"]),
    ]
}

fn stop_commands(service: &str) -> Vec<ProxyCommand> {
    vec![
        networksetup(&["-setautoproxystate", service, "off"]),
        networksetup(&["-setwebproxystate", service, "off"]),
        networksetup(&["-setsecurewebproxystate", service, "off"]),
        networksetup(&["-setsocksfirewallproxystate", service, "off"]),
        bypass_command(service, &[]),
    ]
}

fn bypass_command(service: &str, bypass_domain: &[String]) -> ProxyCommand {
    let mut args = vec!["-setproxybypassdomains", service];
    let domains = without_wininet_local(bypass_domain);
    if domains.is_empty() {
        args.push("Empty");
    } else {
        args.extend(domains);
    }
    networksetup(&args)
}

mod owned {
    use super::*;
    use std::collections::HashMap;
    use std::sync::{LazyLock, Mutex};

    type Snapshot = Vec<String>;
    type Sessions = HashMap<String, (Snapshot, Snapshot)>;
    static SESSIONS: LazyLock<Mutex<Sessions>> = LazyLock::new(|| Mutex::new(HashMap::new()));
    const QUERIES: [&str; 5] = [
        "-getwebproxy",
        "-getsecurewebproxy",
        "-getsocksfirewallproxy",
        "-getautoproxyurl",
        "-getproxybypassdomains",
    ];

    fn snapshot(service: &str) -> Option<Snapshot> {
        QUERIES
            .iter()
            .map(|query| {
                let result = Command::new(NETWORKSETUP)
                    .args([*query, service])
                    .env("LC_ALL", "C")
                    .output()
                    .ok()?;
                if !result.status.success() {
                    return None;
                }
                String::from_utf8(result.stdout).ok()
            })
            .collect()
    }

    fn field<'a>(value: &'a str, prefix: &str) -> Option<&'a str> {
        value
            .lines()
            .find_map(|line| line.strip_prefix(prefix))
            .map(str::trim)
    }

    fn revert(service: &str, original: &[String]) -> Option<Vec<ProxyCommand>> {
        let mut commands = Vec::new();
        for (index, kind) in ["webproxy", "securewebproxy", "socksfirewallproxy"]
            .iter()
            .enumerate()
        {
            let info = &original[index];
            let enabled = field(info, "Enabled:")? == "Yes";
            let server = field(info, "Server:")?;
            let port = field(info, "Port:")?;
            if field(info, "Authenticated Proxy Enabled:") == Some("1") {
                return None;
            }
            if !server.is_empty() && port != "0" {
                commands.push(networksetup(&[
                    &format!("-set{kind}"),
                    service,
                    server,
                    port,
                ]));
            } else if enabled {
                return None;
            }
            commands.push(networksetup(&[
                &format!("-set{kind}state"),
                service,
                if enabled { "on" } else { "off" },
            ]));
        }
        let auto = &original[3];
        let url = field(auto, "URL:")?;
        let enabled = field(auto, "Enabled:")? == "Yes";
        if !url.is_empty() && url != "(null)" {
            commands.push(networksetup(&["-setautoproxyurl", service, url]));
        } else if enabled {
            return None;
        }
        commands.push(networksetup(&[
            "-setautoproxystate",
            service,
            if enabled { "on" } else { "off" },
        ]));
        let domains = original[4]
            .lines()
            .filter(|line| !line.starts_with("There aren't any") && !line.is_empty())
            .map(String::from)
            .collect::<Vec<_>>();
        commands.push(bypass_command(service, &domains));
        Some(commands)
    }

    pub(super) fn apply(target: &Target) -> bool {
        let mut sessions = SESSIONS.lock().unwrap_or_else(|e| e.into_inner());
        each_service(&network_services(), |service| {
            let Some(before) = snapshot(service) else {
                return false;
            };
            let base = sessions
                .get(service)
                .filter(|(_, previous)| previous == &before)
                .map(|(base, _)| base.clone())
                .unwrap_or(before);
            if revert(service, &base).is_none() {
                return false;
            }
            let result = command::run_all(start_commands(service, target), command::spawn);
            let Some(after) = snapshot(service) else {
                return false;
            };
            sessions.insert(service.to_owned(), (base, after));
            result
        })
    }

    pub(super) fn restore() -> bool {
        let mut sessions = SESSIONS.lock().unwrap_or_else(|e| e.into_inner());
        sessions.retain(|service, (before, applied)| {
            let Some(current) = snapshot(service) else {
                return true;
            };
            if current != *applied {
                return false;
            }
            let Some(commands) = revert(service, before) else {
                return true;
            };
            !command::run_each(commands, command::spawn)
        });
        sessions.is_empty()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn filters_the_service_list_header_disabled_services_and_blanks() {
        let services = parse_network_services(
            "An asterisk (*) denotes that a network service is disabled.\n\
             Wi-Fi\n\
             *Thunderbolt Bridge\n\
             USB 10/100/1000 LAN\n\n",
        );
        assert_eq!(services, ["Wi-Fi", "USB 10/100/1000 LAN"]);
    }

    fn services() -> [String; 2] {
        ["Wi-Fi".to_owned(), "USB LAN".to_owned()]
    }

    fn record_failing<'a>(
        ran: &'a mut Vec<String>,
        flag: &'a str,
    ) -> impl FnMut(&ProxyCommand) -> bool + 'a {
        move |command| {
            ran.push(command.args[..2].join(" "));
            command.args[..2] != [flag, "Wi-Fi"]
        }
    }

    fn flags(commands: Vec<ProxyCommand>) -> Vec<String> {
        commands
            .into_iter()
            .map(|command| command.args[..2].join(" "))
            .collect()
    }

    #[test]
    fn a_stop_runs_every_command_of_every_service_past_a_failure() {
        let mut ran = Vec::new();
        let stopped = stop_services(&services(), record_failing(&mut ran, "-setautoproxystate"));
        assert!(!stopped);
        let every = services()
            .iter()
            .flat_map(|service| stop_commands(service))
            .collect();
        assert_eq!(ran, flags(every));
        assert!(stop_services(&services(), |_| true));
    }

    #[test]
    fn a_start_sets_the_next_service_after_one_fails_but_not_the_rest_of_that_one() {
        let target = Target::Manual {
            port: 7890,
            bypass_domain: &[],
        };
        let mut ran = Vec::new();
        let started = start_services(
            &services(),
            &target,
            record_failing(&mut ran, "-setwebproxy"),
        );
        assert!(!started);
        let wifi = ["-setautoproxystate Wi-Fi", "-setwebproxy Wi-Fi"].map(String::from);
        assert_eq!(
            ran,
            [wifi.to_vec(), flags(start_commands("USB LAN", &target))].concat()
        );
    }

    #[test]
    fn no_service_is_a_failure() {
        assert!(!stop_services(&[], |_| panic!("no service to set")));
    }

    #[test]
    fn passes_bypass_domains_as_separate_arguments() {
        let command = bypass_command("Wi-Fi", &["localhost".into(), "*.lan".into()]);
        assert_eq!(
            command.args,
            ["-setproxybypassdomains", "Wi-Fi", "localhost", "*.lan"]
        );
    }

    #[test]
    fn leaves_out_the_wininet_local_entry() {
        let command = bypass_command("Wi-Fi", &["<local>".into(), "*.lan".into()]);
        assert_eq!(command.args, ["-setproxybypassdomains", "Wi-Fi", "*.lan"]);
        assert_eq!(
            bypass_command("Wi-Fi", &["<local>".into()]).args,
            ["-setproxybypassdomains", "Wi-Fi", "Empty"]
        );
    }

    #[test]
    fn uses_empty_when_clearing_bypass_domains() {
        assert_eq!(
            bypass_command("Wi-Fi", &[]).args,
            ["-setproxybypassdomains", "Wi-Fi", "Empty"]
        );
    }

    #[test]
    fn configures_values_before_enabling_proxy_states() {
        let flags: Vec<_> = manual_commands("Wi-Fi", 7890, &[])
            .into_iter()
            .map(|command| command.args[0].clone())
            .collect();
        assert_eq!(
            flags,
            [
                "-setautoproxystate",
                "-setwebproxy",
                "-setsecurewebproxy",
                "-setsocksfirewallproxy",
                "-setproxybypassdomains",
                "-setwebproxystate",
                "-setsecurewebproxystate",
                "-setsocksfirewallproxystate",
            ]
        );
    }

    #[test]
    fn turns_the_manual_proxies_off_before_pointing_at_the_pac_url() {
        let target = Target::Pac {
            url: "http://127.0.0.1:5/flclash.pac?v=0".into(),
        };
        let args: Vec<Vec<String>> = start_commands("Wi-Fi", &target)
            .into_iter()
            .map(|command| command.args)
            .collect();
        assert_eq!(
            args,
            [
                vec!["-setwebproxystate", "Wi-Fi", "off"],
                vec!["-setsecurewebproxystate", "Wi-Fi", "off"],
                vec!["-setsocksfirewallproxystate", "Wi-Fi", "off"],
                vec![
                    "-setautoproxyurl",
                    "Wi-Fi",
                    "http://127.0.0.1:5/flclash.pac?v=0"
                ],
                vec!["-setautoproxystate", "Wi-Fi", "on"],
            ]
        );
    }
}
