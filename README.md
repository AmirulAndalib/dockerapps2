# dockerapps

A self-hosted homelab kept as code. One folder per service, each with its own
Docker Compose file, plus the systemd units and helper scripts that run my home
server. Configuration and live data stay off git. Only the recipes to rebuild
everything live here.

More than fifty services run from this repo today. They cover media, downloads,
file storage, home automation, networking, security, and monitoring. The whole
thing rebuilds from a fresh operating system in an evening, and that property is
the point of the repo.

## How this started

This started in 2021 on a Raspberry Pi 4B. That Pi was my first homelab. I
flashed a card, sat the board next to the router, and started with AdGuard and a
couple of small containers to clean up DNS for the whole house. Self-hosting
pulled me in fast. I kept adding things, a torrent client here, a dashboard
there, a media server to test.

Then I hit the wall every Pi owner hits. Four gigabytes of memory and an ARM
board only stretch so far. A media stack with transcoding, a full Arr suite, and
a database or two won't sit on a Pi 4B at once. Some images had no ARM build at
all. A microSD card is slow and wears out. I'd outgrown the hardware inside a few
months.

So I moved the whole idea onto a proper x86 machine with real memory and real
disks, and the homelab took its current shape there. The Pi taught me the
patterns. The bigger box let me run them for real.

In 2023 I moved the setup into a private GitHub repository. The reasons were
plain. I wanted version history so I knew what changed and when. I wanted an
off-machine backup so a dead disk wouldn't wipe out months of tuning. I wanted to
roll back a bad change in seconds instead of guessing. Plain files in git gave me
all three at once.

I kept the repository private on purpose. The compose files carry hostnames,
internal IP ranges, and the shape of my network. None of that belongs in public.
Private git still gave me the history, the backup, and the rollback, without
handing a map of my network to strangers.

Since then the repo has grown from a handful of stacks to the full set you see
now. It's survived several rebuilds. When a disk failed once, I reinstalled the
operating system, cloned this repo, restored the config folders from backup, and
had the whole stack running again the same evening. That night is the reason this
repo exists in the shape it does.

## Architecture at a glance

The design goal is simple. Any single service should be easy to read, easy to
change, and impossible to break by touching a different service. The whole host
should rebuild from git plus a config backup, with no hidden state on the box.

Four ideas hold that together:

- One Compose file per service, so the blast radius of a mistake stays at one
  service.
- One systemd unit per service, so the host owns start order, restart, and boot
  timing instead of a fragile all-in-one file.
- One shared Docker network with fixed addresses, so the reverse proxy always
  finds each service at the same place.
- Config and data kept out of git and backed up to GitHub Releases, so the code
  history stays small and readable while the state stays versioned elsewhere.

## Repository layout

    dockerapps/
      <service>/
        docker-compose.yml     # the service definition
        .env.example           # where the service needs secrets
      services/
        docker-<service>.service   # a systemd unit per service
        config-backup.service      # packs and uploads config
        config-backup.timer        # runs the backup on a schedule
      scripts/
        backup-configs-to-release.sh
        kometa-autotrigger.sh
        qbitmanage-clean-trash-hardlinks.sh
        update-traefik-plugins.sh
        ...
      .gitignore               # keeps configs, data, and secrets out of git

Each top-level folder is one service. Open it and you read a short focused file,
not one giant file with fifty services fighting for attention.

## Networking model

All services join one external Docker network called nginx-network, carved out of
the 172.18.100.0/24 range. Each service pins a fixed IPv4 address on that network.
A container that keeps the same address across restarts and rebuilds means the
reverse proxy never loses track of it, and a proxy host set once keeps working.

Create the network before you start anything that uses it:

    docker network create --subnet 172.18.100.0/24 nginx-network

Nginx Proxy Manager is the internal front door. Every service sits behind it, so
you reach apps by name over TLS instead of by juggling ports. For anything that
faces the public internet, Pangolin sits at the edge and fronts Traefik with
CrowdSec filtering ahead of the raw host. AdGuard Home handles DNS for the LAN and
blocks ads and trackers network-wide. WireGuard through wg-easy gives me a private
route back into the network when I'm away from home, so nothing internal needs a
public port.

## Service lifecycle with systemd

Docker restart policies bring a container back, but they don't order a stack or
wait for the host to settle after boot. systemd does both. Each service ships a
docker-<service>.service unit that sets its working directory to the service
folder, waits for Docker, brings the stack up with docker compose, and restarts
on failure with a short delay.

Install and enable one like this:

    sudo cp services/docker-beszel.service /etc/systemd/system/
    sudo systemctl daemon-reload
    sudo systemctl enable --now docker-beszel

A separate config-backup.timer runs on a schedule and calls a unit that packs the
config folders and pushes them to GitHub Releases. The host owns the whole
lifecycle, so a reboot brings the entire homelab back in the right order without a
single manual step.

## The stack

Media library and requests. Plex serves the library. Sonarr and Radarr manage TV
and films, Bazarr fetches subtitles, and Prowlarr with Jackett feed indexers.
Overseerr takes requests, Maintainerr prunes stale media, Tautulli tracks
playback, and Recyclarr syncs quality profiles. Kometa builds collections and
overlays, ImageMaid cleans up poster clutter, and qbitmanage keeps the torrent
client tidy.

Downloads. qBittorrent and Deluge handle torrents, Autobrr automates grabs from
trackers, and MeTube, Gopeed, pyLoad, Downtify, and Cobalt cover direct and media
downloads.

Files and documents. Nextcloud is the personal cloud, FileBrowser and Copyparty
share files, Calibre-Web serves books, and ConvertX, Vert, BentoPDF, and Enclosed
handle conversions and secure notes. Duplicati runs backups.

Home automation. Home Assistant is the hub, Homebridge bridges HomeKit, Node-RED
wires up flows, and Mosquitto carries MQTT messages.

Networking and access. Pangolin, Nginx Proxy Manager, wg-easy, AdGuard Home,
FlareSolverr, and Byparr handle proxying, VPN, DNS, and challenge solving.

Security. CrowdSec reads logs and bans bad actors. Authelia adds a login wall in
front of apps with weak access control of their own.

Monitoring and dashboards. Beszel and dash. watch system health, MySpeed and
LibreSpeed track the connection, and Uptime Kuma pings everything for outages.
Homarr, Homepage, and HomeHub give landing pages, Portainer and Dockhand manage
containers, and Watchtower keeps images current.

Automation. n8n runs scheduled and event-driven workflows across the rest.

## Getting started

You need a Linux host with Docker Engine and the Compose plugin. The systemd units
assume the repo lives at /home/homelab/dockerapps, so either use that path or edit
the WorkingDirectory lines to match yours.

Clone the repo and create the shared network:

    git clone https://github.com/AmirulAndalib/dockerapps2.git
    cd dockerapps2
    docker network create --subnet 172.18.100.0/24 nginx-network

Start a single service by hand:

    cd beszel
    cp .env.example .env   # only where an .env.example exists
    # edit .env and fill in your own values
    docker compose up -d

Run that same service under systemd so it starts on boot:

    sudo cp services/docker-beszel.service /etc/systemd/system/
    sudo systemctl daemon-reload
    sudo systemctl enable --now docker-beszel

Bring up services in a sensible order. Start the network and reverse proxy first,
then DNS and security, then the apps that sit behind them.

## Secrets and .env files

No real secret is committed. Every service that needs a token, key, or password
reads it from an .env file that git ignores. Where a service needs one, you'll
find an .env.example next to its compose file. Copy it to .env and fill in your
own values.

Services with an .env.example: beszel, crowdsec, dockhand, duplicati, homarr,
librespeed, n8n, pangolin, qbitmanage, uptime-kuma.

Generate strong values where you need them. For a 64 character hex key:

    openssl rand -hex 32

If you ever paste a secret into a compose file by mistake, rotate it. A secret
that has touched a shared file has to be treated as burned, even in a private
repo.

## Configuration and state

Two kinds of data never enter git. Config folders, which change constantly and
hold databases and binaries, and secrets, which belong in ignored .env files. The
.gitignore keeps both out.

Config still needs a backup, so a timer packs the config folders and uploads them
to GitHub Releases as versioned assets. This keeps the git history small and
readable while the state stays recoverable. A restore is a download and an unpack,
not a hunt through old commits.

## Image tags and update strategy

Many services here track develop, nightly, or edge builds. I run these on purpose.
I want fixes early, I file bugs upstream when something breaks, and a fast rollback
through git makes the risk cheap. Watchtower keeps images current on the services
that suit it, and the ones that need a careful hand get pinned tags instead. If you
want a calm setup, pin stable tags across the board.

## Security model

Security here is layered, not a single wall.

- The edge. Pangolin fronts Traefik and keeps public entry off the raw host.
- Reputation. CrowdSec reads logs across services and bans hosts that misbehave.
- DNS. AdGuard Home filters ads and trackers for the whole network.
- Access. Authelia puts a login in front of apps that lack decent auth of their
  own.
- Return path. wg-easy gives me a WireGuard tunnel home, so admin surfaces never
  need a public port.

## Monitoring and recovery

Beszel and dash. show live system health, including GPU load through an nvtop
agent. Uptime Kuma pings services and alerts on outages. Tautulli watches media
playback. Together they turn a silent box into one that tells you when something
is wrong.

Recovery is the part that matters most. The whole homelab rebuilds from three
things: this repo, the config backup on GitHub Releases, and a fresh Docker host.
Clone, restore the configs, bring the stacks up under systemd, and the setup is
back. I've done exactly this after a disk failure, and it turned a disaster into an
evening of work.

## Choices I made and why

One compose file per service. A single giant compose file looked tidy at first and
then punished every mistake. One bad edit stopped everything. Splitting per service
keeps a broken file from spreading.

systemd over compose autostart. Restart policies bring containers back but ignore
boot order and host readiness. systemd starts each stack in order, waits for
Docker, and restarts on failure. Messy boots became quiet ones.

Static IPs on a shared network. Container addresses used to shuffle on every
rebuild, and the proxy lost them. Pinning each service to a fixed address in one
/24 fixed the proxy for good.

Config to Releases, not git. Config is large, binary, and private. Committing it
would bloat the history and leak data. Packing it to Releases keeps backups
versioned and the code history clean.

## What I learned over time

Start small, then grow. The Pi taught me the patterns cheaply. Moving to real
hardware was a scaling step, not a restart, because the ideas carried over.

Small commits beat big ones. Early on I bundled unrelated changes into one vague
commit, and when something broke the history told me nothing. Now one change to one
service is one commit with a clear message.

Backups matter more than uptime. A running service is worth nothing without a
restore path. The config backup job came straight out of a disk that died.

Bleeding-edge is fine with a safety net. Dev tags sound reckless. With version
control and a tested restore, a bad build costs minutes, so the trade lands in my
favour.

Keep the map private. Even clean compose files describe the network, so private git
gives every benefit of code without publishing that map.

## A few experiments

Near-instant Kometa overlays. A watcher fires Kometa the moment Sonarr or Radarr
imports something, so posters and overlays update as media lands, not on a slow
schedule.

Automatic torrent hygiene. qbitmanage runs on a schedule to tag, clean, and remove
torrents, and a helper script preserves the trash directories the Arr apps rely on
so nothing useful gets swept away.

GPU-aware monitoring. Beszel runs with an agent that reads Intel Xe GPU stats
through nvtop, so the dashboard shows real graphics load rather than guesses.

Self-updating edge plugins. A script refreshes the Traefik plugins Pangolin uses,
so the edge stays current without a manual rebuild.

## Notes

This is my personal setup, shared as a reference. Treat it as a set of worked
examples, not a turnkey product. Paths, tags, and network ranges are mine, and you
should change them to fit your own host. Read a compose file before you run it, and
never start a stack you haven't looked at.
