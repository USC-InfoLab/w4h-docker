#!/bin/bash
# jupyter/docker-stacks hook: scripts under before-notebook.d run before
# start-notebook.sh launches JupyterLab. Backgrounding a sidecar process here
# is the documented extension point for this base image.
set -e

nohup uvicorn runner_server:app --app-dir /home/jovyan --host 0.0.0.0 --port 8899 \
  > /tmp/runner_server.log 2>&1 &
