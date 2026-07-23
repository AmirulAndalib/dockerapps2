# dockerapps

A self-hosted homelab kept as code. One folder per service, each with its own
Docker Compose file, plus the systemd units and helper scripts that run my home
server. Configuration and live data stay off git. Only the recipes to rebuild
everything live here.

More than fifty services run from this repo. They cover media, downloads, file
storage, home automation, networking, security, and monitoring. The whole host
rebuilds from a fresh operating system in an evening, and that single property is
the reason the repo is shaped the way it is.

This README is long on purpose. If you run a homelab, you'll want to know not just
what runs here but why each choice was made, what broke to teach me that choice,
and how you'd rebuild the same thing yourself.

## Table of contents

- The story so far
- What this repo is, and what it is not
- Architecture in one breath
- Repository layout
- The network
- How a request travels
- Running services with systemd
- The full stack, service by service
- Getting started
- Adding a new service
- Secrets and .env files
- Configuration, state, and backups
- Updating, image tags, and rollbacks
- The security model
- Monitoring and observability
- Disaster recovery
- Design choices and the reasons behind them
- What I learned along the way
- Experiments worth stealing
- Troubleshooting
- Notes

## The story so far

This started in 2021 on a Raspberry Pi 4B. That Pi was my first homelab. I flashed
a card, sat the board on a shelf next to the router, and started with AdGuard Home
so the whole house had clean DNS. Blocking ads for every device at once felt like
magic, and self-hosting pulled me in from there. I kept adding things. A torrent
client to test. A dashboard so I stopped memorising ports. A small media server to
see whether streaming from home was any good.

Then I hit the wall every Pi owner hits. Four gigabytes of memory and an ARM board
only stretch so far. A media library with transcoding, a full Arr suite chatting
to indexers, and a database or two underneath won't sit on a Pi 4B at the same
time. Some images had no ARM build at all, so half the things I wanted to try
simply wouldn't start. The microSD card was slow, and one of them wore out and
took a weekend of config with it. Inside a few months I'd outgrown the board.

So I moved the whole idea onto a proper x86 machine with real memory and real
disks. Nothing about the approach changed, only the scale. The Pi had taught me
the patterns cheaply, and the bigger box let me run them for real. That is still
how I think about hardware here. Start small, learn the shape of the thing, then
give it room.

In 2023 I moved the setup into a private GitHub repository, and that is when it
became the repo you're reading. The reasons were plain. I wanted version history
so I knew what changed and when. I wanted an off-machine backup so a dead disk
wouldn't wipe out months of tuning. I wanted to roll back a bad change in seconds
instead of guessing at what I'd touched. Plain files in git gave me all three at
once, and none of them needed a fancy tool.

I kept the repository private on purpose. The compose files carry hostnames,
internal address ranges, and the shape of my network. None of that belongs in
public. Private git still gave me the history, the backup, and the rollback,
without handing a map of my network to anyone who went looking.

Since then it has grown from a handful of stacks to the full set here, and it has
survived several rebuilds. The one that mattered was a disk that died with no
warning. I reinstalled the operating system, cloned this repo, restored the config
folders from backup, and had the whole stack running again the same evening. That
night turned a small panic into a routine, and it is the clearest proof that
keeping the setup as code was worth the effort.

## What this repo is, and what it is not

This repo is the source of truth for how each service is defined and how the host
starts them. It is a reference you can read, copy, and adapt.

It is not a one-command installer, and it is not a product. Paths, image tags, and
address ranges are mine. You should change them to fit your own host. Read a
compose file before you run it, and never start a stack you haven't looked at.

## Architecture in one breath

Any single service should be easy to read, easy to change, and impossible to break
by touching a different service. The host should rebuild from git plus a config
backup, with no hidden state left on the box. Four ideas hold that together.

One Compose file per service, so a mistake stays inside one service. One systemd
unit per service, so the host owns start order, restart, and boot timing instead
of a fragile all-in-one file. One shared Docker network with fixed addresses, so
the reverse proxy always finds each service in the same place. Config and data
kept out of git and backed up to GitHub Releases, so the code history stays small
while the state stays versioned somewhere sensible.

## Repository layout

    dockerapps/
      <service>/
        docker-compose.yml       # the service definition
        .env.example             # only where the service needs secrets
      services/
        docker-<service>.service # a systemd unit per service
        config-backup.service    # packs and uploads config
        config-backup.timer      # runs the backup on a schedule
      scripts/
        backup-configs-to-release.sh
        kometa-autotrigger.sh
        kometa-notify-movies.sh
        kometa-notify-tv.sh
        qbitmanage-clean-trash-hardlinks.sh
        update-traefik-plugins.sh
        setup-backup.sh
      nginx/
        block-page.html          # the page shown to blocked visitors
      .gitattributes             # forces LF endings on shell, unit, and yaml files
      .gitignore                 # keeps configs, data, and secrets out of git

Each top-level folder is one service. Open it and you read a short focused file,
not one giant file with fifty services fighting for attention. The services and
scripts folders hold the glue that makes the host run itself.

## The network

Every service joins one external Docker network called nginx-network, carved out
of the 172.18.100.0/24 range. Each service pins a fixed IPv4 address on that
network. A container that keeps the same address across restarts and rebuilds
means the reverse proxy never loses it, and a proxy host set once keeps working
for good.

Create the network once, before you start anything that uses it:

    docker network create --subnet 172.18.100.0/24 nginx-network

Nginx Proxy Manager is the internal front door. Every service sits behind it, so
you reach apps by name over TLS instead of juggling a wall of ports. For anything
that faces the public internet, Pangolin sits at the edge and fronts Traefik with
CrowdSec filtering ahead of the raw host. AdGuard Home runs DNS for the whole LAN
and blocks ads and trackers for every device. WireGuard through wg-easy gives me a
private route back into the network from anywhere, so nothing internal needs a
public port.

## How a request travels

It helps to follow one request end to end.

A request from inside the house hits AdGuard first for name resolution, then lands
on Nginx Proxy Manager, which terminates TLS and forwards it to the fixed address
of the right service on nginx-network. A request from the public internet takes a
longer path. It arrives at Pangolin, passes through Traefik with CrowdSec checking
the source against its ban list, and only then reaches the internal proxy and the
service. When I am away from home, I bring up the WireGuard tunnel through wg-easy
and join the LAN as if I were sitting on the sofa, so admin pages never face the
open internet at all.

## Running services with systemd

Docker restart policies bring a container back, but they don't order a stack or
wait for the host to settle after boot. systemd does both. Each service ships a
docker-<service>.service unit that sets its working directory to the service
folder, waits for Docker and the network, brings the stack up with docker compose,
and restarts on failure with a short delay.

Install and enable one like this:

    sudo cp services/docker-beszel.service /etc/systemd/system/
    sudo systemctl daemon-reload
    sudo systemctl enable --now docker-beszel

A separate config-backup.timer runs on a schedule and calls a unit that packs the
config folders and pushes them to GitHub Releases. The host owns the whole
lifecycle, so a reboot brings the entire homelab back in the right order without a
single manual step from me.

## The full stack, service by service

Media library and requests. Plex serves the library to every screen in the house.
Sonarr and Radarr manage TV and films and hand grabs to the download clients.
Bazarr keeps subtitles in sync. Prowlarr and Jackett feed indexers to the Arr
apps. Overseerr takes requests from the family so I am not the bottleneck.
Maintainerr prunes media that has gone stale by rules I set once. Tautulli tracks
who watched what and when. Recyclarr syncs community quality profiles so the Arr
apps grab the right releases. Kometa builds collections and overlays, ImageMaid
clears out poster clutter it leaves behind, and qbitmanage keeps the torrent
client tidy and enforces ratio and cleanup rules.

Downloads. qBittorrent and Deluge handle torrents. Autobrr watches trackers and
automates grabs the moment something matches. MeTube, Gopeed, and pyLoad cover
direct and queued downloads. Downtify and Cobalt pull media from the web when I
want a single track or clip rather than a whole release.

Files and documents. Nextcloud is the personal cloud for files, calendar, and
contacts. FileBrowser and Copyparty give quick web access to folders. Calibre-Web
serves the ebook library. ConvertX and Vert convert files between formats without
a desktop app. BentoPDF handles PDFs. Enclosed shares secure, self-destructing
notes. Duplicati runs scheduled encrypted backups of the things that matter.

Home automation. Home Assistant is the hub that ties the smart home together.
Homebridge bridges devices into HomeKit. Node-RED wires up flows and automations
that Home Assistant does not cover. Mosquitto carries the MQTT messages the sensors
speak.

Networking and access. Pangolin manages the public edge. Nginx Proxy Manager is
the internal reverse proxy. wg-easy runs the WireGuard VPN. AdGuard Home filters
DNS. FlareSolverr and Byparr solve the challenges some indexers throw up so the Arr
apps keep working.

Security. CrowdSec reads logs across services and bans hosts that misbehave.
Authelia adds a single login wall in front of apps whose own access control is
weak.

Monitoring and dashboards. Beszel and dash. show live system health, including GPU
load. MySpeed and LibreSpeed track the internet connection over time. Uptime Kuma
pings everything and shouts when a service goes down. Homarr, Homepage, and HomeHub
give tidy landing pages so the family finds things. Portainer and Dockhand manage
containers from the browser. Watchtower keeps images current where that is safe.

Automation. n8n runs scheduled and event-driven workflows that stitch the rest
together, backed by its own Postgres and Redis.

## Getting started

You need a Linux host with Docker Engine and the Compose plugin. The systemd units
assume the repo lives at /home/homelab/dockerapps, so either use that path or edit
the WorkingDirectory lines to match yours.

Clone the repo and create the shared network:

    git clone https://github.com/AmirulAndalib/dockerapps2.git
    cd dockerapps2
    docker network create --subnet 172.18.100.0/24 nginx-network

Start a single service by hand to check it:

    cd beszel
    cp .env.example .env   # only where an .env.example exists
    # edit .env and fill in your own values
    docker compose up -d

Run that same service under systemd so it starts on boot:

    sudo cp services/docker-beszel.service /etc/systemd/system/
    sudo systemctl daemon-reload
    sudo systemctl enable --now docker-beszel

Bring services up in a sensible order. Start the network and the reverse proxy
first, then DNS and security, then the apps that sit behind them. A service that
depends on the proxy will look broken until the proxy is up, so order saves you a
false alarm.

## Adding a new service

The workflow is the same every time, and that is the point.

Make a folder named after the service. Write a docker-compose.yml that joins
nginx-network and pins a free address in the 172.18.100.0/24 range. If the service
needs a secret, add an .env.example with the variable names and safe placeholders,
then create your own .env next to it. Copy an existing docker-<service>.service
unit, change the name and working directory, and enable it. Add a proxy host in
Nginx Proxy Manager pointing at the new fixed address. Commit the folder and the
unit. That is the whole loop, and it takes minutes once it is muscle memory.

## Secrets and .env files

No real secret is committed. Every service that needs a token, key, or password
reads it from an .env file that git ignores. Where a service needs one, you'll find
an .env.example next to its compose file. Copy it to .env and fill in your own
values.

Services with an .env.example: beszel, crowdsec, dockhand, duplicati, homarr,
librespeed, n8n, pangolin, qbitmanage, uptime-kuma.

Generate strong values where you need them. For a 64 character hex key:

    openssl rand -hex 32

If you ever paste a secret straight into a compose file by mistake, rotate it. A
secret that has touched a shared file has to be treated as burned, even in a
private repo, because history remembers.

## Configuration, state, and backups

Two kinds of data never enter git. Config folders, which change constantly and hold
databases and binaries, and secrets, which live in ignored .env files. The
.gitignore keeps both out, so the repo stays small and safe to share.

Config still needs a backup, so a timer packs the config folders and uploads them
to GitHub Releases as versioned assets. This keeps the git history light and the
state recoverable at the same time. A restore is a download and an unpack, not a
hunt through old commits. The split matters. Code belongs in git because it is
small and diffs well. State belongs in a backup because it is large and binary.
Mixing the two makes both worse.

## Updating, image tags, and rollbacks

Many services here track develop, nightly, or edge builds. I run these on purpose.
I want fixes early, I file bugs upstream when something breaks, and a fast rollback
through git makes the risk cheap. Watchtower keeps images current on the services
that suit hands-off updates, and the ones that need a careful hand get pinned tags
and manual pulls instead.

When an update goes wrong, the fix is short. Revert the compose change in git, pull
the previous image, and bring the stack back up. Because the config lives outside
git and the compose file is small, a rollback touches one file and one container,
not the whole host. If you would rather never think about this, pin stable tags
across the board and update on your own schedule.

## The security model

Security here is layered, not a single wall, because any one layer will fail
eventually.

The edge is Pangolin, which fronts Traefik and keeps public entry off the raw host.
Reputation is CrowdSec, which reads logs across services and bans hosts that probe
or brute force. DNS is AdGuard Home, which filters ads, trackers, and known bad
domains for the whole network. Access is Authelia, which puts a login in front of
apps that lack decent auth of their own. The return path is wg-easy, a WireGuard
tunnel that lets me manage the box without exposing an admin port to the internet.
Blocked visitors get the page in nginx/block-page.html rather than a raw error, so
a probe learns nothing useful.

## Monitoring and observability

A silent server is a server you find out about too late. Beszel and dash. show live
system health, including GPU load read through an nvtop agent, so I see transcoding
pressure in real time. Uptime Kuma pings services on a short interval and alerts
the moment one stops answering. Tautulli watches media playback and shows what is
actually being used. MySpeed and LibreSpeed track the connection so I know whether
a slow night is the network or a service. Together they turn a quiet box into one
that tells me when something is wrong before anyone else notices.

## Disaster recovery

This is the part that matters most, and it is short by design. The whole homelab
rebuilds from three things: this repo, the config backup on GitHub Releases, and a
fresh Docker host. Install the operating system and Docker, clone the repo, restore
the config folders from the latest release, create the shared network, and enable
the systemd units. The stacks come up in order and the setup is back. I have run
exactly this after a disk failure, and it turned what would have been a lost weekend
into an evening of routine work.

## Design choices and the reasons behind them

One compose file per service. A single giant compose file looked tidy at first and
then punished every mistake. One bad edit stopped everything at once. Splitting per
service keeps a broken file from spreading past its own folder.

systemd over compose autostart. Restart policies bring containers back but ignore
boot order and host readiness. systemd starts each stack in order, waits for
Docker, and restarts on failure with a delay. Messy boots became quiet ones.

Static addresses on a shared network. Container addresses used to shuffle on every
rebuild, and the proxy lost them. Pinning each service to a fixed address in one
/24 fixed the proxy for good and made the whole map predictable.

Config to Releases, not git. Config is large, binary, and private. Committing it
would bloat the history and leak data. Packing it to Releases keeps backups
versioned and the code history clean.

Private repo, public-friendly code. Keeping the repo private protects the network
map. Keeping the code clean of real secrets means it is safe to share or open up
later without a scramble.

## What I learned along the way

Start small, then grow. The Pi taught me the patterns cheaply, and moving to real
hardware was a scaling step rather than a restart, because the ideas carried over
unchanged.

Small commits beat big ones. Early on I bundled unrelated changes into one vague
commit, and when something broke the history told me nothing. Now one change to one
service is one commit with a message that says what changed.

Backups matter more than uptime. A running service is worth nothing without a
restore path. The config backup job came straight out of a disk that died.

Bleeding-edge is fine with a safety net. Running dev tags sounds reckless. With
version control and a tested restore, a bad build costs minutes, so the trade lands
in my favour.

Keep the map private. Even clean compose files describe the network, so private git
gives every benefit of code without publishing that map to the world.

## Experiments worth stealing

Near-instant Kometa overlays. A watcher script fires Kometa the moment Sonarr or
Radarr imports something, so posters and overlays update as media lands rather than
on a slow schedule. It makes the library feel alive instead of stale.

Automatic torrent hygiene. qbitmanage runs on a schedule to tag, clean, and remove
torrents, and a helper script preserves the trash directories the Arr apps rely on
so nothing useful gets swept away by the cleanup.

GPU-aware monitoring. Beszel runs with an agent that reads Intel Xe GPU stats
through nvtop, so the dashboard shows real graphics load during transcoding rather
than a guess.

Self-updating edge plugins. A script refreshes the Traefik plugins that Pangolin
uses, so the edge stays current without a manual rebuild every time upstream ships
a fix.

## Troubleshooting

A service is unreachable through the proxy. Check that the container is on
nginx-network and holds its pinned address, then check that the proxy host points
at that address. Nine times out of ten the container came up before the network
existed, so create the network first.

A stack did not start after a reboot. Check the systemd unit with systemctl status
docker-<service>. The usual cause is Docker not being ready yet, which the start
delay in the unit is there to cover.

An update broke a service. Revert the compose change in git, pull the previous
image tag, and bring the stack back up. Keep the change small so the rollback is
small.

A secret is not being read. Confirm the .env file exists next to the compose file,
that the variable names match the compose file, and that there are no stray spaces
around the equals sign.

## Notes

This is my personal setup, shared as a reference. Treat it as a set of worked
examples, not a turnkey product. Paths, tags, and network ranges are mine, and you
should change them to fit your own host. Read a compose file before you run it, and
never start a stack you haven't looked at.
