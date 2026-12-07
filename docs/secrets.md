# Secrets in a secrets manager

| | |
|---|---|
| **What it does** | Keeps the settings (API keys, tokens, passwords) in a secrets manager instead of a `.env` file in clear on the server; `scripts/dc` hands them to Docker Compose for the length of one command. |
| **What you need** | An account at a secrets manager (Doppler below; [others](#other-secrets-managers)) and its CLI on the server. Optional: a `.env` file keeps working as before. |
| **Settings** | None in the agent. Doppler's own: a read-only service token for the stack's folder (`doppler configure set token --scope`), or `DOPPLER_TOKEN` in the environment. |
| **Check it works** | With no `.env` on the server, `scripts/dc config --services` lists the services and `scripts/dc up -d` starts them; the startup log (`scripts/dc logs agent`) lists the tools. |
| **Verified** | Doppler with `doppler run --mount .env`, as `scripts/dc` does, runs a real deployment. `scripts/dc`'s choice between `.env` and Doppler is tested against stand-ins. The other managers were not run: written from their documentation. |

## Why

The wizard writes `.env` readable by you only, which is a fair start. A secrets manager
goes further:

- **Nothing in clear on disk.** No `.env` on the server, so no copy of it in a backup, a
  disk image, a `.env.bak` or `.env.old` left after an edit, or a support bundle.
- **Rotation in one place.** A key changed in the manager reaches the server at its next
  `scripts/dc up -d`; there is no file to edit over SSH.
- **One source for several machines.** A test machine and the server read the same
  project (a config each), so a value is never out of step between them.
- **Who read what.** The manager logs every access and can revoke one machine's token
  without touching the others.

## Doppler

[Doppler](https://www.doppler.com) has a free plan, a CLI for macOS,
Linux and Windows, and runs a command with the secrets mounted as an ephemeral file: what
Docker Compose needs, since `docker-compose.yml` reads `env_file: .env`.

1. **On your computer**, install the CLI ([docs](https://docs.doppler.com/docs/install-cli))
   and log in: `doppler login`. Create a project; it comes with `dev`, `stg` and `prd`
   configs, use `prd` for the server:

   ```bash
   doppler projects create intelligent-home-agent
   ```

2. **Import the `.env` you have**, piped from the server so it is never copied on your
   computer and never shown:

   ```bash
   ssh <server> 'cat /path/to/intelligent-home-agent/.env' \
     | doppler secrets upload /dev/stdin --project intelligent-home-agent --config prd --silent
   ```

   A value that holds a literal `$` must be stored as `$$`: the mounted file is read by
   Compose, which expands `$` inside double quotes.

3. **Check each secret arrived intact, by its hash**, never by printing it. On the server
   and on your computer, the two lines must match (`sha256sum` instead of `shasum -a 256`
   on Linux and Git Bash):

   ```bash
   ssh <server> "grep '^LLM_API_KEY=' /path/to/intelligent-home-agent/.env | cut -d= -f2- | shasum -a 256"
   doppler secrets get LLM_API_KEY --project intelligent-home-agent --config prd --plain | shasum -a 256
   ```

4. **Give the server a read-only service token**, scoped to the stack's folder, piped
   from your computer straight into the server's Doppler configuration (it is never an
   argument on a command line, so it is in no shell history):

   ```bash
   doppler configs tokens create <server-name> --project intelligent-home-agent --config prd --plain \
     | ssh <server> 'doppler configure set token --scope /path/to/intelligent-home-agent --silent'
   ```

   Install the CLI on the server first. Service tokens are read-only unless created with
   `--access read/write`; keep them so: the server only reads.

5. **Run through `scripts/dc`** on the server, then remove the file and its copies:

   ```bash
   cd /path/to/intelligent-home-agent
   mv .env .env.check && scripts/dc config --services && scripts/dc up -d
   scripts/dc logs agent | grep tools:     # the same tools as before
   rm -f .env.check .env.bak .env.old      # or, if something is missing: mv .env.check .env
   ```

From then on use `scripts/dc` wherever a page says `docker compose` (`scripts/dc logs -f
agent`, `scripts/dc exec agent …`); `scripts/update.sh` already does. Without a `.env`,
`scripts/dc` runs `doppler run --mount .env --format env -- docker compose …` when
`DOPPLER_TOKEN` is set or Doppler is configured for the folder, and plain `docker compose`
otherwise. With a `.env` next to it, it uses the file and says so when Doppler is also set
up. Running containers keep their settings, so a restart of the server works even when
Doppler is unreachable; the CLI also keeps an encrypted fallback copy for `scripts/dc` itself.

**Changing a value**: from your computer, piped so it never shows (`--silent`, and no value
on the command line):

```bash
printf '%s' "$NEW_VALUE" | doppler secrets set LLM_API_KEY --project intelligent-home-agent --config prd --silent
```

then `scripts/dc up -d` on the server: Compose recreates the containers whose settings
changed. Where a page says to set a value "in `.env`", set it there instead.
`python3 scripts/setup.py` still writes a `.env`: run it, upload the new lines (step 2),
and remove the file again.

**Never paste a secret's value in a chat**, a pull request, an issue or a support ticket,
an assistant's included. To compare two values, compare their hashes (step 3).

## Other secrets managers

`scripts/dc` only knows Doppler. Compose hands the agent its settings from the `.env` file
(`env_file`), not from the environment of the command, so a tool that only sets variables
(`infisical run`, `op run`, `sops exec-env`) isn't enough: write the file right before `up`
and remove it after (running containers keep their settings). Not run here:

- **[Infisical](https://infisical.com)** (open source, can be self-hosted):
  `infisical export --env=prod --format=dotenv > .env && docker compose up -d; rm -f .env`.
- **[1Password CLI](https://developer.1password.com/docs/cli/)**: `op inject -i .env.tpl -o .env`
  from a template of `op://` references, then the same `up` and `rm`.
- **[SOPS](https://github.com/getsops/sops) + [age](https://github.com/FiloSottile/age)**:
  the file encrypted (`.env.enc`, fine in git), `sops -d .env.enc > .env`, then the same.
- **[Docker secrets](https://docs.docker.com/compose/how-tos/use-secrets/)**: files under
  `/run/secrets`; the agent reads its settings from the environment, so this needs an
  entrypoint of your own that exports them.
