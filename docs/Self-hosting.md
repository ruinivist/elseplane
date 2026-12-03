# Self-host Elseplane on localhost

One Docker container runs Elseplane and its GitHub token mediator. Caddy serves the app at `https://localhost:8443` and forwards sign-in requests to the mediator inside the container. You don't need to install Caddy or start the mediator separately. The mediator needs internet access to GitHub.

## Set up

Use rootful Docker Engine **28.0.0 or newer** with Compose on Linux, and `mkcert`. Older Docker versions can expose localhost-published ports to other machines on the same network. Build the image from the repository:

```sh
git clone https://github.com/ruinivist/elseplane.git
cd elseplane
```

1. Create a GitHub App in GitHub. Set repository permissions to **Contents: Read and write** and **Metadata: Read-only**. Leave all other permissions off. Enable expiring user access tokens. Turn off device flow, automatic user authorization during installation, and webhooks. Leave the setup URL blank. Set the callback URL to `https://localhost:8443/oauth/github/callback`. Install the app on the repositories you want to use.
2. Create the private config and a certificate your browser trusts:

   ```sh
   umask 077
   mkdir -p self-host
   cp -n deploy/docker/mediator.example.json self-host/config.json
   mkcert -install
   mkcert -cert-file self-host/localhost.pem \
     -key-file self-host/localhost-key.pem localhost
   ```

   Set `providers.github.client_id` and `providers.github.client_secret` in `self-host/config.json`. Leave the other settings as shown in the example. Give the container's non-root group read access to the files:

   ```sh
   sudo chgrp 65532 self-host/config.json self-host/localhost.pem self-host/localhost-key.pem
   chmod 0640 self-host/config.json self-host/localhost.pem self-host/localhost-key.pem
   ```

   Keep the config and key private. The GitHub App slug is public; it is the
   name in `https://github.com/apps/<slug>`, not the client ID or secret.
3. Start the container with that slug:

   ```sh
   export GITHUB_APP_SLUG=my-elseplane-app
   docker compose up --build -d
   ```

   Open `https://localhost:8443` in the browser that trusts the certificate.
   In **Settings → Sync**, choose **Connect GitHub**. The callback should
   return to Sync and show the signed-in account. Choose a repository with an
   initial commit. For startup errors, use `docker compose logs`.

Use a separate browser profile if you also run the
[local development mediator](playbooks/github-setup.md). Cookies are shared across
ports on `localhost`, so the two setups would overwrite each other's session
cookie in the same browser profile.

## Restart and keep your data

Keep the named sessions volume when replacing the container. It contains
sensitive credentials. `docker compose down` keeps it; `down -v` deletes it
and requires reconnection. Run only one mediator per database.

Canvas files and attachments stay in browser storage. They are not stored in
the Docker volume. Changing the scheme, hostname, or port opens a different
browser library. Export the whole library as ZIP from the old address and
import it at the new one if you want to move your work.
