import os
import re
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest

SERVER = Path(__file__).parents[1] / "vault" / "server.py"


def start_vault(db_path):
    """Boot the real server on ephemeral ports. -S proves it needs no installed packages."""
    env = {**os.environ, "VAULT_DB_PATH": str(db_path), "VAULT_PORT": "0", "PROBE_PORT": "0"}
    process = subprocess.Popen([sys.executable, "-S", str(SERVER)], env=env, text=True,
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    api, probe = re.search(r"api=(\d+) probe=(\d+)", process.stdout.readline()).groups()
    return SimpleNamespace(process=process, api=f"http://127.0.0.1:{api}", probe=f"http://127.0.0.1:{probe}")


def stop_vault(vault):
    vault.process.terminate()
    vault.process.wait(timeout=5)
    vault.process.stdout.close()


@pytest.fixture
def vault(tmp_path):
    running = start_vault(tmp_path / "vault.db")
    yield running
    stop_vault(running)
