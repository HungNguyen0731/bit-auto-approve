<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="macos-app/Assets/screenshots/overview-dark.png">
    <img src="macos-app/Assets/screenshots/overview.png" alt="GitPulse overview page" width="900">
  </picture>
</p>

# GitPulse

**Approve Bitbucket pull requests automatically, from a Mac that can reach your repositories.**

GitPulse is a native macOS app with a small self-hosted server. You describe which pull requests are safe to approve; a background Worker on your Mac checks them on a schedule and approves the ones that match. Because the Worker uses your Mac's own network, it works with Bitbucket workspaces that only accept a VPN or an allowlisted IP.

[**Download for macOS**](https://github.com/HungNguyen0731/bit-auto-approve/releases/latest) · [**User guide**](macos-app/README.md) · [Host the server](#host-the-server) · [Development](#development)

> The app's interface is in Vietnamese. The user guide gives every label with its English meaning.

## What it does

- **Approves pull requests by rule.** Filter by repository, branch, author and title. A pull request is approved only when its source commit has a successful pipeline or deployment.
- **Merges when you ask it to.** Optional, and limited to the target branches you list.
- **Starts safely.** New jobs begin in Dry Run, which reports what would be approved without touching Bitbucket.
- **Works behind a VPN.** Requests to Bitbucket come from your Mac, not from the server.
- **Keeps Bitbucket signed in.** Sign in once inside the app. Expired sessions reconnect in the background when Bitbucket allows it.
- **Moves deployments along.** The queue starts the next waiting pipeline step for pull requests you review, one at a time.
- **Brings the rest together.** Watch builds, start or stop environments, use Git, post to Microsoft Teams and link Jira tasks.

<table>
  <tr>
    <td width="50%"><img src="macos-app/Assets/screenshots/jobs.png" alt="Approval jobs with their schedule and last result"></td>
    <td width="50%"><img src="macos-app/Assets/screenshots/pull-requests.png" alt="Pull requests that still need attention"></td>
  </tr>
  <tr>
    <td align="center">Approval jobs</td>
    <td align="center">Unfinished pull requests</td>
  </tr>
</table>

<sub>Screenshots use sample data.</sub>

## Quick start

You need an Apple silicon Mac with macOS 15 or later, and the HTTPS address and owner password of a GitPulse server. If nobody has set one up yet, [host the server](#host-the-server) first.

1. Download `Bitbucket-PR-Approver-<version>-macOS.zip` from the [latest release](https://github.com/HungNguyen0731/bit-auto-approve/releases/latest) and extract all of it.
2. Run `install-gitpulse.command`. It installs `~/Applications/GitPulse.app`; no administrator is needed.
3. Open GitPulse, expand **Nâng cao** (Advanced) to set your server address, and sign in with the owner password.
4. In **Cài đặt** (Settings), sign in to Bitbucket and pair the Worker on this Mac.
5. In **Tự động duyệt** (Auto-approve), create a job, run it in Dry Run, check the result, then turn Dry Run off.

The [user guide](macos-app/README.md) covers each step, every page and common problems.

> Releases are ad-hoc signed and not notarized by Apple, so macOS may ask you to confirm the first launch. Only open a copy downloaded from this repository's releases, and do not disable Gatekeeper.

## How it works

```mermaid
flowchart LR
    App["GitPulse app<br/>(your Mac)"] -->|HTTPS| Server["Control Plane<br/>accounts, jobs, schedule, logs"]
    Worker["Worker<br/>(background, your Mac)"] -->|claims jobs, sends results| Server
    Worker -->|"your VPN or allowlisted IP"| Bitbucket["Bitbucket Cloud"]
    App -->|sign-in, builds, pipelines| Bitbucket
```

| Folder | Contents |
| --- | --- |
| [`macos-app/`](macos-app) | The SwiftUI app, installer and release packages |
| [`backend/`](backend) | The Control Plane: Fastify API, scheduler and encrypted storage |
| [`worker/`](worker) | The macOS Worker that calls Bitbucket |
| [`frontend/`](frontend) | A web dashboard served by the Control Plane |
| [`shared/`](shared) | Types and constants used by the packages above |

## Host the server

The Control Plane runs as one Docker container. It stores jobs, accounts and logs; it does not need access to your VPN.

### With Coolify

1. Create a **Docker Compose** application from this repository and set the service port to `3100`.
2. Attach a public domain with a valid HTTPS certificate.
3. Set the environment variables below, then deploy.
4. Check that `https://<your-domain>/api/health` reports `"status":"OK"`.

### With Docker Compose

```bash
cp .env.example .env    # then replace the example values
docker compose up --build -d
```

Put an HTTPS reverse proxy in front of port `3100`. The app only accepts plain HTTP on localhost.

| Variable | Required | Purpose |
| --- | --- | --- |
| `CONTROL_PLANE_ORIGIN` | Yes | The exact public address, for example `https://approver.example.com` |
| `CONTROL_PLANE_OWNER_PASSWORD` | Yes | The password used to sign in to GitPulse. Use a long, unique one |
| `BITBUCKET_OAUTH_CLIENT_ID` | No | Enables Bitbucket OAuth accounts |
| `BITBUCKET_OAUTH_CLIENT_SECRET` | No | Secret of the same OAuth consumer |
| `APP_PORT` | No | Port published by Docker Compose. Default `3100` |

**Back up the `bitbucket-approver-data` volume.** It holds your configuration and the key that decrypts it; one is useless without the other.

<details>
<summary><strong>Set up Bitbucket OAuth (optional)</strong></summary>

1. In your Bitbucket workspace settings, create an OAuth consumer.
2. Set its callback URL to exactly `https://<your-domain>/api/accounts/oauth/callback`, without a trailing slash.
3. Grant account read, repository read and pull request read/write, plus pipeline or build status access if your rules need it.
4. Set the client ID and secret on the server and redeploy.

OAuth does not bypass a VPN requirement, IP allowlist, rate limit or repository permission.

</details>

## Security

- The owner password gives full access to every account, job and log on the server. There are no separate users or roles yet.
- Bitbucket credentials are encrypted at rest on the server with AES-256-GCM. A Worker receives a credential encrypted for that Worker and that run.
- The app keeps its own copy of credentials on your Mac, encrypted with a key tied to that Mac and user.
- A Bitbucket session cookie can do anything the signed-in person can. Never paste one into an issue, chat or log.
- Production servers require HTTPS. Do not skip certificate checks to work around a connection problem.

Found a vulnerability? Please contact the maintainer privately instead of opening a public issue with the details.

## Development

You need Node.js 24. Building the app also needs an Apple silicon Mac with Xcode Command Line Tools.

**Server and web dashboard**

```bash
npm --prefix shared ci && npm --prefix shared run build
npm --prefix backend ci
npm --prefix frontend ci

npm --prefix backend run dev     # API on http://127.0.0.1:3100
npm --prefix frontend run dev    # dashboard on http://localhost:5173, in a second terminal
```

Without `CONTROL_PLANE_OWNER_PASSWORD`, a development server does not ask for a password. Keep it on localhost.

**macOS app**

```bash
zsh macos-app/build.sh
open "macos-app/dist/Bitbucket PR Approver.app"
```

**Tests**

```bash
npm --prefix backend test
npm --prefix frontend test
npm --prefix worker ci && npm --prefix worker test
zsh macos-app/tests/run.sh
```

<details>
<summary><strong>Publish a new app version</strong></summary>

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `macos-app/Info.plist`.
2. Run `zsh macos-app/build-release.sh`. It writes the ZIP and `mac-app-update.json` to `macos-app/releases/`.
3. Commit and push, then create a GitHub release tagged `v<version>` with **both** files attached.

Installed apps read the latest release through the server, which caches it for about 10 minutes.

</details>
