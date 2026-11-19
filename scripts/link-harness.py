#!/usr/bin/env python3
"""Install the owner's agent harness from the Obsidian vault for Claude Code and Codex.

The vault folder is the source of truth; everything written here is git-ignored.

- skills/<name>/  -> .claude/skills/<name> and .agents/skills/<name> (links; both tools follow them)
- agents/<name>.md -> .claude/agents/<name>.md (link) and .codex/agents/<name>.toml (generated)
- rules/          -> .claude/rules/ (copy: Claude Code does not load rules linked outside the project)
                     and .agents/rules (link, read by agents through AGENTS.md)
- references/     -> .agents/references (link: HeartGold sources that skills and rules point to)

The vault folder is `PokeAIlday/` at the root of the Obsidian vault. Another PC that syncs the vault
(Obsidian Sync) finds it at the default path or through Obsidian's own vault list, then runs
`make harness-sync`. Without it this prints one line and exits 0, so CI is unaffected.

    python3 scripts/link-harness.py
    POKEAILDAY_HARNESS_VAULT=/other/path python3 scripts/link-harness.py
"""
import json
import os
import shutil
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple

VAULT_ENV = "POKEAILDAY_HARNESS_VAULT"
HARNESS_FOLDER = "PokeAIlday"
DEFAULT_VAULT = Path.home() / "Documents" / "Obsidian Vault" / HARNESS_FOLDER
OBSIDIAN_REGISTRY = Path.home() / "Library" / "Application Support" / "obsidian" / "obsidian.json"
CODEX_REASONING_EFFORT = "medium"


def resolve_vault(default: Path = DEFAULT_VAULT, registry: Path = OBSIDIAN_REGISTRY) -> Path:
    """Environment override, then the default path, then any vault Obsidian knows on this PC."""
    override = os.environ.get(VAULT_ENV)
    if override:
        return Path(override).expanduser()
    if default.is_dir():
        return default
    try:
        vaults = json.loads(registry.read_text()).get("vaults", {}).values()
    except (OSError, ValueError):
        return default
    for vault in vaults:
        candidate = Path(vault.get("path", "")) / HARNESS_FOLDER
        if candidate.is_dir():
            return candidate
    return default


def split_frontmatter(markdown: str) -> Tuple[Dict[str, str], str]:
    """Reads `key: value` lines between the leading `---` fences; the rest is the body."""
    lines = markdown.splitlines(keepends=True)
    if not lines or lines[0].strip() != "---":
        return {}, markdown
    fields: Dict[str, str] = {}
    for index, line in enumerate(lines[1:], start=1):
        if line.strip() == "---":
            return fields, "".join(lines[index + 1:])
        key, separator, value = line.partition(":")
        if separator and not line.startswith((" ", "\t", "-")):
            fields[key.strip()] = value.strip()
    return {}, markdown


def toml_string(value: str, multiline: bool = False) -> str:
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"""\n{escaped}"""' if multiline else f'"{escaped}"'


def agent_toml(markdown: str) -> str:
    """Codex custom agent with the same name, description and instructions as the Claude agent file.
    The model is left to the user's Codex default; Claude-only fields (tools, model) are dropped."""
    fields, body = split_frontmatter(markdown)
    if not fields.get("name") or not fields.get("description"):
        raise ValueError("agent file needs name and description frontmatter")
    return "\n".join([
        f"name = {toml_string(fields['name'])}",
        f"description = {toml_string(fields['description'])}",
        f"model_reasoning_effort = {toml_string(CODEX_REASONING_EFFORT)}",
        f"developer_instructions = {toml_string(body.lstrip(chr(10)), multiline=True)}",
        "",
    ])


def points_into(link: Path, folder: Path) -> bool:
    try:
        Path(os.readlink(link)).relative_to(folder)
        return True
    except ValueError:
        return False


def sync_links(directory: Path, sources: List[Path], vault: Path, log: List[str]) -> None:
    """Links each source into directory, keeps foreign entries, removes dead links into the vault."""
    directory.mkdir(parents=True, exist_ok=True)
    wanted = {source.name: source for source in sources}
    for entry in directory.iterdir():
        if entry.is_symlink() and points_into(entry, vault) and entry.name not in wanted and not entry.exists():
            entry.unlink()
            log.append(f"Removed stale harness link: {entry.relative_to(directory.parent.parent)}")
    for name, source in wanted.items():
        link = directory / name
        if link.is_symlink() and Path(os.readlink(link)) == source:
            continue
        if link.is_symlink() and (points_into(link, vault) or not link.exists()):
            link.unlink()  # ours, or dead (e.g. left by an old vault location)
        elif link.exists() or link.is_symlink():
            log.append(f"Kept existing entry (not from the harness): {link}")
            continue
        link.symlink_to(source, target_is_directory=source.is_dir())
        log.append(f"Linked {link.relative_to(directory.parent.parent)}")


def replace_link(link: Path, target: Path) -> None:
    if link.is_symlink():
        if Path(os.readlink(link)) == target:
            return
        link.unlink()
    elif link.exists():
        raise ValueError(f"{link} exists and is not a link; move it aside first")
    link.parent.mkdir(parents=True, exist_ok=True)
    link.symlink_to(target, target_is_directory=True)


def mirror(source: Path, destination: Path) -> None:
    if destination.is_symlink():
        destination.unlink()
    elif destination.exists():
        shutil.rmtree(destination)
    shutil.copytree(source, destination)


def install(root: Path, vault: Path) -> List[str]:
    log: List[str] = []
    skills = sorted(p for p in (vault / "skills").glob("*") if (p / "SKILL.md").is_file())
    for parent in (".claude/skills", ".agents/skills"):
        sync_links(root / parent, skills, vault, log)

    agents = sorted((vault / "agents").glob("*.md"))
    sync_links(root / ".claude/agents", agents, vault, log)
    codex = root / ".codex/agents"
    codex.mkdir(parents=True, exist_ok=True)
    generated = {agent.stem + ".toml": agent_toml(agent.read_text()) for agent in agents}
    for stale in codex.glob("*.toml"):
        if stale.name not in generated:
            stale.unlink()
    for name, text in generated.items():
        target = codex / name
        if not target.exists() or target.read_text() != text:
            target.write_text(text)
            log.append(f"Wrote .codex/agents/{name}")

    rules = vault / "rules"
    if rules.is_dir():
        (root / ".claude").mkdir(exist_ok=True)
        mirror(rules, root / ".claude/rules")
        replace_link(root / ".agents/rules", rules)
    references = vault / "references"
    if references.is_dir():
        replace_link(root / ".agents/references", references)
    return log


def main(root: Optional[Path] = None) -> int:
    root = root or Path(__file__).resolve().parent.parent
    vault = resolve_vault()
    if not vault.is_dir():
        print(f"Skipped harness: no {HARNESS_FOLDER}/ folder at {vault} or in Obsidian's vault list "
              f"(sync the vault, or set {VAULT_ENV})")
        return 0
    try:
        for line in install(root, vault):
            print(line)
    except ValueError as error:
        print(f"Harness not installed: {error}", file=sys.stderr)
        return 1
    print(f"Harness installed from {vault}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
