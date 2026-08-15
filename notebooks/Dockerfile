FROM quay.io/jupyter/minimal-notebook:latest

RUN pip install --no-cache-dir requests

COPY --chown=${NB_UID}:${NB_GID} sample_notebook.ipynb /home/jovyan/work/sample_notebook.ipynb
