# W4H on your computer

You need Docker Desktop (macOS, Windows) or Docker Engine (Linux), running.

1. Unzip this folder anywhere. Put `images-<version>.tar` inside it, next to this file.
2. Double-click **Install W4H** (`.command` on macOS, `.bat` on Windows). On Linux run `scripts/w4h.sh install`. macOS the first time: right-click **Install W4H.command** → **Open** (it is not from the App Store).
3. Your browser opens <http://127.0.0.1:5180>. Choose **Built-in database**, enter your name, email and password.
4. **Save the recovery record** shown next (Super admin password). It is shown only once.

Later:

- **Start W4H** after a reboot if it is not already running.
- **Update W4H**: put the new `images-<version>.tar` in this folder, then double-click. It backs up your data into `backups/` first.
- **Backup W4H**: writes `backups/w4h-<date>.dump`.
- Two installs on one computer: in the second folder's `.env` add `COMPOSE_PROJECT_NAME=w4h2`, `APP_PORT=5181`, `APP_URL=http://127.0.0.1:5181` and `NOTEBOOKS_PORT=8889`. In the second install, the app's **Managed JupyterLab** link still points at port 8888; use the Jupyter link that Start W4H prints instead.

To import EmbracePlus data:

1. In W4H: create a dataset, then Profile → API keys → create a key (`w4h_sk_…`).
2. Add the line `W4H_API_KEY=w4h_sk_…` to the `.env` file in this folder, then run **Start W4H** again.
3. Open Jupyter with the link **Start W4H** prints (`http://127.0.0.1:8888/lab?token=…`; the token in the link signs you in). Open `import_embraceplus_csv_file.ipynb`. In the file picker, search `.csv` inside your `participant_data/` folder and select all results (file names carry participant and date, so subfolders are not needed).

Keep `secrets/` and `data/`: they hold this install's database password and settings. Do not share them.
