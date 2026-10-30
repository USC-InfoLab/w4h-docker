# Built with: docker compose build notebooks
# Contexts: this dir + importer + sample + wearcompliance + mets (ADR-018 contributions).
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

RUN pip install --no-cache-dir /tmp/importer /tmp/wearcompliance /tmp/mets \
  && mkdir -p /home/jovyan/work \
  && cp /tmp/importer/notebook/import_fitbit_csv.ipynb /home/jovyan/work/import_fitbit_csv.ipynb \
  && cp /tmp/wearcompliance/notebook/wear_compliance.ipynb /home/jovyan/work/wear_compliance.ipynb \
  && cp /tmp/mets/notebook/compute_mets.ipynb /home/jovyan/work/compute_mets.ipynb

# The image no longer patches wear_compliance.ipynb: its first cell must skip
# `pip install -e` when the package is already installed (w4h-fitbit-wear-compliance
# PR #1, fix/notebook-install-guard). Fail the build, not the user's first cell,
# if the checked-out wear-compliance ref predates that guard.
RUN grep -q 'already installed' /home/jovyan/work/wear_compliance.ipynb \
  || { echo "wear_compliance.ipynb has no install guard: check out a w4h-fitbit-wear-compliance ref that includes fix/notebook-install-guard" >&2; exit 1; }

RUN chown -R ${NB_UID}:${NB_GID} /home/jovyan/work /home/jovyan/contrib \
  && rm -rf /tmp/importer /tmp/wearcompliance /tmp/mets

USER ${NB_UID}

ENV W4H_SAMPLE_FITBIT_CSV_PATH=/home/jovyan/contrib/w4h-sample-fitbit-csv
ENV W4H_DATASET_ID=sample-fitbit-csv
ENV W4H_DEFAULT_WEIGHT_KG=70
