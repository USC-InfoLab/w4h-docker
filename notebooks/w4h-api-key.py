# Built-in installs (ADR-031): the API shares the person's key at /run/w4h/api_key
# (docker-compose.builtin.yml). Runs at every kernel start, so a key created or rotated
# after Jupyter started is picked up by restarting the kernel. W4H_API_KEY set in the
# kit's .env wins.
import json
import os

if not os.environ.get("W4H_API_KEY", "").strip():
    try:
        with open("/run/w4h/api_key", encoding="utf-8") as f:
            os.environ["W4H_API_KEY"] = json.load(f)["api_key"]
    except (OSError, ValueError, KeyError, TypeError):
        pass  # no shared key (external install, or setup not finished): importers ask for one
