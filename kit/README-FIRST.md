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

1. In W4H: create a project, then on its Datasets tab create an empty dataset. (The **Select importer…** button does not work in this install: importers run in Jupyter.)
2. Open Jupyter with the link **Start W4H** prints (`http://127.0.0.1:8888/lab?token=…`; the token in the link signs you in). Your API key is already set there; you do not paste it.
3. Open `work/import_embraceplus_csv_file.ipynb` and run the cells in order. In the file picker, search `.csv` inside your `participant_data/` folder and select all results (file names carry participant and date, so subfolders are not needed). Pick your dataset, review the mapping, then **Import**.
4. Back in W4H: project → **Analytics** charts the imported signals.

The Fitbit sample works the same way with `work/import_fitbit_csv.ipynb` (name its dataset `sample-fitbit-csv` to use `wear_compliance.ipynb` and `compute_mets.ipynb` afterwards). **Analytics → Run analysis…** does not work in this install either; use those notebooks.

**Update W4H** (and **Start W4H** after you edit `.env`) recreates the Jupyter container: notebooks you edited in `work/` are reset. Imported data is in the database and is kept. Download any notebook you changed before an update.

Usage data (for the W4H team): Profile → **Usage export** → **Download usage**. It holds event types, times, durations and route templates only, with no names, emails or file contents.

Keep `secrets/` and `data/`: they hold this install's database password and settings. Do not share them.
