# Traefik Plugin Auto-Updater

Automatically updates Traefik plugins to their latest versions on your Raspberry Pi.

## Features

- 🔄 **Automatic Updates**: Checks GitHub releases weekly for new plugin versions
- 🛡️ **Safe Updates**: Creates backups before making any changes
- 📝 **Logging**: Full logging to `/var/log/traefik-plugin-updates.log`
- 🐳 **Docker Integration**: Automatically restarts Traefik after updates
- 🔒 **Lock Protection**: Prevents concurrent runs
- 🏃 **Dry-Run Mode**: Test without making changes

## Monitored Plugins

| Plugin | Repository |
|--------|------------|
| badger | [fosrl/badger](https://github.com/fosrl/badger) |
| crowdsec-bouncer | [maxlerebourg/crowdsec-bouncer-traefik-plugin](https://github.com/maxlerebourg/crowdsec-bouncer-traefik-plugin) |

## Installation

### Quick Install

```bash
# On your Raspberry Pi
cd /home/raspberrypi/dockerapps
sudo ./scripts/install-updater.sh
```

### Manual Installation

1. **Make scripts executable**:
   ```bash
   chmod +x /home/raspberrypi/dockerapps/scripts/update-traefik-plugins.sh
   chmod +x /home/raspberrypi/dockerapps/scripts/install-updater.sh
   ```

2. **Copy systemd files**:
   ```bash
   sudo cp services/traefik-plugin-update.service /etc/systemd/system/
   sudo cp services/traefik-plugin-update.timer /etc/systemd/system/
   ```

3. **Enable and start**:
   ```bash
   sudo systemctl daemon-reload
   sudo systemctl enable traefik-plugin-update.timer
   sudo systemctl start traefik-plugin-update.timer
   ```

## Usage

### Manual Run

```bash
# Run update check now
sudo systemctl start traefik-plugin-update.service

# Or run the script directly
sudo /home/raspberrypi/dockerapps/scripts/update-traefik-plugins.sh
```

### Dry-Run Mode

See what would be updated without making changes:

```bash
/home/raspberrypi/dockerapps/scripts/update-traefik-plugins.sh --dry-run
```

### Force Update

Update even if versions match (useful for re-applying after manual changes):

```bash
/home/raspberrypi/dockerapps/scripts/update-traefik-plugins.sh --force
```

## Monitoring

### Check Timer Status

```bash
# View timer status
systemctl status traefik-plugin-update.timer

# View next scheduled run
systemctl list-timers | grep traefik
```

### View Logs

```bash
# View update log
tail -f /var/log/traefik-plugin-updates.log

# View systemd journal
journalctl -u traefik-plugin-update.service -f
```

## Schedule

By default, updates run:
- **When**: Every Sunday at 3:00 AM
- **Randomized delay**: Up to 1 hour (to avoid GitHub API rate limits)
- **Persistent**: Catches up if system was off during scheduled time

### Changing the Schedule

Edit `/etc/systemd/system/traefik-plugin-update.timer`:

```ini
[Timer]
# Daily at midnight
OnCalendar=*-*-* 00:00:00

# Every Monday at 4 AM
OnCalendar=Mon *-*-* 04:00:00

# First day of each month
OnCalendar=*-*-01 03:00:00
```

Then reload:
```bash
sudo systemctl daemon-reload
sudo systemctl restart traefik-plugin-update.timer
```

## Adding New Plugins

Edit `scripts/update-traefik-plugins.sh` and add to the `PLUGINS` array:

```bash
declare -a PLUGINS=(
    "badger|fosrl|badger"
    "crowdsec-bouncer|maxlerebourg|crowdsec-bouncer-traefik-plugin"
    "your-plugin|github-owner|github-repo"  # Add new plugin here
)
```

## File Locations

| File | Location |
|------|----------|
| Update Script | `/home/raspberrypi/dockerapps/scripts/update-traefik-plugins.sh` |
| Systemd Service | `/etc/systemd/system/traefik-plugin-update.service` |
| Systemd Timer | `/etc/systemd/system/traefik-plugin-update.timer` |
| Log File | `/var/log/traefik-plugin-updates.log` |
| Config File | `/home/raspberrypi/dockerapps/configs/pangolin/config/traefik/traefik_config.yml` |
| Backups | `/home/raspberrypi/dockerapps/configs/pangolin/config/traefik/backups/` |

## Troubleshooting

### Script fails with "jq not found"

```bash
sudo apt install jq
```

### GitHub API rate limit exceeded

The script includes randomized delay, but if you hit limits:
- Wait 1 hour and try again
- Or use a GitHub personal access token (advanced)

### Traefik container not found

Edit the script and update `TRAEFIK_CONTAINER` variable, or restart manually:

```bash
cd /home/raspberrypi/dockerapps/pangolin
docker compose restart traefik
```

### Permissions issues

Ensure the script can write to config and log directories:

```bash
sudo chown -R raspberrypi:raspberrypi /home/raspberrypi/dockerapps/configs
sudo touch /var/log/traefik-plugin-updates.log
sudo chmod 644 /var/log/traefik-plugin-updates.log
```

## Uninstall

```bash
# Stop and disable timer
sudo systemctl stop traefik-plugin-update.timer
sudo systemctl disable traefik-plugin-update.timer

# Remove systemd files
sudo rm /etc/systemd/system/traefik-plugin-update.service
sudo rm /etc/systemd/system/traefik-plugin-update.timer
sudo systemctl daemon-reload

# Optionally remove scripts
rm /home/raspberrypi/dockerapps/scripts/update-traefik-plugins.sh
rm /home/raspberrypi/dockerapps/scripts/install-updater.sh
```

## License

Part of the dockerapps configuration by AmirulAndalib.
