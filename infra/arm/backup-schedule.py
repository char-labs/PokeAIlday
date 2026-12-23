"""Print a daily Mac LaunchAgent for the remote pull. Does not install or run it."""
import os
import plistlib
import shutil
import sys
from pathlib import Path

docker = shutil.which("docker")
if not docker:
    raise SystemExit("Install Docker before setting up backup checks.")
home = Path.home()
job = {
    "Label": "com.pokeailday.backup",
    "ProgramArguments": [
        sys.executable, "-B", str(Path(__file__).resolve().with_name("backup.py")),
        str(home / "Private" / "PokeAIlday"), "--ssh-host", "pokeailday-backup",
    ],
    "EnvironmentVariables": {"PATH": os.pathsep.join([str(Path(docker).parent), "/usr/bin", "/bin"])},
    "StartCalendarInterval": {"Hour": 3, "Minute": 15},
    "StandardErrorPath": str(home / "Library/Logs/pokeailday-backup-error.log"),
    "StandardOutPath": str(home / "Library/Logs/pokeailday-backup.log"),
}
plistlib.dump(job, sys.stdout.buffer)
