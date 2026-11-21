# W4H launcher for Windows (same logic as scripts/w4h.sh). Run:
#   powershell -ExecutionPolicy Bypass -File scripts\w4h.ps1 install|start|update|backup
param([Parameter(Position = 0)][string]$Command = '')
$ErrorActionPreference = 'Stop'

$Kit = Split-Path -Parent $PSScriptRoot
Set-Location $Kit

function Die($msg) { Write-Host "w4h: $msg" -ForegroundColor Red; exit 1 }
function Say($msg) { Write-Host "w4h: $msg" }

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { Die 'Docker is not installed. Install Docker Desktop first.' }
# Windows PowerShell 5.1: redirecting a native command's stderr under 'Stop' throws, so
# every such call runs with a local 'Continue' and is checked by exit code instead.
& { $ErrorActionPreference = 'Continue'; docker info *> $null }; if ($LASTEXITCODE -ne 0) { Die 'Docker is not running. Start Docker Desktop and try again.' }

function EnvGet($key, $file) {
  if (-not (Test-Path $file)) { return '' }
  $line = Get-Content $file | Where-Object { $_ -match "^$key=" } | Select-Object -Last 1
  if ($line) { return $line.Substring($key.Length + 1) } else { return '' }
}
# W4H_DB_MODE is written by the setup wizard; older installs only have DB_HOST, and any
# DB_HOST other than the built-in `db` is an external PostgreSQL.
function DbMode {
  $m = EnvGet 'W4H_DB_MODE' 'data/.env'; $h = EnvGet 'DB_HOST' 'data/.env'
  if (-not $m -and $h -and $h -ne 'db') { 'external' } else { $m }
}
# True when the setup wizard finished (data/.env names a database).
function DbSetUp { [bool](EnvGet 'DB_HOST' 'data/.env') }
function AppPort { $p = EnvGet 'APP_PORT' '.env'; if ($p) { $p } else { '5180' } }
function NbPort { $p = EnvGet 'NOTEBOOKS_PORT' '.env'; if ($p) { $p } else { '8888' } }

function ComposeFiles {
  if ((DbMode) -eq 'external') { $env:COMPOSE_FILE = 'docker-compose.yml' }
  else { $env:COMPOSE_FILE = 'docker-compose.yml;docker-compose.builtin.yml' }
  $env:COMPOSE_PATH_SEPARATOR = ';'
}

function RandomBytes($n) {
  $b = New-Object byte[] $n
  [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
  return $b
}

# Write ASCII with LF only: Postgres and dotenv read these files on Linux.
function WriteLf($path, $text) { [System.IO.File]::WriteAllText((Join-Path $Kit $path), "$text`n") }

function Prepare {
  # data\notebooks: API key shared with the notebooks container (built-in overlay).
  foreach ($d in 'secrets', 'data', 'data/notebooks', 'backups') { New-Item -ItemType Directory -Force $d | Out-Null }
  if (-not (Test-Path secrets/pg_password) -or (Get-Item secrets/pg_password).Length -eq 0) {
    WriteLf 'secrets/pg_password' ([Convert]::ToBase64String((RandomBytes 32)))
    Say 'created secrets\pg_password (random, per install)'
  }
  if (-not (Test-Path data/.env)) {
    WriteLf 'data/.env' ('TOKEN_SECRET=' + (-join ((RandomBytes 64) | ForEach-Object { $_.ToString('x2') })))
    Say 'created data\.env (TOKEN_SECRET)'
  }
  # Keep other local accounts out of secrets\ and data\ (the current user keeps full control).
  $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
  foreach ($d in 'secrets', 'data', 'backups') {
    & { $ErrorActionPreference = 'Continue'; icacls $d /inheritance:r /grant:r "*${sid}:(OI)(CI)F" *> $null }
    if ($LASTEXITCODE -ne 0) { Die "could not restrict permissions on $d (icacls exit $LASTEXITCODE)" }
  }
}

# The one images-<version>.tar in the kit folder, or $null. More than one is refused
# (same rule as w4h.sh): the tester keeps only the file they mean.
function NewestTar {
  $tars = @(Get-ChildItem -Filter 'images-*.tar' -ErrorAction SilentlyContinue)
  if ($tars.Count -gt 1) { Die "found $($tars.Count) images-*.tar files: $(($tars | ForEach-Object Name) -join ', '). Keep only the one you want and try again." }
  if ($tars.Count -eq 1) { $tars[0] } else { $null }
}

function LoadTar($tar) {
  $ver = $tar.BaseName -replace '^images-', ''
  # A browser's second download is "images-0.3.0 (1).tar": rename it, do not guess.
  if ($ver -notmatch '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$') { Die "$($tar.Name): name must be images-<version>.tar (e.g. images-0.2.0.tar); rename it and try again." }
  Say "loading $($tar.Name) (this takes a few minutes)"
  docker load -i $tar.FullName | Out-Null
  if ($LASTEXITCODE -ne 0) { Die "docker load failed for $($tar.Name)" }
  $owner = EnvGet 'REGISTRY_OWNER' '.env'; if (-not $owner) { $owner = 'usc-infolab' }
  foreach ($s in 'api', 'app', 'notebooks') {
    & { $ErrorActionPreference = 'Continue'; docker image inspect "ghcr.io/$owner/w4h-${s}:$ver" 2>$null | Out-Null }
    if ($LASTEXITCODE -ne 0) { Die "$($tar.Name) does not contain w4h-${s}:$ver; ask for a new images file." }
  }
  $lines = @(); if (Test-Path .env) { $lines = @(Get-Content .env | Where-Object { $_ -notmatch '^W4H_VERSION=' }) }
  $lines += "W4H_VERSION=$ver"
  WriteLf '.env' ($lines -join "`n")
  Say "using images $ver"
}

# /config/status answers 200 even when the database is unreachable, so wait for
# configured=true again when it was true before the update.
function WaitApi($need) {
  $url = "http://127.0.0.1:$(AppPort)/api/config/status"
  $deadline = (Get-Date).AddMinutes(3)
  while ((Get-Date) -lt $deadline) {
    try { $r = Invoke-RestMethod -TimeoutSec 5 $url; if (-not $need -or $r.configured) { return } } catch { }
    Start-Sleep 5
  }
  Die "API did not come back with its database after 3 minutes. See: docker compose logs api (your backup is in backups\)"
}

function OpenBrowser {
  $url = "http://127.0.0.1:$(AppPort)"
  Say "W4H is running: $url"
  JupyterUrl
  Start-Process $url
}

# Jupyter asks for a token the tester cannot see: print a link that carries it.
function JupyterUrl {
  $tok = $null
  for ($i = 0; $i -lt 12 -and -not $tok; $i++) {
    # Native stderr under ErrorActionPreference=Stop would end the script on PS 5.1.
    $list = & { $ErrorActionPreference = 'Continue'; (docker compose exec -T notebooks jupyter server list 2>$null) -join "`n" }
    if ($list -match '[?&]token=([0-9a-zA-Z]+)') { $tok = $Matches[1] } else { Start-Sleep 5 }
  }
  if ($tok) { Say "Jupyter (notebooks): http://127.0.0.1:$(NbPort)/lab?token=$tok" }
  else { Say 'Jupyter is not answering yet; run Start W4H again later for its link.' }
}

function CleanupIdleDb {
  if ((DbMode) -ne 'external') { return }
  $ErrorActionPreference = 'Continue'
  $env:COMPOSE_FILE = 'docker-compose.yml;docker-compose.builtin.yml'
  $id = docker compose ps -q db 2>$null
  ComposeFiles
  if (-not $id) { return }
  $has = docker exec $id psql -U w4h -d w4h -tAc "SELECT 1 FROM information_schema.schemata WHERE schema_name = 'w4h'" 2>$null
  if ($LASTEXITCODE -ne 0) { $has = 'unknown' }
  if (-not "$has".Trim()) { docker rm -f $id | Out-Null; if ($LASTEXITCODE -eq 0) { Say 'removed the unused built-in database container' } else { Say "could not remove container $id" } }
  else { Say 'built-in database container holds W4H data; left running (data\.env says external)' }
}

function Backup {
  if ((DbMode) -eq 'external') { Say 'backup: this install uses your own PostgreSQL; back it up with your usual tools.'; return }
  ComposeFiles
  $running = & { $ErrorActionPreference = 'Continue'; docker compose ps -q --status running db 2>$null }
  if (-not $running) {
    if (-not (DbSetUp)) { Say 'backup: setup not finished yet; nothing to back up.'; return }
    Die 'the database is not running. Run Start W4H first, then try again.'
  }
  New-Item -ItemType Directory -Force backups | Out-Null
  $out = "backups/w4h-$(Get-Date -Format yyyyMMdd-HHmmss).dump"
  # Dump inside the container, then copy: PowerShell pipes would corrupt binary output.
  docker compose exec -T db sh -c 'pg_dump -U w4h -d w4h -Fc -f /tmp/w4h.dump'
  if ($LASTEXITCODE -ne 0) { Die 'backup failed; nothing was changed' }
  $id = docker compose ps -q db
  docker cp "${id}:/tmp/w4h.dump" $out | Out-Null
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $out) -or (Get-Item $out).Length -eq 0) { Remove-Item -Force -ErrorAction SilentlyContinue $out; Die 'backup failed; nothing was changed' }
  docker compose exec -T db rm -f /tmp/w4h.dump | Out-Null
  Say "backup written: $out"
}

# One Compose project per kit folder: a second kit would take over this one's containers
# and database volume (with a different pg_password).
function CheckProject {
  $ErrorActionPreference = 'Continue'
  $name = if ($env:COMPOSE_PROJECT_NAME) { $env:COMPOSE_PROJECT_NAME } else { $p = EnvGet 'COMPOSE_PROJECT_NAME' '.env'; if ($p) { $p } else { 'w4h' } }
  # Assign first: PowerShell 5.1 ConvertFrom-Json passes a JSON array down the pipe as one object.
  $all = (docker compose ls -a --format json 2>$null) | ConvertFrom-Json
  $proj = $all | Where-Object { $_.Name -eq $name }
  # Trailing '\' so a sibling folder ("...pilot.1 (2)", "...pilot.10") is not taken for this one.
  $prefix = $Kit.TrimEnd('\') + '\'
  if ($proj -and ($proj.ConfigFiles -split '[,;]' | Where-Object { $_ -and -not $_.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) })) {
    Die "another W4H install (project '$name') runs from a different folder. To keep both, add COMPOSE_PROJECT_NAME=w4h2, APP_PORT=5181, APP_URL=http://127.0.0.1:5181 and NOTEBOOKS_PORT=8889 to .env here."
  }
}

function Up {
  CheckProject
  ComposeFiles
  docker compose up -d --wait
  if ($LASTEXITCODE -ne 0) { Die 'docker compose up failed. See: docker compose logs' }
}

switch ($Command) {
  'install' { Prepare; $t = NewestTar; if ($t) { LoadTar $t }; Up; OpenBrowser }
  'start'   { Prepare; ComposeFiles; CleanupIdleDb; Up; OpenBrowser }
  'update'  {
    CheckProject; Prepare; $was = DbSetUp; Backup; $t = NewestTar; ComposeFiles
    if ($t) { LoadTar $t } else { docker compose pull api app notebooks; if ($LASTEXITCODE -ne 0) { Die 'pull failed' } }
    docker compose up -d --no-deps api app notebooks
    if ($LASTEXITCODE -ne 0) { Die 'docker compose up failed' }
    WaitApi $was; OpenBrowser
  }
  'backup'  { CheckProject; Backup }
  default   { Write-Host 'usage: w4h.ps1 install|start|update|backup'; exit 2 }
}
