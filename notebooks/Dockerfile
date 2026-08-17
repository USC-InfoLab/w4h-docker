# Built with: docker compose build notebooks
# Contexts: deploy (this dir) + importer + sample (ADR-018 contributions).
FROM quay.io/jupyter/minimal-notebook:latest

USER root

COPY --from=importer pyproject.toml README.md /tmp/importer/
COPY --from=importer w4h_sample_fitbit_csv_importer /tmp/importer/w4h_sample_fitbit_csv_importer
COPY --from=importer notebook /tmp/importer/notebook
COPY --from=sample manifest.yaml /home/jovyan/contrib/w4h-sample-fitbit-csv/manifest.yaml
COPY --from=sample data /home/jovyan/contrib/w4h-sample-fitbit-csv/data
COPY --from=sample README.md /home/jovyan/contrib/w4h-sample-fitbit-csv/README.md

RUN pip install --no-cache-dir /tmp/importer \
  && mkdir -p /home/jovyan/work \
  && cp /tmp/importer/notebook/import_fitbit_csv.ipynb /home/jovyan/work/import_fitbit_csv.ipynb \
  && chown -R ${NB_UID}:${NB_GID} /home/jovyan/work /home/jovyan/contrib \
  && rm -rf /tmp/importer

USER ${NB_UID}

ENV W4H_SAMPLE_FITBIT_CSV_PATH=/home/jovyan/contrib/w4h-sample-fitbit-csv
ENV W4H_DATASET_ID=sample-fitbit-csv
