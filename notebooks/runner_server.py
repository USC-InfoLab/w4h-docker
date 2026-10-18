"""Internal-only HTTP service so `w4h-api` (no Python, ADR-015) can delegate
running a `runnable` catalog contribution's `run.sh` to this container, which
already has Python + git (ADR-022 SS4, MVP D-31 Docker-distribution half).

Not published to the host -- only reachable from other containers on the
Compose network. Mirrors the clone-or-fast-forward + spawn + stream-stdout
logic `w4h-api/lib/contribution-runner.js` already implements for the local
(Modality B1) path, so both give the same run.sh contract.
"""
import asyncio
import json
import os
import signal
import subprocess
from pathlib import Path

from fastapi import FastAPI, Header, HTTPException, Request
from fastapi.responses import StreamingResponse

app = FastAPI()

REPOS_ROOT = Path(os.environ.get("CONTRIBUTION_RUNNER_WORKDIR", "/home/jovyan/contributions"))
INTERNAL_TOKEN = os.environ.get("CONTRIBUTION_RUNNER_TOKEN", "")


def _run_git(args: list[str], timeout: int) -> None:
    """subprocess.run(timeout=...) only kills the immediate child -- git's own
    network subprocess (git-remote-https) survives as an orphan on a stalled
    TLS handshake, so a slow/blocked connection never actually gets killed and
    the next call to `git` on the same repo just queues up behind it.
    start_new_session + killing the whole process group on timeout avoids that.
    """
    proc = subprocess.Popen(args, start_new_session=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    try:
        proc.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        os.killpg(proc.pid, signal.SIGKILL)
        proc.communicate()
        raise


def ensure_repo_cloned(slug: str, repo_url: str, repo_ref: str) -> None:
    dest = REPOS_ROOT / slug
    ref = repo_ref or "main"
    if dest.exists():
        # Best-effort fast-forward only -- never clobber a working copy,
        # matching ensureRepoCloned()'s exact rule in contribution-runner.js.
        try:
            _run_git(["git", "-C", str(dest), "pull", "--ff-only", "origin", ref], timeout=30)
        except subprocess.TimeoutExpired:
            pass
        return
    REPOS_ROOT.mkdir(parents=True, exist_ok=True)
    _run_git(["git", "clone", "--branch", ref, "--single-branch", repo_url, str(dest)], timeout=60)


@app.post("/run")
async def run(request: Request, x_internal_token: str = Header(default="")):
    if not INTERNAL_TOKEN or x_internal_token != INTERNAL_TOKEN:
        raise HTTPException(status_code=401, detail="Unauthorized")

    body = await request.json()
    try:
        slug = body["slug"]
        repo_url = body["repo_url"]
        dataset_id = body["dataset_id"]
        api_key = body["api_key"]
    except KeyError as e:
        raise HTTPException(status_code=400, detail=f"Missing required field: {e}")
    repo_ref = body.get("repo_ref") or "main"
    paired_slug = body.get("paired_slug")
    paired_repo_url = body.get("paired_repo_url")
    paired_repo_ref = body.get("paired_repo_ref")
    mode = body.get("mode", "append")
    api_base = body.get("api_base", "http://api:2026")

    try:
        # Blocking git calls -- run off the single event loop thread so one
        # slow/stalled clone can't freeze every other in-flight request.
        await asyncio.to_thread(ensure_repo_cloned, slug, repo_url, repo_ref)
        if paired_slug and paired_repo_url:
            try:
                await asyncio.to_thread(ensure_repo_cloned, paired_slug, paired_repo_url, paired_repo_ref)
            except Exception as e:  # noqa: BLE001 -- paired repo is best-effort
                print(f"[runner_server] could not prepare paired repo {paired_slug}: {e}")
    except Exception as e:  # noqa: BLE001
        raise HTTPException(status_code=500, detail=f"Could not prepare {slug}'s repository: {e}")

    script_path = REPOS_ROOT / slug / "run.sh"
    if not script_path.exists():
        raise HTTPException(status_code=500, detail=f"run.sh not found for {slug} (expected {script_path})")

    env = {
        **os.environ,
        "W4H_API_KEY": api_key,
        "W4H_API_BASE": api_base,
        "W4H_DATASET_ID": dataset_id,
        "PYTHONUNBUFFERED": "1",
    }

    def stream():
        # Starlette iterates a sync generator in a worker thread, so this
        # blocking read loop does not freeze the event loop either.
        try:
            proc = subprocess.Popen(
                [str(script_path), "import", "--mode", mode],
                cwd=str(script_path.parent),
                env=env,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                bufsize=1,
            )
        except OSError as e:
            # run.sh missing +x, a bad shebang, etc. -- report it as a log
            # line + a failing exit code instead of just breaking the stream,
            # so the caller (contribution-runner.js) marks the run failed
            # with a reason instead of guessing from a dropped connection.
            yield f"[run.sh failed to start: {e}]\n"
            yield f"@@EXITCODE@@ {json.dumps({'code': 1})}\n"
            return
        for line in proc.stdout:
            yield line
        proc.wait()
        # Sentinel line the caller strips before treating the rest as log
        # output -- lets one stream carry both stdout and the final exit code.
        yield f"@@EXITCODE@@ {json.dumps({'code': proc.returncode})}\n"

    return StreamingResponse(stream(), media_type="text/plain")


@app.get("/health")
async def health():
    return {"ok": True}
