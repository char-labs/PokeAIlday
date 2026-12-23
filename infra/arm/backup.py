"""Pull a PostgreSQL custom archive from the host's restricted SSH key or local Compose."""
import argparse
import os
import re
import subprocess
import tempfile
from datetime import datetime, timezone
from pathlib import Path


def backup(directory, command, env=None):
    directory = Path(directory).expanduser().resolve()
    if directory.is_relative_to(Path(__file__).resolve().parents[2]):
        raise ValueError("Choose a backup directory outside the repository")
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    if directory.stat().st_mode & 0o077 or directory.stat().st_uid != os.getuid():
        raise ValueError("Use a private backup directory owned by the current user (0700)")
    name = datetime.now(timezone.utc).strftime("pokeailday-%Y%m%dT%H%M%S%fZ.dump")
    target = directory / name
    with tempfile.NamedTemporaryFile(dir=directory) as archive:
        subprocess.run(command, env=env, stdout=archive, check=True)
        archive.seek(0)
        # Use a matching PostgreSQL client. Never mount the host directory into the container.
        subprocess.run(["docker", "run", "--rm", "--network", "none", "-i",
                        "postgres:18-alpine", "pg_restore", "--file=/dev/null"],
                       stdin=archive, check=True)
        os.fsync(archive.fileno())
        os.link(archive.name, target)
    return target


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory")
    parser.add_argument("--ssh-host", help="SSH config alias for a forced pg_dump command")
    args = parser.parse_args()
    if args.ssh_host:
        if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._-]*", args.ssh_host):
            parser.error("Expected an SSH alias")
        source = ["ssh", "-T", "-oBatchMode=yes", "-oStrictHostKeyChecking=yes",
                  "-oConnectTimeout=15", "-oServerAliveInterval=30", args.ssh_host, "backup"]
    else:
        source = ["docker", "compose", "-f", str(Path(__file__).with_name("compose.yaml")),
                  "exec", "-T", "db", "pg_dump", "-Fc", "-U", "pokeailday", "pokeailday"]
    print(backup(args.directory, source))
