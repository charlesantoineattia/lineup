# Install on a server, in one command

For a new server rented at a hosting company, or any computer running Debian or Ubuntu:
one command, or one block pasted when the server is made, installs Docker and Lineup and
starts it at every boot. The questions that follow are the same as in
[setup.md](setup.md); everything it does can be done by hand from there.

## What you need

- A server with **Ubuntu 24.04 or 22.04, or Debian 12**, and its root access (or a user
  with `sudo`). Any provider works: Hetzner, DigitalOcean, Hostinger, OVHcloud, Scaleway,
  Linode, or a computer at home.
- **2 GB of memory** for the agent, **4 GB** with the optional containers (the remote
  browser, the knowledge base). With less than 3.5 GB and no swap, the install adds a 2 GB
  swap file, which the first build needs.
- **20 GB of disk.**
- An API key for the model you choose (step 2 of [setup.md](setup.md#2-the-model)), or
  your Claude subscription's token, or a local model.

## With a terminal

Log in to the server (`ssh root@<its address>`, or the provider's web console) and run:

```bash
curl -fsSL https://raw.githubusercontent.com/robinalexandre/lineup/main/deploy/install.sh | sudo sh
```

It installs what is missing, then asks the questions right away. When they are answered
it builds the agent (a few minutes the first time) and starts it:

```
lineup: installing Docker, from Docker's own script (get.docker.com)
lineup: fetching the code (main) into /opt/lineup
lineup: installed. One step is left, the questions: a name, the AI model, where you live, how
lineup: you talk to it. They write /opt/lineup/.env, readable by root only.
lineup: starting them now (Ctrl-C to stop; sudo lineup setup asks them again)
...
lineup: building and starting (the first build takes a few minutes)
lineup: the agent answers.
```

Rather read the script before running it? Download it, read it, then run it:

```bash
curl -fsSLO https://raw.githubusercontent.com/robinalexandre/lineup/main/deploy/install.sh
less install.sh
sudo sh install.sh
```

## Without a terminal: a cloud config

Most providers take a *cloud config* (also called *user data* or *cloud-init*) when a
server is made: Hetzner names the field **Cloud config**, DigitalOcean **User data**. Paste
the whole of [deploy/cloud-init.yaml](../deploy/cloud-init.yaml) there:

```yaml
#cloud-config
write_files:
  - path: /etc/lineup/install.env
    permissions: "0644"
    content: |
      LINEUP_REF=main
runcmd:
  - [sh, -c, "curl -fsSL https://raw.githubusercontent.com/robinalexandre/lineup/main/deploy/install.sh | sh"]
```

The server installs everything by itself in a few minutes after its first start (its log
is `/var/log/cloud-init-output.log`). Then log in once and run `sudo lineup setup`.

The cloud config holds no secret, and must not: whatever runs on the server can read it
back, and the provider keeps it.

## What it does

[deploy/install.sh](../deploy/install.sh), in order; run again, it changes nothing that is
already there:

1. Stops unless it runs as root on Debian or Ubuntu.
2. Installs `curl`, `git`, `python3` and the certificates if one is missing.
3. Installs Docker with Docker's own script ([get.docker.com](https://get.docker.com)), if
   `docker compose` is not there yet.
4. Adds a 2 GB swap file on a server with less than 3.5 GB of memory and no swap.
5. Clones the code into `/opt/lineup` (`main`, or the release you name).
6. Installs the `lineup` command (`/usr/local/bin/lineup`), a message at login while setup
   is not done, and `lineup.service`, which starts Lineup at every boot.
7. From a terminal, asks the questions (`lineup setup`); from a cloud config, waits for
   you to run it.

Nothing else is changed: no user is added, no firewall rule, no SSH setting. The
provider's firewall, if you use one, needs port 22 for SSH, and ports 80 and 443 only if
you reach the agent through Caddy ([setup.md, step 4](setup.md#4-reaching-the-agent)).

Settings, in the environment or in `/etc/lineup/install.env`:

| Setting | Default | |
|---|---|---|
| `LINEUP_DIR` | `/opt/lineup` | Where the code and `.env` go. |
| `LINEUP_REF` | `main` | A branch or a release tag (`v1.2.3`). |
| `LINEUP_REPO` | the project's | Your own copy of the repository. |
| `LINEUP_SWAP` | `2G` | The swap file's size; `0` for none. |

## The lineup command

Run as root (`sudo lineup ...`):

| Command | Does |
|---|---|
| `lineup setup` | The questions of [setup.md](setup.md) (`scripts/setup.py`), which write `/opt/lineup/.env`; then it builds and starts the agent. Run again: add features, or start over. |
| `lineup status` | What runs, and whether the agent answers. |
| `lineup logs` | The agent's log, as it goes (Ctrl-C to stop). |
| `lineup start`, `lineup stop` | Start or stop it. |
| `lineup update` | Fetches the newest code of the branch, rebuilds, restarts. On a release tag, `git -C /opt/lineup checkout v1.2.3` first. |

Everything else works as in [setup.md](setup.md): `cd /opt/lineup` and use `scripts/dc`,
`python3 scripts/setup.py`, the docs' commands.

**At boot**, `lineup.service` runs `lineup start --boot` once Docker runs: the containers
come back, and a server not set up yet says so on its console.

**To remove it**: `sudo lineup stop`, `sudo systemctl disable lineup.service`, then
delete `/opt/lineup`, `/etc/lineup`, `/usr/local/bin/lineup`,
`/etc/systemd/system/lineup.service` and `/etc/update-motd.d/99-lineup`. The data stays
in Docker's volumes (`docker volume ls`) until you remove them.

## Tested

**On 2026-12-08**, in a fresh Ubuntu 24.04 (arm64) with systemd as its first process, a
privileged container on a Mac standing in for a new server: the install run as a cloud
config runs it (no terminal), from Docker's install to the message asking for
`sudo lineup setup`; `lineup setup` answered (a stub model server on the machine, no
model provider called); the agent built, started and answering `/health` and one
`/v1/ask`; then the machine restarted, and `lineup.service` brought the agent back,
answering again with nothing typed. Not run: a provider's real cloud-init, Debian, a
machine with less than 3.5 GB (the swap file), `lineup update`.
