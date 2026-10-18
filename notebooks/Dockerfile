# Built with: docker compose build notebooks
# Contexts: deploy (this dir) + importer + sample + wearcompliance + mets (ADR-018 contributions).
FROM quay.io/jupyter/minimal-notebook:latest

USER root

COPY --from=importer pyproject.toml README.md /tmp/importer/
COPY --from=importer w4h_sample_fitbit_csv_importer /tmp/importer/w4h_sample_fitbit_csv_importer
COPY --from=importer notebook /tmp/importer/notebook
COPY --from=sample manifest.yaml /home/jovyan/contrib/w4h-sample-fitbit-csv/manifest.yaml
COPY --from=sample data /home/jovyan/contrib/w4h-sample-fitbit-csv/data
COPY --from=sample README.md /home/jovyan/contrib/w4h-sample-fitbit-csv/README.md
COPY --from=wearcompliance pyproject.toml README.md /tmp/wearcompliance/
COPY --from=wearcompliance w4h_fitbit_wear_compliance /tmp/wearcompliance/w4h_fitbit_wear_compliance
COPY --from=wearcompliance notebook /tmp/wearcompliance/notebook
COPY --from=mets pyproject.toml README.md /tmp/mets/
COPY --from=mets w4h_compute_mets /tmp/mets/w4h_compute_mets
COPY --from=mets notebook /tmp/mets/notebook

RUN pip install --no-cache-dir /tmp/importer /tmp/wearcompliance /tmp/mets fastapi uvicorn \
  && mkdir -p /home/jovyan/work \
  && cp /tmp/importer/notebook/import_fitbit_csv.ipynb /home/jovyan/work/import_fitbit_csv.ipynb \
  && cp /tmp/wearcompliance/notebook/wear_compliance.ipynb /home/jovyan/work/wear_compliance.ipynb \
  && cp /tmp/mets/notebook/compute_mets.ipynb /home/jovyan/work/compute_mets.ipynb

# ADR-022 SS4 / MVP D-31: internal-only sidecar so w4h-api (no Python, ADR-015)
# can delegate running a `runnable` contribution's run.sh to this container.
COPY runner_server.py /home/jovyan/runner_server.py
COPY before-notebook.d/10-runner-server.sh /usr/local/bin/before-notebook.d/10-runner-server.sh
RUN chmod +x /usr/local/bin/before-notebook.d/10-runner-server.sh

# wear_compliance.ipynb's first code cell does `pip install -e <repo root>[dev]`,
# assuming it's opened from a git checkout with pyproject.toml nearby. In this
# image the package is already installed (see `pip install /tmp/wearcompliance`
# above) and no pyproject.toml exists under /home/jovyan, so that cell fails
# outright — guard it to a no-op when the package already imports cleanly.
RUN <<'PATCH'
python3 - <<'PY'
import json

path = "/home/jovyan/work/wear_compliance.ipynb"
with open(path) as f:
    nb = json.load(f)

guarded = (
    "try:\n"
    "    import w4h_fitbit_wear_compliance  # noqa: F401\n"
    "    print(\"w4h_fitbit_wear_compliance already installed (baked into this image).\")\n"
    "except ImportError:\n"
    "    import subprocess\n"
    "    import sys\n"
    "    from pathlib import Path\n"
    "\n"
    "    root = Path.cwd()\n"
    "    if not (root / \"pyproject.toml\").is_file():\n"
    "        root = (root / \"..\").resolve()\n"
    "    print(\"kernel:\", sys.executable)\n"
    "    print(\"package:\", root)\n"
    "    subprocess.check_call([sys.executable, \"-m\", \"pip\", \"install\", \"-e\", f\"{root}[dev]\"])\n"
)

patched = False
for cell in nb["cells"]:
    src = "".join(cell.get("source", []))
    if cell.get("cell_type") == "code" and "pyproject.toml" in src and "subprocess.check_call" in src:
        cell["source"] = guarded.splitlines(keepends=True)
        patched = True
        break

if not patched:
    raise SystemExit("wear_compliance.ipynb: expected pip-install cell not found — notebook may have changed upstream")

with open(path, "w") as f:
    json.dump(nb, f, indent=1)
    f.write("\n")
PY
PATCH

RUN chown -R ${NB_UID}:${NB_GID} /home/jovyan/work /home/jovyan/contrib \
  && rm -rf /tmp/importer /tmp/wearcompliance /tmp/mets

USER ${NB_UID}

ENV W4H_SAMPLE_FITBIT_CSV_PATH=/home/jovyan/contrib/w4h-sample-fitbit-csv
ENV W4H_DATASET_ID=sample-fitbit-csv
ENV W4H_DEFAULT_WEIGHT_KG=70
