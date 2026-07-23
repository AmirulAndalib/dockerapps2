# dockerapps

A self-hosted homelab kept as code. One folder per service, each with its own
Docker Compose file, plus the systemd units and helper scripts that run my home
server. Configuration and live data stay off git. Only the recipes to rebuild
everything live here.

More than fifty services run from this repo today. They cover media, downloads,
file storage, home automation, networking, security, and monitoring.

## How this started

This began as a small experiment in 2021. I had one spare machine and wanted to
run a couple of containers, a torrent client and a media server, to see how far
self-hosting would go. I started them by hand with long docker run commands and
kept notes in a text file. That held up until I forgot which flags I'd used,
broke a container during an update, and couldn't get back to a working state.

In 2023 I moved everything into a private GitHub repository. The reasons were
plain. I wanted version history so I knew what changed and when. I wanted an
off-machine backup so a dead disk wouldn't wipe out months of tuning. I wanted to
roll back a bad change in seconds instead of guessing. Plain files in git gave me
all three.

I kept the repository private on purpose. The compose files carry hostnames,
internal IP ranges, and the shape of my network. None of that belongs in public.
Private git still gave me the history, the backup, and the rollback, without
handing a map of my setup to strangers.

Since then the repo has grown from a handful of stacks to the full set you see
now. It's survived several server rebuilds. When a disk failed once, I
reinstalled the operating system, cloned this repo, restored the config folders
from backup, and had the whole stack running again the same evening. That night
is the reason this repo exists.

## How it's organised

Each service sits in its own folder with a docker-compose.yml. Keeping one
compose file per service means an update to Sonarr never risks Radarr, and you
read a short focused file instead of one giant file with fifty services in it.

A matching systemd unit lives in services/, named docker-<service>.service. Each
unit sets its working directory to the service folder and runs docker compose up
on boot. systemd handles start order, restart on failure, and a short delay so
Docker is ready first. This replaced an earlier single compose file that took the
whole stack down whenever one service misbehaved.

All services join one shared Docker network called nginx-network. Each service
pins a fixed address in the 172.18.100.0/24 range, so Nginx Proxy Manager always
finds the same container at the same address even after a rebuild. Nginx Proxy
Manager sits in front and handles reverse proxy and certificates.

Configuration folders and databases are ignored by git and backed up to GitHub
Releases on a timer instead. Config changes often and runs large, so it doesn't
suit commit history. A nightly job packs the config folders and uploads them as a
release asset, which keeps the git history clean and the backups versioned.

## The stack

Media library and requests: Plex, Sonarr, Radarr, Bazarr, Prowlarr, Jackett,
Overseerr, Maintainerr, Tautulli, Recyclarr, Kometa, ImageMaid, qbitmanage.

Downloads: qBittorrent, Deluge, Autobrr, MeTube, Gopeed, pyLoad, Downtify,
Cobalt.

Files and documents: Nextcloud, FileBrowser, Copyparty, Calibre-Web, ConvertX,
Vert, BentoPDF, Enclosed, Duplicati.

Home automation: Home Assistant, Homebridge, Node-RED, Mosquitto.

Networking and access: Pangolin, Nginx Proxy Manager, WireGuard (wg-easy),
AdGuard Home, FlareSolverr, Byparr.

Security: CrowdSec, Authelia.

Monitoring and dashboards: Beszel, dash., MySpeed, LibreSpeed, Uptime Kuma,
Homarr, Homepage, HomeHub, Portainer, Dockhand, Watchtower.

Automation: n8n.

## Getting started

You need a Linux host with Docker Engine and the Compose plugin. The systemd
units assume the repo lives at /home/homelab/dockerapps, so either use that path
or edit the WorkingDirectory lines to match yours.

Clone the repo:

    git clone https://github.com/AmirulAndalib/dockerapps2.git
    cd dockerapps2

Create the shared network once, before you start any service that uses it:

    docker network create --subnet 172.18.100.0/24 nginx-network

Start a single service by hand:

    cd beszel
    cp .env.example .env   # only where an .env.example exists
    # edit .env and fill in your own values
    docker compose up -d

Run a service under systemd so it starts on boot:

    sudo cp services/docker-beszel.service /etc/systemd/system/
    sudo systemctl daemon-reload
    sudo systemctl enable --now docker-beszel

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

## Networking and reverse proxy

Nginx Proxy Manager is the front door. Each service keeps a static address on
nginx-network, so a proxy host points at a fixed internal address that never
drifts. Public entry goes through Pangolin, which fronts Traefik with CrowdSec
filtering ahead of the wider internet. WireGuard through wg-easy gives me a
private way back into the network when I'm away from home.

## Choices I made and why

One compose file per service. A single giant compose file looked tidy at first
and then punished every mistake. One bad edit stopped everything. Splitting per
service means a broken file breaks one thing, and the blast radius stays small.

systemd over compose autostart. Docker restart policies bring containers back,
but they don't order a stack or wait for the host to settle. systemd starts each
stack in order, waits for Docker, and restarts on failure with a delay. That
turned messy boots into quiet ones.

Static IPs on a shared network. Container addresses used to shuffle on every
rebuild, and the proxy lost track of them. Pinning each service to a fixed
address in one /24 fixed the proxy for good.

Dev and nightly image tags. Many services here track develop, nightly, or edge
builds. I run these on purpose. I want new fixes early, I file bugs upstream when
something breaks, and a fast rollback through git makes the risk cheap. If you
want a calm setup, pin the stable tags instead.

CrowdSec and Pangolin at the edge. Anything exposed to the internet gets an extra
layer. CrowdSec reads the logs and bans bad actors, and Pangolin keeps public
entry off the raw host. Authelia adds a login wall in front of apps with weak
access control of their own.

Config to GitHub Releases, not git. Config folders change constantly and hold
large binaries and databases. Committing them would bloat the history and leak
data. A timer packs them and uploads them as release assets, so backups stay
versioned and the code history stays readable.

## What I learned over time

Small commits beat big ones. Early on I bundled unrelated changes into one commit
with a vague message. When something broke, the history told me nothing. Now a
change to one service is one commit with a message that says what changed.

Backups matter more than uptime. The disk that failed taught me that a running
service is worth nothing without a restore path. The config backup job came
straight out of that failure.

Bleeding-edge is fine with a safety net. Running dev tags sounds reckless. With
version control and a tested restore, a bad build costs minutes, so the trade
lands in my favour.

Keep the map private. Even clean compose files describe the network. Private git
gives every benefit of code without publishing that map.

## A few experiments

Kometa overlays trigger near-instantly. A watcher script fires Kometa the moment
Sonarr or Radarr imports something, so posters and overlays update almost as soon
as media lands, instead of on a slow schedule.

Automatic torrent hygiene. qbitmanage runs on a schedule to tag, clean, and
remove torrents, and a helper script preserves the trash directories the Arr apps
rely on so nothing useful gets swept away.

GPU-aware monitoring. Beszel runs with an agent that reads Intel Xe GPU stats
through nvtop, so the dashboard shows real graphics load rather than guesses.

## Notes

This is my personal setup, shared as a reference. Treat it as a set of worked
examples, not a turnkey product. Paths, tags, and network ranges are mine, and
you should change them to fit your own host. Read a compose file before you run
it, and never start a stack you haven't looked at.
