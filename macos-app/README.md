# GitPulse user guide

This guide takes you from installation to your first approved pull request, then explains each page. The interface is in Vietnamese, so labels appear as **Vietnamese** (English).

- [Install](#install)
- [Set up](#set-up)
- [Create your first job](#create-your-first-job)
- [The pages](#the-pages)
- [Update the app](#update-the-app)
- [Troubleshooting](#troubleshooting)
- [Uninstall](#uninstall)

## Before you start

You need:

- An Apple silicon Mac with macOS 15 or later
- The HTTPS address and owner password of your GitPulse server ([how to host one](../README.md#host-the-server))
- A Bitbucket Cloud account that may approve the pull requests you want to automate
- Your company VPN, if Bitbucket only accepts certain networks

## Install

1. Quit GitPulse if it is already running.
2. Download the ZIP from the [latest release](https://github.com/HungNguyen0731/bit-auto-approve/releases/latest) and extract all of it.
3. Run `install-gitpulse.command`, which sits next to the app. It checks the version and signature, then installs `~/Applications/GitPulse.app`, the Applications folder in your home folder. No administrator is needed.
4. Open GitPulse from Applications.

The app is not notarized by Apple, so macOS may block the first launch. If you downloaded it from the release page above, open **System Settings → Privacy & Security** and choose **Open Anyway**. Do not turn Gatekeeper off.

## Set up

### 1. Sign in to your server

1. Expand **Nâng cao** (Advanced) and enter the server address, for example `https://approver.example.com`.
2. Enter the owner password.
3. Keep **Nhớ mật khẩu** (Remember password) on to go straight in next time.

### 2. Sign in to Bitbucket

1. Open **Cài đặt** (Settings) → **Tài khoản Bitbucket** (Bitbucket accounts).
2. Choose **Thêm → Đăng nhập Bitbucket…** (Add → Sign in to Bitbucket). Bitbucket opens inside the app.
3. Sign in as usual. When Bitbucket confirms who you are, the page closes, the session is saved, and you return to where you were.

GitPulse saves the session to the account that belongs to the person who signed in, and creates an account when there is none. To leave without signing in, use the back arrow or choose another page.

When a session expires, GitPulse tries to reconnect the one in use in the background. You can also do it yourself:

| Action | Use it to |
| --- | --- |
| **Kết nối lại** (Reconnect) | Renew the session. Bitbucket opens only if it needs you to sign in again |
| **… → Đăng nhập lại từ đầu…** (Sign in from scratch) | Start with an empty browser, for example to use another person |

You can also add an account by token with **Thêm → Nhập token thủ công…** (Enter a token manually).

### 3. Pair the Worker

The Worker is the background program that approves pull requests.

1. In **Cài đặt**, find **Worker trên Mac** (Worker on this Mac).
2. Choose **Ghép và chạy nền** (Pair and run in background).
3. Wait until its status is **Đang chạy** (Running).

If setup fails, GitPulse shows which step failed and why. On version 0.3.43 or earlier, a "mã 1" (code 1) error usually means Apple Command Line Tools are missing: update GitPulse, or run `xcode-select --install` in Terminal and try again. Never run the Worker setup with `sudo`.

The Worker keeps running when you close GitPulse and starts again when you log in to your Mac. It cannot work while the Mac is asleep, shut down or off the VPN.

## Create your first job

1. Open **Tự động duyệt** (Auto-approve) and choose **Tạo job** (Create job).
2. Fill in the job:

   | Field | What to enter |
   | --- | --- |
   | **Tên job** (Job name) | A name you will recognize |
   | **Tài khoản Bitbucket** (Bitbucket account) | The account that approves |
   | **Mac Worker** | This Mac |
   | **Repository** | `workspace/repo`, separated by commas |
   | **Branch đích** (Target branches) | For example `dev, main, release/*` |
   | **Số approval tối thiểu** (Minimum approvals) | Approvals by other people required first |

3. Choose what to skip: your own pull requests, drafts and pull requests with conflicts. **Bộ lọc nâng cao** (Advanced filters) adds source branch, author and title rules.
4. Leave **Dry Run** on. Save the job.
5. Choose **Chạy thử** (Test run) and open the result in **Lịch sử chạy** (Run history).
6. If the right pull requests are listed, edit the job and turn **Dry Run** off. To let it run by itself, turn on **Bật lịch tự động** (Enable schedule) and set the interval.

> **With Dry Run off, matching pull requests are really approved.** Start with one repository and one branch.

A pull request is approved only if it matches every rule and its source commit has a successful pull request pipeline or deployment.

### Merge automatically

**Tự merge sau approve và CI thành công** (Merge after approval and successful CI) is off by default. When on, it merges only into the branches you list, only pull requests this account approved, and only if the source commit has not changed. Dry Run never merges.

## The pages

Press <kbd>⌘K</kbd> to search pages and actions, <kbd>⌘1</kbd>–<kbd>⌘9</kbd> to switch pages, <kbd>⌘,</kbd> for Settings and <kbd>⌘R</kbd> to refresh.

### Tổng quan (Overview)

Shows whether the VPN, Worker and server are connected, what needs your attention first, and recent activity.

### Nhánh vừa commit (Committed branches)

GitPulse watches the repositories you added on the **Git** page. When you commit on a working branch of a Bitbucket repository, from GitPulse, a terminal or an editor, macOS shows a notification and the branch gets one row here. More commits on the same branch update that row; another branch gets its own.

On the row, pick the destinations and press **Tạo PR** (Create PR). `dev`, `qc` and `uat` are ticked; `prod` is off until you tick it. GitPulse pushes the branch, adds the reviewers Bitbucket suggests, creates one pull request per destination and copies the links. The row then disappears; if a destination was refused, it stays with the reason so you can try again. A destination that already has an open pull request shows its number; click it to open the pull request. After a later commit the row comes back; press **Push** to send it to the open pull requests. The **…** menu changes the title and description, adds other destinations, or removes the row.

Commits on `dev`, `qc`, `uat`, `prod`, `main`, `master` and `develop` are ignored. macOS asks for notification permission at the first commit; GitPulse has to be running to notify you.

### PR chưa xong (Unfinished pull requests)

Pull requests you created with GitPulse whose build failed, paused or is still running. Select one to see its checks or open it on Bitbucket.

![Unfinished pull requests](Assets/screenshots/pull-requests.png)

### Tự động duyệt (Auto-approve)

Your jobs, with their schedule and last result. **Chạy thật** means live; **Dry Run** means test only. Pause, edit, copy or delete a job here. **… → Nhân bản…** (Duplicate) opens a new job filled with the same settings; the copy starts paused and in Dry Run.

![Approval jobs](Assets/screenshots/jobs.png)

### Lịch sử chạy (Run history)

Every run of the selected Worker, with the reason each pull request was approved, skipped or failed.

![Run history](Assets/screenshots/runs.png)

### Hàng đợi (Deployment queue)

For open pull requests you review into `dev`, `qc` or `uat`, the queue finds pipelines waiting for their next step and starts them in order, at most one every 30 seconds.

> **The queue is on by default and starts real pipeline steps.** It runs whenever the app is open, you are signed in to Bitbucket and it is not paused. Choose **Tạm dừng** (Pause) to stop it; the app remembers your choice.

### Môi trường (Environments)

Starts, stops or restarts the DEV, QC, UAT and DEMO environments through Bitbucket Pipelines. Stop and restart ask for confirmation. The status shown is the last command sent from this Mac, not the live state of the servers.

This page expects a repository with the custom pipelines `start-stop-environment`, `restart-all-services` and `restart-one-service`. Set the repository and branch in **… → Cấu hình nâng cao…** (Advanced configuration). The environment and service names are built into the app.

### Git

Browse repositories in a folder, stage and commit, view history, switch branches, fetch, pull, push, merge, stash, and create pull requests.

### Teams & Jira

- **Teams:** posts each open pull request into the branches you choose, once. It uses details copied from a Teams web request, including a bearer token that you must replace when it expires.
- **Jira:** links the pull request to the tasks named in its title, description or comments, and adds the next unreleased version. The test button only reads from Jira.

### Cài đặt (Settings)

Bitbucket accounts, the Worker, VPN reconnection, appearance and app updates. **Đăng xuất** (Sign out) removes the remembered server password; the Worker keeps running.

The VPN controls work with FortiClient. With another VPN, connect it the way you normally do.

## Update the app

1. Open **Cài đặt → Ứng dụng → Kiểm tra cập nhật** (Settings → App → Check for updates).
2. Review the changes and install. You can pause and resume the download.
3. GitPulse restarts from `~/Applications/GitPulse.app`, so no administrator is needed. If an older copy is still in `/Applications`, move it to the Trash. Pin the new copy to the Dock again if you had pinned the old one.

Your settings, accounts and Worker pairing are kept. A new release can take about 10 minutes to appear.

## Troubleshooting

| What you see | What to do |
| --- | --- |
| **HTTP 503** or "server đang tạm ngắt" (server temporarily down) | Wait about 30 seconds; the app retries. If it continues, check the server deployment |
| **HTTP 401** from Bitbucket, or **Cần đăng nhập Bitbucket** (Bitbucket sign-in needed) | Choose **Kết nối lại**. If that fails, sign in from scratch |
| **HTTP 403** from Bitbucket | Connect the VPN and check that this Mac's IP is allowlisted and the account can access the repository |
| **HTTP 429** from Bitbucket | You reached a rate limit. Wait, then use longer job intervals |
| Worker shows **Không phản hồi** (Not responding) | Check the VPN, then choose **… → Khởi động lại Worker** (Restart Worker) |
| Worker shows **Cần nâng cấp** (Needs upgrade) | Choose **Nâng cấp** (Upgrade) |
| A job approves nothing | Open the run and read the skip reason. Then check Dry Run, the filters and the commit's pipeline |
| A run never ends | Restart the Worker, wait until it is running, then choose **Hủy lượt treo…** (Cancel stuck run) in Run history |
| An update does not appear | Wait 10 minutes and check again, and make sure you opened the copy in `~/Applications` |

Still stuck? [Open an issue](https://github.com/HungNguyen0731/bit-auto-approve/issues) with the app version, what you did and the message shown. Remove tokens, cookies and company names first; issues are public.

## Uninstall

1. Pause or delete this Mac's jobs, so that nothing waits for it.
2. In GitPulse, choose **Đăng xuất** (Sign out), then quit the app.
3. Stop the Worker and keep it from starting again. In Terminal, list its launch agents:

   ```bash
   ls ~/Library/LaunchAgents | grep com.hungnv.bitbucket-pr
   ```

   For each file listed, run the following with its name, then move the file to the Trash:

   ```bash
   launchctl bootout gui/$(id -u) ~/Library/LaunchAgents/<file>
   ```

4. Move `~/Applications/GitPulse.app` to the Trash, and `/Applications/GitPulse.app` if it is there.
5. To remove saved data as well, move `~/Library/Application Support/GitPulse` and `~/Library/Application Support/BitbucketPRWorker` to the Trash. This deletes the saved sign-ins and the Worker pairing, and cannot be undone once the Trash is emptied. Copies may remain in your Keychain; search for `com.hungnv.bitbucket-pr` in Keychain Access to remove them.
