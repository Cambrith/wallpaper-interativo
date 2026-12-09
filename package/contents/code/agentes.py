#!/usr/bin/env python3
"""Detector local e leve de agentes de IA ativos no momento (sem APIs externas)."""
import fcntl
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import time
import urllib.parse
from datetime import datetime
from pathlib import Path

CACHE_DIR = Path.home() / ".cache" / "cambrith-wallpaper"
CPU_CACHE = CACHE_DIR / "agentes_cpu.json"

STATE_LABELS = {
    "edit": "Editando código",
    "read": "Lendo arquivos",
    "run": "Executando comando",
    "think": "Pensando",
    "wait": "Aguardando você",
    "idle": "Ocioso",
}

HELPER_ARGS = (
    "--type=renderer",
    "--type=gpu-process",
    "--type=zygote",
    "--type=utility",
    "chrome_crashpad_handler",
    "--type=crashpad",
    "resource_tracker",
    "cowork-linux-helper",
    "computer-use-linux mcp",
    "minerva_os_mcp.py",
)

CLAUDE_TOOL_MAP = {
    "Edit": ("edit", "Editando"),
    "MultiEdit": ("edit", "Editando"),
    "Write": ("edit", "Criando"),
    "NotebookEdit": ("edit", "Editando"),
    "Read": ("read", "Lendo"),
    "Grep": ("read", "Buscando no código"),
    "Glob": ("read", "Explorando arquivos"),
    "Bash": ("run", "Executando comando"),
    "Agent": ("think", "Coordenando subagente"),
    "Task": ("think", "Coordenando subagente"),
    "TodoWrite": ("think", "Atualizando tarefas"),
    "AskUserQuestion": ("wait", "Aguardando escolha"),
    "WebSearch": ("read", "Pesquisando na web"),
    "WebFetch": ("read", "Lendo página web"),
}

AGY_TOOL_MAP = {
    "edit_file": ("edit", "Editando"),
    "write_file": ("edit", "Escrevendo"),
    "write_to_file": ("edit", "Escrevendo"),
    "replace_file_content": ("edit", "Editando"),
    "multi_replace_file_content": ("edit", "Editando"),
    "read_file": ("read", "Lendo"),
    "view_file": ("read", "Lendo"),
    "view_file_outline": ("read", "Analisando código"),
    "view_code_item": ("read", "Lendo código"),
    "grep_search": ("read", "Buscando no código"),
    "find_by_name": ("read", "Explorando arquivos"),
    "list_dir": ("read", "Listando pasta"),
    "search_web": ("read", "Pesquisando na web"),
    "read_url_content": ("read", "Lendo página web"),
    "read_resource": ("read", "Lendo recurso"),
    "list_resources": ("read", "Listando recursos"),
    "run_command": ("run", "Executando comando"),
    "command_status": ("run", "Verificando comando"),
    "send_command_input": ("run", "Enviando entrada"),
    "run_workflow": ("run", "Executando fluxo"),
    "call_mcp_tool": ("run", "Chamando ferramenta"),
    "invoke_subagent": ("think", "Coordenando subagente"),
    "define_subagent": ("think", "Definindo subagente"),
    "exit_plan_mode": ("think", "Revisando plano"),
    "enter_plan_mode": ("think", "Planejando"),
    "update_focus": ("think", "Focando tarefa"),
    "update_steps": ("think", "Atualizando etapas"),
    "swarm": ("think", "Coordenando enxame"),
    "send_message": ("think", "Comunicando agente"),
    "manage_task": ("think", "Gerenciando tarefa"),
    "manage_subagents": ("think", "Gerenciando subagentes"),
    "schedule": ("think", "Agendando tarefa"),
    "ask_question": ("wait", "Aguardando escolha"),
    "notify_user": ("wait", "Aguardando você"),
}

FOCUSABLE_AGENTS = {"antigravity", "claude", "nod", "minerva", "codex", "copilot", "deepseek", "cursor"}
# proxy local do free-claude-code (fcc-server), por onde a Minerva roda o Claude Code
MINERVA_PROXY_RE = re.compile(r"^https?://(?:127\.0\.0\.1|localhost|\[::1\]|0\.0\.0\.0):8082/?$")
FCC_CLIS = ("fcc-claude", "fcc-codex", "fcc-dsh", "fcc-opencode", "fcc-aider", "fcc-cline", "fcc-grok", "fcc-hermes", "fcc-muse", "fcc-pi", "fcc-agy")
SCRATCH_DIR_RE = re.compile(r"(?:claude[-_/]scratch|scratch[-_]\d{4}[-_]\d{2}[-_]\d{2}[-_])", re.IGNORECASE)


def _tail_lines(path, max_bytes=32768):
    try:
        st = path.stat()
    except OSError:
        return [], 0.0
    size = st.st_size
    try:
        with path.open("rb") as f:
            if size > max_bytes:
                f.seek(size - max_bytes)
                raw = f.read()
                nl = raw.find(b"\n")
                if nl >= 0:
                    raw = raw[nl + 1 :]
            else:
                raw = f.read()
    except OSError:
        return [], st.st_mtime
    return raw.decode("utf-8", errors="ignore").splitlines(), st.st_mtime


def _is_minerva_env(proc_dir):
    try:
        env = (proc_dir / "environ").read_bytes().split(b"\0")
    except OSError:
        return False
    for kv in env:
        if kv.startswith(b"COMPUTER_USE_LINUX_AGENT_NAME=") and kv.split(b"=", 1)[1].strip().lower() == b"minerva":
            return True
        if kv.startswith(b"ANTHROPIC_BASE_URL="):
            url = kv.split(b"=", 1)[1].decode("utf-8", errors="ignore")
            if MINERVA_PROXY_RE.match(url):
                return True
    return False


def _read_proc_list():
    uid = os.getuid()
    clk_tck = os.sysconf(os.sysconf_names["SC_CLK_TCK"]) if hasattr(os, "sysconf") else 100
    try:
        uptime_sec = float(Path("/proc/uptime").read_text().split()[0])
    except (OSError, ValueError, IndexError):
        uptime_sec = 0.0

    procs = []
    for entry in os.scandir("/proc"):
        if not entry.name.isdigit():
            continue
        pid = int(entry.name)
        p = Path(entry.path)
        try:
            st_dir = p.stat()
            if st_dir.st_uid != uid:
                continue
            cmd_raw = (p / "cmdline").read_bytes()
            if not cmd_raw:
                continue
            argv = [a for a in cmd_raw.decode("utf-8", errors="ignore").split("\x00") if a]
            if not argv:
                continue
            stat_txt = (p / "stat").read_text(errors="ignore")
            rp = stat_txt.rfind(")")
            if rp < 0:
                continue
            comm = stat_txt[stat_txt.find("(") + 1 : rp]
            fields = stat_txt[rp + 2 :].split()
            ppid = int(fields[1]) if len(fields) > 1 else 0
            utime = int(fields[11]) if len(fields) > 11 else 0
            stime = int(fields[12]) if len(fields) > 12 else 0
            starttime = int(fields[19]) if len(fields) > 19 else 0
            age_sec = max(0.0, uptime_sec - (starttime / max(1, clk_tck)))
            uptime_min = int(age_sec / 60)
            try:
                cwd = os.readlink(p / "cwd")
            except OSError:
                cwd = ""
            extra = {}
            if Path(argv[0]).name == "claude" or comm == "claude":
                # o Claude Code que a Minerva roda vai pelo proxy local do free-claude-code e se apresenta como Minerva
                extra["minerva_env"] = _is_minerva_env(p)
            procs.append(
                {
                    **extra,
                    "pid": pid,
                    "ppid": ppid,
                    "comm": comm,
                    "argv": argv,
                    "cmdline": " ".join(argv),
                    "cwd": cwd,
                    "ticks": utime + stime,
                    "uptime_min": uptime_min,
                    "start_ticks": starttime,
                    "started_at": time.time() - age_sec,
                }
            )
        except OSError:
            continue
    return procs, clk_tck


def _load_cpu_cache(path):
    try:
        data = json.loads(path.read_text())
        if isinstance(data, dict):
            return data
    except (OSError, ValueError):
        pass
    return {"ts": 0.0, "ticks": {}, "streaks": {}}


def _save_cpu_cache(path, ts, ticks_map, streaks_map=None):
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps({"ts": ts, "ticks": ticks_map, "streaks": streaks_map or {}}))
        os.replace(tmp, path)
    except OSError:
        pass


def _short_path_name(val):
    if not val:
        return ""
    p = Path(str(val))
    return p.name or str(val)


def _encode_claude_project(path_str):
    return re.sub(r"[^A-Za-z0-9]", "-", str(path_str))


def _is_scratch_workspace(path_or_slug):
    return bool(path_or_slug and SCRATCH_DIR_RE.search(str(path_or_slug)))


def _format_ago(age_sec):
    s = max(0, int(age_sec))
    if s < 60:
        return "agora"
    m = s // 60
    if m < 60:
        return f"{m}m"
    h = m // 60
    if h < 24:
        return f"{h}h"
    return f"{h // 24}d"


def _short_model(model_str):
    raw = str(model_str or "").strip()
    m = raw.lower()
    if not m:
        return ""
    for family in ("opus", "sonnet", "haiku"):
        if family in m:
            ver = re.search(rf"{family}[- ](\d+)[-.](\d+)", m)
            if ver:
                return f"{family.capitalize()} {ver.group(1)}.{ver.group(2)}"
            return family.capitalize()
    if "gemini" in m:
        ver = re.search(r"gemini[- ](\d+(?:\.\d+)?)(?:[- ]([a-z]+))?", m)
        if ver:
            sub = ver.group(2) or ""
            tier = f" {sub.capitalize()}" if sub and sub not in ("high", "low", "medium") else ""
            return f"Gemini {ver.group(1)}{tier}"
        return "Gemini"
    if "nemotron" in m:
        ver = re.search(r"nemotron[- ](\d+)(?:[- ]([a-z]+))?", m)
        if ver:
            sub = f" {ver.group(2).capitalize()}" if ver.group(2) else ""
            return f"Nemotron {ver.group(1)}{sub}"
        return "Nemotron"
    if "qwen" in m:
        ver = re.search(r"qwen[- ]?(\d+(?:\.\d+)?)", m)
        return f"Qwen {ver.group(1)}" if ver else "Qwen"
    if "llama" in m:
        ver = re.search(r"llama[- ]?(\d+(?:\.\d+)?)", m)
        return f"Llama {ver.group(1)}" if ver else "Llama"
    if "mistral" in m:
        return "Mistral"
    if "gpt-" in m or "codex" in m:
        return raw[:20]
    if "deepseek" in m:
        return "DeepSeek"
    return raw[:18]


def _format_tokens(n):
    if not n or n <= 0:
        return ""
    if n >= 1_000_000:
        return f"{n / 1_000_000:.1f}M ctx"
    if n >= 1000:
        return f"{round(n / 1000)}k ctx"
    return f"{n} ctx"


def _clean_json_str(val):
    if val is None:
        return ""
    if not isinstance(val, str):
        return str(val).strip()
    s = val.strip()
    if (s.startswith('"') and s.endswith('"')) or (s.startswith("{") or s.startswith("[")):
        try:
            parsed = json.loads(s)
            if isinstance(parsed, str):
                return parsed.strip()
            return parsed
        except ValueError:
            pass
    return s.strip('"').strip()


def _parse_agy_args(call):
    raw = call.get("arguments")
    if raw is None:
        raw = call.get("args")
    if isinstance(raw, str):
        try:
            raw = json.loads(raw)
        except ValueError:
            return {}
    return raw if isinstance(raw, dict) else {}


def _clip(txt, limit):
    s = str(txt or "").strip()
    if len(s) <= limit:
        return s
    cut = s[: max(1, limit - 1)].rstrip()
    if " " in cut and limit >= 20:
        cut = cut.rsplit(" ", 1)[0]
    return cut + "…"


def _normalize_steps(items, title_key="title"):
    out = []
    done = 0
    current = ""
    if isinstance(items, str):
        try:
            items = json.loads(items)
        except ValueError:
            items = []
    if not isinstance(items, list):
        return out, 0, 0, ""
    for item in items:
        if not isinstance(item, dict):
            continue
        t = str(_clean_json_str(item.get(title_key) or item.get("content") or item.get("title") or "")).strip()
        st = str(_clean_json_str(item.get("status") or "pending")).lower()
        if st in ("done", "completed"):
            norm_st = "done"
            done += 1
        elif st == "in_progress":
            norm_st = "in_progress"
            if not current and t:
                current = t
        elif st in ("skipped", "failed"):
            norm_st = st
        else:
            norm_st = "pending"
        if t:
            out.append({"title": t[:56], "status": norm_st})
    total = len(out)
    # mantém os passos mais relevantes para prévia compacta (em progresso + próximos)
    if len(out) > 4:
        in_prog_idx = next((i for i, s in enumerate(out) if s["status"] == "in_progress"), None)
        if in_prog_idx is not None:
            start = max(0, min(in_prog_idx - 1, len(out) - 4))
            peek = out[start : start + 4]
        else:
            peek = out[-4:]
    else:
        peek = out
    return peek, done, total, current


def _launcher_specs():
    home = Path.home()
    specs = []

    agy_bin = home / ".local" / "bin" / "antigravity"
    agy_cmd = str(agy_bin) if agy_bin.exists() else shutil.which("antigravity")
    if agy_cmd:
        specs.append({"id": "antigravity", "name": "Antigravity", "mascot": "antigravity", "cmd": [agy_cmd]})

    claude_cmd = "/usr/bin/claude-desktop" if Path("/usr/bin/claude-desktop").exists() else shutil.which("claude-desktop")
    if claude_cmd:
        specs.append({"id": "claude", "name": "Claude", "mascot": "claude", "cmd": [claude_cmd]})

    flatpak_bin = shutil.which("flatpak")
    if flatpak_bin and (
        (home / ".var" / "app" / "io.n8n.Nod").exists()
        or (home / ".local" / "share" / "applications" / "io.n8n.Nod.desktop").exists()
    ):
        specs.append({"id": "nod", "name": "Nod", "mascot": "nod", "cmd": [flatpak_bin, "run", "io.n8n.Nod"]})

    minerva_bin = home / ".local" / "bin" / "minerva"
    minerva_cmd = str(minerva_bin) if minerva_bin.exists() else shutil.which("minerva")
    if minerva_cmd:
        specs.append({"id": "minerva", "name": "Minerva", "mascot": "minerva", "cmd": [minerva_cmd]})

    for aid, name, mascot, bin_name in (
        ("codex", "Codex", "codex", "chatgpt"),
        ("copilot", "Copilot", "copilot", "github-copilot-desktop"),
        ("deepseek", "DeepSeek", "deepseek", "deepseek-harness-app"),
        ("cursor", "Cursor", "cursor", "cursor"),
    ):
        local_bin = home / ".local" / "bin" / bin_name
        cmd = str(local_bin) if local_bin.exists() else shutil.which(bin_name)
        if cmd:
            specs.append({"id": aid, "name": name, "mascot": mascot, "cmd": [cmd]})

    return specs


def _available_launchers():
    return [{"id": s["id"], "name": s["name"], "mascot": s["mascot"]} for s in _launcher_specs()]


def launch_agent(agent_id):
    aid = str(agent_id or "").strip().lower()
    spec = next((s for s in _launcher_specs() if s["id"] == aid), None)
    if not spec:
        return {"ok": False, "erro": f"Agente desconhecido ou indisponível: {aid}"}
    try:
        subprocess.Popen(
            spec["cmd"],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        return {"ok": True, "launched": aid}
    except OSError as exc:
        return {"ok": False, "erro": str(exc)}


def _has_active_cli_child(pid, children_by_ppid):
    ignored = ("mcp", "hevy-mcp-bridge", "computer-use-linux", "resource_tracker", "chrome_crashpad", "disclaimer")
    visited = {int(pid)}
    queue = list(children_by_ppid.get(int(pid), ()))
    while queue:
        ch = queue.pop()
        cl = (ch.get("cmdline") or "").lower()
        comm = (ch.get("comm") or "").lower()
        if not any(ig in cl or ig in comm for ig in ignored):
            return True
        cpid = int(ch.get("pid") or 0)
        if cpid not in visited:
            visited.add(cpid)
            queue.extend(children_by_ppid.get(cpid, ()))
    return False


def _analyze_claude_jsonl(path, now, has_live_child=False):
    lines, mtime = _tail_lines(path, max_bytes=49152)
    age = max(0.0, now - mtime)
    state = "idle"
    task = "Pronto · aguardando comando"
    subagents = 0
    project = ""
    title = ""
    model = ""
    ctx_tokens = 0
    cwd_full = ""
    steps = []
    steps_done = 0
    steps_total = 0
    current_step = ""

    active_subagents = set()
    last_kind = ""
    last_stop_reason = None
    for line in lines:
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if isinstance(d.get("cwd"), str) and d["cwd"]:
            cwd_full = d["cwd"]
            project = _short_path_name(d["cwd"])
        if d.get("type") == "custom-title" and isinstance(d.get("customTitle"), str):
            title = d["customTitle"].strip()
        elif not title and d.get("type") == "last-prompt" and isinstance(d.get("lastPrompt"), str):
            title = d["lastPrompt"].strip().splitlines()[0]
        elif d.get("type") == "api-request":
            last_kind = "thinking"
            last_stop_reason = None
            state = "think"
            task = "Gerando resposta"
        msg = d.get("message")
        if not isinstance(msg, dict):
            continue
        if isinstance(msg.get("model"), str) and msg["model"]:
            model = _short_model(msg["model"])
        usage = msg.get("usage")
        if isinstance(usage, dict):
            tot = (
                int(usage.get("input_tokens") or 0)
                + int(usage.get("cache_read_input_tokens") or 0)
                + int(usage.get("cache_creation_input_tokens") or 0)
            )
            if tot > 0:
                ctx_tokens = tot
        role = msg.get("role")
        content = msg.get("content")
        if role == "assistant":
            last_stop_reason = msg.get("stop_reason")
        if not isinstance(content, list):
            if role == "user" and isinstance(content, str):
                cleaned = content.strip()
                if cleaned and not cleaned.startswith("<"):
                    if not title:
                        title = cleaned.splitlines()[0]
                    last_kind = "user_prompt"
                    last_stop_reason = None
                    state = "think"
                    task = "Analisando pedido"
            continue
        has_tool_result = False
        user_text = ""
        for item in content:
            if not isinstance(item, dict):
                continue
            itype = item.get("type")
            if itype == "tool_use":
                tname = str(item.get("name") or "")
                tid = str(item.get("id") or "")
                if tname in ("Agent", "Task") and tid:
                    active_subagents.add(tid)
                inp = item.get("input") if isinstance(item.get("input"), dict) else {}
                if tname == "TodoWrite" and isinstance(inp.get("todos"), list):
                    steps, steps_done, steps_total, current_step = _normalize_steps(inp["todos"], title_key="content")
                if tname in CLAUDE_TOOL_MAP:
                    mapped_state, prefix = CLAUDE_TOOL_MAP[tname]
                elif tname.startswith("mcp__"):
                    short_mcp = tname.split("__")[-1].replace("_", " ").strip()
                    if "plan" in short_mcp:
                        mapped_state, prefix = "think", "Atualizando plano"
                    elif "computer" in short_mcp or "click" in short_mcp or "type" in short_mcp:
                        mapped_state, prefix = "run", "Interagindo na tela"
                    else:
                        mapped_state, prefix = "run", _clip(f"Usando {short_mcp}", 34)
                else:
                    mapped_state, prefix = "run", _clip(f"Usando {tname}" if tname else "Trabalhando", 34)
                target = inp.get("file_path") or inp.get("path") or inp.get("description") or ""
                if mapped_state in ("edit", "read") and target:
                    task = f"{prefix} {_short_path_name(target)}"
                elif tname == "TodoWrite" and current_step:
                    task = current_step
                else:
                    task = prefix
                state = mapped_state
                last_kind = "tool_use"
            elif itype == "tool_result":
                has_tool_result = True
                tid = str(item.get("tool_use_id") or "")
                active_subagents.discard(tid)
                last_kind = "tool_result"
                last_stop_reason = None
            elif itype == "thinking" and role == "assistant":
                state = "think"
                task = "Raciocinando"
                last_kind = "thinking"
            elif itype == "text":
                if role == "assistant":
                    last_kind = "text"
                elif role == "user" and isinstance(item.get("text"), str):
                    txt = item["text"].strip()
                    if txt and not txt.startswith("<"):
                        user_text = txt
        if role == "user" and user_text and not has_tool_result:
            if not title:
                title = user_text.splitlines()[0]
            last_kind = "user_prompt"
            last_stop_reason = None
            state = "think"
            task = "Analisando pedido"

    subagents = len(active_subagents)

    if state == "wait":
        if age > 300:
            state = "idle"
            task = "Pronto · aguardando pedido"
    elif last_stop_reason in ("end_turn", "stop_sequence"):
        state = "idle"
        task = "Pronto · aguardando pedido"
    elif last_kind == "tool_use":
        if not has_live_child and age > 45:
            state = "idle"
            task = "Sessão aberta"
    elif last_kind == "tool_result":
        if age <= 25:
            state = "think"
            task = "Analisando resultado"
        else:
            state = "idle"
            task = "Sessão aberta"
    elif last_kind in ("user_prompt", "thinking"):
        if age > 60:
            state = "idle"
            task = "Sessão aberta"
    elif last_kind == "text" and age > 12:
        state = "idle"
        task = "Pronto · aguardando pedido"

    if _is_scratch_workspace(cwd_full) or _is_scratch_workspace(path.parent.name):
        project = "Desktop"
        cwd_full = ""
    elif not project:
        raw_parent = path.parent.name.strip("-")
        parts = [x for x in raw_parent.split("-") if x and x not in ("home", "cambrith", "Projetos", "Documentos")]
        project = "-".join(parts[-2:]) if len(parts) >= 2 else (parts[-1] if parts else "Claude")

    meta_parts = [p for p in (model, _format_tokens(ctx_tokens)) if p]
    focus = current_step or (task if state != "idle" else (title or task))
    return {
        "state": state,
        "task": task,
        "focus": focus[:64],
        "subagents": subagents,
        "project": project,
        "title": title[:64],
        "meta": " · ".join(meta_parts),
        "session_id": path.stem,
        "cwd": cwd_full,
        "mtime": mtime,
        "steps_done": steps_done,
        "steps_total": steps_total,
        "steps": steps,
    }


def _find_claude_session_file(claude_dir, resume_id="", project_dir="", exclude=(), strict=False):
    proj_root = claude_dir / "projects"
    if not proj_root.exists():
        return None
    if resume_id:
        for hit in proj_root.glob(f"*/{resume_id}.jsonl"):
            return hit
        if strict:
            return None
    if project_dir:
        enc = _encode_claude_project(project_dir)
        cand = proj_root / enc
        if cand.exists():
            files = sorted(
                (f for f in cand.glob("*.jsonl") if f.stem not in exclude),
                key=lambda p: p.stat().st_mtime,
                reverse=True,
            )
            if files:
                return files[0]
    if strict:
        # sem id nem pasta exata: não "pega emprestada" a sessão mais recente de outro projeto
        return None
    try:
        dirs = sorted(
            (Path(e.path) for e in os.scandir(proj_root) if e.is_dir()),
            key=lambda d: d.stat().st_mtime,
            reverse=True,
        )[:10]
    except OSError:
        dirs = []
    all_files = []
    for d in dirs:
        for f in d.glob("*.jsonl"):
            try:
                all_files.append((f.stat().st_mtime, f))
            except OSError:
                continue
    all_files.sort(reverse=True)
    return all_files[0][1] if all_files else None


def _active_agy_locks(agy_dir, limit=12):
    pres_dir = agy_dir / "presence"
    if not pres_dir.exists():
        return set()
    lock_files = []
    try:
        for e in os.scandir(pres_dir):
            if e.name.endswith(".lock") and e.is_file():
                try:
                    lock_files.append((e.stat().st_mtime, Path(e.path)))
                except OSError:
                    continue
    except OSError:
        return set()
    lock_files.sort(reverse=True)
    locked = set()
    for _, lp in lock_files[:limit]:
        try:
            mode = "rb+" if os.access(lp, os.W_OK) else "rb"
            with lp.open(mode) as f:
                try:
                    fcntl.flock(f.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                    fcntl.flock(f.fileno(), fcntl.LOCK_UN)
                except BlockingIOError:
                    locked.add(lp.stem)
        except OSError:
            continue
    return locked


def _parse_workspace_uri(raw_uris):
    if not raw_uris:
        return "", ""
    try:
        parsed = json.loads(raw_uris) if isinstance(raw_uris, str) else raw_uris
    except ValueError:
        return "", ""
    if not isinstance(parsed, list) or not parsed:
        return "", ""
    first = str(parsed[0] or "").strip()
    if not first:
        return "", ""
    if first.startswith("file://"):
        path_str = urllib.parse.unquote(first[7:]).rstrip("/")
    else:
        path_str = urllib.parse.unquote(first).rstrip("/")
    if not path_str or _is_scratch_workspace(path_str):
        return "", ""
    return path_str, _short_path_name(path_str)


def _read_agy_summaries(agy_dir, limit=12):
    db_path = agy_dir / "conversation_summaries.db"
    if not db_path.exists():
        return []
    rows_out = []
    running_subagents = {}
    try:
        conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=0.4)
        try:
            cur = conn.execute(
                "SELECT conversation_id, title, step_count, last_modified_time, status, "
                "workspace_uris, not_fully_idle, parent_conversation_id, killed "
                "FROM conversation_summaries "
                "ORDER BY last_modified_time DESC LIMIT ?",
                (max(limit * 3, 24),),
            )
            full_rows = cur.fetchall()
            has_ext = True
        except sqlite3.OperationalError:
            cur = conn.execute(
                "SELECT conversation_id, title, step_count, last_modified_time, status "
                "FROM conversation_summaries "
                "ORDER BY last_modified_time DESC LIMIT ?",
                (limit,),
            )
            full_rows = [(cid, title, steps, lm, status, "", 0, "", 0) for cid, title, steps, lm, status in cur.fetchall()]
            has_ext = False

        for row in full_rows:
            cid, title, steps, lm, status, ws_uris, nfi, parent_cid, killed = row
            if killed:
                continue
            is_running = str(status or "") == "CASCADE_RUN_STATUS_RUNNING" or (has_ext and bool(nfi))
            pcid = str(parent_cid or "").strip()
            if pcid:
                if is_running:
                    running_subagents[pcid] = running_subagents.get(pcid, 0) + 1
                continue
            ts = 0.0
            if lm:
                try:
                    cleaned = re.sub(r"(\.\d{6})\d+", r"\1", str(lm).replace(" ", "T"))
                    ts = datetime.fromisoformat(cleaned).timestamp()
                except ValueError:
                    ts = 0.0
            cwd_str, proj_str = _parse_workspace_uri(ws_uris)
            rows_out.append(
                {
                    "id": str(cid or ""),
                    "title": str(title or "").strip(),
                    "steps": int(steps or 0),
                    "mtime": ts,
                    "running": is_running,
                    "cwd": cwd_str,
                    "project": proj_str,
                    "subagents": 0,
                }
            )
        conn.close()
    except sqlite3.Error:
        pass
    for item in rows_out:
        item["subagents"] = running_subagents.get(item["id"], 0)
    return rows_out[:limit]


def _pick_agy_transcript(agy_dir, summaries, active_locks):
    brain = agy_dir / "brain"
    if not brain.exists():
        return None, None
    candidates = []
    seen = set()

    def add_cand(cid, sum_obj):
        if not cid or cid in seen:
            return
        seen.add(cid)
        p = brain / cid / ".system_generated" / "logs" / "transcript.jsonl"
        if p.exists():
            try:
                candidates.append((p.stat().st_mtime, p, sum_obj))
            except OSError:
                pass

    for s in summaries:
        if s["running"]:
            add_cand(s["id"], s)
    for lid in active_locks:
        matched = next((s for s in summaries if s["id"] == lid), None)
        add_cand(lid, matched)
    for s in summaries[:4]:
        add_cand(s["id"], s)

    if candidates:
        # prioriza execução ativa; senão mais recente com lock ou mtime
        running_cands = [c for c in candidates if c[2] and c[2]["running"]]
        if running_cands:
            running_cands.sort(key=lambda x: x[0], reverse=True)
            return running_cands[0][1], running_cands[0][2]
        locked_cands = [c for c in candidates if c[1].parent.parent.parent.name in active_locks]
        if locked_cands:
            locked_cands.sort(key=lambda x: x[0], reverse=True)
            return locked_cands[0][1], locked_cands[0][2]
        candidates.sort(key=lambda x: x[0], reverse=True)
        return candidates[0][1], candidates[0][2]

    # fallback apenas quando não há DB (ex.: testes isolados)
    files = []
    for p in brain.glob("*/.system_generated/logs/transcript.jsonl"):
        try:
            files.append((p.stat().st_mtime, p))
        except OSError:
            continue
    if not files:
        return None, None
    files.sort(reverse=True)
    cid = files[0][1].parent.parent.parent.name
    matched = next((s for s in summaries if s["id"] == cid), None)
    return files[0][1], matched


def _analyze_agy_transcript(agy_dir, now, summaries=None, active_locks=None):
    summaries = summaries if summaries is not None else _read_agy_summaries(agy_dir, limit=8)
    active_locks = active_locks if active_locks is not None else _active_agy_locks(agy_dir)

    latest, matched_sum = _pick_agy_transcript(agy_dir, summaries, active_locks)
    if not matched_sum and summaries:
        matched_sum = next((s for s in summaries if s["running"]), None) or summaries[0]

    if not latest:
        title = matched_sum["title"] if matched_sum else ""
        project = matched_sum["project"] if matched_sum else ""
        cwd = matched_sum["cwd"] if matched_sum else ""
        db_running = bool(matched_sum and matched_sum["running"])
        meta = f"{matched_sum['steps']} passos" if matched_sum and matched_sum["steps"] > 0 else ""
        state = "think" if db_running else "idle"
        task = "Processando tarefa" if db_running else "IDE aberto"
        return {
            "state": state,
            "task": task,
            "focus": title or task,
            "subagents": matched_sum["subagents"] if matched_sum else 0,
            "project": project,
            "cwd": cwd,
            "title": title[:64],
            "meta": meta,
            "age": max(0.0, now - matched_sum["mtime"]) if matched_sum and matched_sum["mtime"] > 0 else 999999.0,
            "steps_done": 0,
            "steps_total": 0,
            "steps": [],
        }

    lines, mtime = _tail_lines(latest, max_bytes=163840)
    age = max(0.0, now - mtime) if mtime > 0 else 999999.0
    title = matched_sum["title"] if matched_sum else ""
    project = matched_sum["project"] if matched_sum else ""
    cwd = matched_sum["cwd"] if matched_sum else ""
    db_running = bool(matched_sum and matched_sum["running"])
    db_subagents = matched_sum["subagents"] if matched_sum else 0

    state = "idle"
    task = "Pronto no editor"
    subagents = 0
    model = ""
    ctx_tokens = 0
    live_focus = ""
    steps = []
    steps_done = 0
    steps_total = 0
    current_step = ""
    last_type = ""
    had_tool_calls = False

    for line in lines:
        try:
            d = json.loads(line)
        except ValueError:
            continue
        t = str(d.get("type") or "")
        last_type = t
        if isinstance(d.get("model"), str) and d["model"]:
            model = _short_model(d["model"])
        if d.get("input_tokens") or d.get("cache_read_tokens"):
            tot = int(d.get("input_tokens") or 0) + int(d.get("cache_read_tokens") or 0)
            if tot > 0:
                ctx_tokens = tot

        if t == "USER_INPUT":
            state = "think"
            task = "Analisando pedido"
            had_tool_calls = False
        elif t == "PLANNER_RESPONSE":
            tc = d.get("tool_calls") or d.get("toolCalls")
            if isinstance(tc, list) and tc:
                had_tool_calls = True
                for call in tc:
                    if not isinstance(call, dict):
                        continue
                    name = str(call.get("name") or "")
                    args = _parse_agy_args(call)
                    if name == "invoke_subagent":
                        subagents += 1
                    if name == "update_focus":
                        f_val = _clean_json_str(args.get("focus"))
                        if f_val:
                            live_focus = str(f_val)
                        continue
                    if name == "update_steps":
                        steps, steps_done, steps_total, current_step = _normalize_steps(args.get("steps"), title_key="title")
                        continue

                    mapped_state, prefix = AGY_TOOL_MAP.get(name, ("run", f"Usando {name}" if name else "Trabalhando"))
                    state = mapped_state
                    if mapped_state in ("edit", "read"):
                        target = args.get("Path") or args.get("AbsolutePath") or args.get("TargetFile") or args.get("DirectoryPath") or ""
                        target_clean = _clean_json_str(target)
                        if target_clean:
                            task = f"{prefix} {_short_path_name(target_clean)}"
                        elif name == "search_web" and args.get("query"):
                            task = f"Pesquisando: {str(_clean_json_str(args.get('query')))[:28]}"
                        else:
                            task = prefix
                    elif name == "run_command" and args.get("toolSummary"):
                        task = _clip(_clean_json_str(args.get("toolSummary")), 42)
                    elif name == "invoke_subagent" and args.get("Role"):
                        task = f"Subagente: {_clip(_clean_json_str(args.get('Role')), 28)}"
                    else:
                        task = prefix
            else:
                had_tool_calls = False
                if db_running or age <= 12:
                    state = "think"
                    task = "Respondendo"
                else:
                    state = "idle"
                    task = "Pronto no editor"

    total_subs = max(db_subagents, subagents if (db_running or age <= 45) else 0)

    if db_running:
        if last_type in ("GENERIC", "USER_INPUT") or (state == "idle"):
            state = "think"
            task = current_step or live_focus or ("Analisando resultados" if last_type == "GENERIC" else "Analisando pedido")
        elif last_type == "PLANNER_RESPONSE" and not had_tool_calls:
            state = "think"
            task = current_step or live_focus or "Respondendo"
    else:
        if state == "wait":
            if age > 300:
                state = "idle"
                task = "Pronto no editor"
        elif age > 25:
            state = "idle"
            task = "Pronto no editor"

    if state == "wait":
        focus = f"{task} · {title}" if title else task
    elif state != "idle":
        focus = current_step or live_focus or (task if task not in ("Trabalhando", "Pensando", "Respondendo") else "") or title or task
    else:
        focus = title or task

    meta_parts = [p for p in (model, _format_tokens(ctx_tokens)) if p]
    if not ctx_tokens and matched_sum and matched_sum["steps"] > 0:
        meta_parts.append(f"{matched_sum['steps']} passos")

    return {
        "state": state,
        "task": _clip(task, 46),
        "focus": _clip(focus, 64),
        "subagents": total_subs,
        "project": project,
        "cwd": cwd,
        "title": _clip(title, 64),
        "meta": " · ".join(meta_parts),
        "age": age,
        "steps_done": steps_done,
        "steps_total": steps_total,
        "steps": steps,
    }


def _analyze_nod_session(nod_dir, now, midnight_ts=0.0):
    empty = {
        "has_sessions": False,
        "state": "idle",
        "task": "Aberto · pronto",
        "title": "",
        "meta": "",
        "age": 999999.0,
        "mtime": 0.0,
        "recent": [],
        "sessions_today": 0,
    }
    profiles_dir = nod_dir / "config" / "nod" / "profiles"
    if not profiles_dir.exists():
        return empty

    sess_files = []
    try:
        for prof in os.scandir(profiles_dir):
            if not prof.is_dir(follow_symlinks=False):
                continue
            sess_root = Path(prof.path) / "sessions"
            if not sess_root.exists():
                continue
            for sdir in os.scandir(sess_root):
                if not sdir.is_dir(follow_symlinks=False):
                    continue
                for jf in os.scandir(sdir.path):
                    if jf.name.endswith(".jsonl") and jf.is_file():
                        try:
                            sess_files.append((jf.stat().st_mtime, Path(jf.path)))
                        except OSError:
                            continue
    except OSError:
        return empty

    if not sess_files:
        return empty

    sess_files.sort(reverse=True)
    sessions_today = sum(1 for mt, _ in sess_files if midnight_ts and mt >= midnight_ts)

    def parse_file(path, mtime):
        lines, _ = _tail_lines(path, max_bytes=32768)
        age = max(0.0, now - mtime)
        model = ""
        title = ""
        last_event = ""
        last_tool = ""
        for line in lines:
            try:
                d = json.loads(line)
            except ValueError:
                continue
            t = d.get("type") or ""
            ct = d.get("customType") or ""
            if t == "model_change" and d.get("modelId"):
                model = _short_model(d["modelId"])
            elif t == "custom" and ct == "nod-request":
                last_event = "request"
            elif t == "message":
                msg = d.get("message")
                if not isinstance(msg, dict):
                    continue
                role = msg.get("role")
                content = msg.get("content")
                if role == "user":
                    last_event = "user"
                    if isinstance(content, list):
                        for item in content:
                            if isinstance(item, dict) and item.get("type") == "text" and item.get("text"):
                                first_ln = str(item["text"]).strip().splitlines()[0]
                                if first_ln and not first_ln.startswith("<"):
                                    title = _clip(first_ln, 56)
                                break
                    elif isinstance(content, str):
                        first_ln = content.strip().splitlines()[0]
                        if first_ln and not first_ln.startswith("<"):
                            title = _clip(first_ln, 56)
                elif role == "toolResult":
                    last_event = "tool_result"
                elif role == "assistant":
                    stop = str(msg.get("stopReason") or msg.get("stop_reason") or "").strip()
                    if stop == "toolUse" or (isinstance(content, list) and any(isinstance(x, dict) and x.get("type") == "toolCall" for x in content)):
                        last_event = "tool_use"
                        if isinstance(content, list):
                            for item in content:
                                if isinstance(item, dict) and item.get("type") == "toolCall":
                                    last_tool = str(item.get("name") or item.get("toolName") or "").strip()
                    elif stop in ("stop", "end_turn", "error", "aborted"):
                        last_event = "done"
                    elif isinstance(content, list) and any(isinstance(x, dict) and x.get("type") in ("thinking", "text") for x in content):
                        last_event = "streaming"

        if last_event == "done":
            st, task = "idle", "Aberto · pronto"
        elif last_event == "tool_use" and age <= 300:
            st = "run"
            task = f"Executando: {_clip(last_tool, 26)}" if last_tool else "Executando fluxo"
        elif last_event in ("request", "user", "tool_result", "streaming") and age <= 180:
            st, task = "think", "Processando fluxo"
        else:
            st, task = "idle", "Aberto · pronto"
        return st, task, title, model, age

    latest_mt, latest_path = sess_files[0]
    st, task, title, model, age = parse_file(latest_path, latest_mt)

    recent = []
    for mt, p in sess_files[:3]:
        rst, _, rtitle, rmodel, _ = parse_file(p, mt)
        recent.append(
            {
                "id": "nod",
                "agent": "Nod",
                "mascot": "nod",
                "title": rtitle or "Sessão Nod",
                "project": "Fluxos",
                "ago": _format_ago(now - mt),
                "mtime": mt,
                "running": rst != "idle",
                "meta": rmodel,
                "resume_cmd": "",
                "cwd": "",
            }
        )

    return {
        "has_sessions": True,
        "state": st,
        "task": task,
        "title": title,
        "meta": model,
        "age": age,
        "mtime": latest_mt,
        "recent": recent,
        "sessions_today": sessions_today,
    }


def _claude_registry(claude_dir):
    """Lê ~/.claude/sessions/<pid>.json: id exato da sessão, pasta, nome e status (busy/idle) de cada processo."""
    reg = {}
    sess_dir = claude_dir / "sessions"
    try:
        it = list(os.scandir(sess_dir))
    except OSError:
        return reg
    for e in it:
        if not e.name.endswith(".json"):
            continue
        stem = e.name[:-5]
        if not stem.isdigit():
            continue
        try:
            data = json.loads(Path(e.path).read_text())
        except (OSError, ValueError):
            continue
        if isinstance(data, dict):
            reg[int(stem)] = data
    return reg


def _claude_registry_entry(reg, proc):
    data = reg.get(int(proc.get("pid") or 0))
    if not data:
        return None
    ps = str(data.get("procStart") or "")
    if ps and proc.get("start_ticks") is not None and ps != str(proc.get("start_ticks")):
        return None  # PID reaproveitado por outro processo: registro antigo
    return data


CODEX_IGNORED_SUBCMDS = {
    "app-server",
    "mcp-server",
    "mcp",
    "login",
    "logout",
    "completion",
    "debug",
    "sandbox",
    "features",
    "apply",
    "a",
    "cloud",
    "help",
    "responses-api-proxy",
    "proto",
    "stdio-to-uds",
    "generate-ts",
    "generate-json-schema",
}
CODEX_SUBCMDS = CODEX_IGNORED_SUBCMDS | {"exec", "e", "resume", "fork", "review"}


def _minerva_voice_snapshot(sock_path, timeout=0.25):
    """Primeira linha que o daemon do Modo Voz manda ao conectar: {"t": "snapshot", "state": ..., "detail": ...}."""
    if not sock_path:
        return {}
    import socket

    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sk:
            sk.settimeout(timeout)
            sk.connect(str(sock_path))
            buf = b""
            while b"\n" not in buf and len(buf) < 262144:
                chunk = sk.recv(65536)
                if not chunk:
                    break
                buf += chunk
        d = json.loads(buf.split(b"\n", 1)[0].decode("utf-8", errors="ignore"))
        return d if isinstance(d, dict) and d.get("t") == "snapshot" else {}
    except (OSError, ValueError):
        return {}


def _minerva_owner(proc, by_pid, max_depth=12):
    """Quem lançou este Claude Code: ("dev", pid do pai Minerva) para o Minerva Dev (app ou terminal),
    ("voice", pid) para o Modo Voz, ou ("", 0) quando é o Claude do próprio usuário."""
    seen = set()
    q = by_pid.get(proc.get("ppid"))
    depth = 0
    while q and depth < max_depth and q["pid"] not in seen:
        seen.add(q["pid"])
        cl = q.get("cmdline") or ""
        a0 = Path(q["argv"][0]).name if q.get("argv") else q.get("comm", "")
        if "-m minerva_dev" in cl or a0 in FCC_CLIS or a0 == "minerva_dev":
            return "dev", q["pid"]
        # o app da Minerva (Open WebUI / auren_app) só abre o Claude Code no modo Dev
        if "open_webui.main:app" in cl or any(x.endswith("auren_app.py") for x in (q.get("argv") or [])[1:]):
            return "dev", q["pid"]
        if "-m minerva_voice" in cl or "jarvis serve" in cl:
            return "voice", q["pid"]
        q = by_pid.get(q.get("ppid"))
        depth += 1
    if proc.get("minerva_env"):
        return "dev", 0
    return "", 0


def _codex_subcmd(argv):
    for a in (argv or [])[1:]:
        if a in CODEX_SUBCMDS:
            return a
        if a in ("--version", "-V", "--help", "-h"):
            return "help"
    return ""


def _codex_rollouts(codex_dir, now, max_age=6 * 3600, limit=24):
    """Sessões recentes do Codex (CLI, app e extensão) com estado real do turno a partir do rollout."""
    root = codex_dir / "sessions"
    day_dirs = []
    try:
        for y in sorted((e for e in os.scandir(root) if e.is_dir()), key=lambda e: e.name, reverse=True)[:2]:
            for m in sorted((e for e in os.scandir(y.path) if e.is_dir()), key=lambda e: e.name, reverse=True)[:2]:
                for d in sorted((e for e in os.scandir(m.path) if e.is_dir()), key=lambda e: e.name, reverse=True)[:3]:
                    day_dirs.append(d.path)
    except OSError:
        return []
    files = []
    for d in day_dirs:
        try:
            for e in os.scandir(d):
                if e.name.endswith(".jsonl"):
                    try:
                        mt = e.stat().st_mtime
                    except OSError:
                        continue
                    if now - mt <= max_age:
                        files.append((mt, Path(e.path)))
        except OSError:
            continue
    # conversa antiga retomada continua gravando no rollout do dia em que nasceu: o índice de threads acha essas
    seen = {str(pth) for _, pth in files}
    db = codex_dir / "state_5.sqlite"
    if db.exists():
        try:
            conn = sqlite3.connect(f"file:{db}?mode=ro", uri=True, timeout=0.3)
            try:
                rows = conn.execute(
                    "SELECT rollout_path FROM threads WHERE updated_at >= ? ORDER BY updated_at DESC LIMIT ?", (int(now - max_age), limit)
                ).fetchall()
            finally:
                conn.close()
        except sqlite3.Error:
            rows = []
        for (rp,) in rows:
            if not rp or rp in seen:
                continue
            try:
                mt = os.stat(rp).st_mtime
            except OSError:
                continue
            if now - mt <= max_age:
                seen.add(rp)
                files.append((mt, Path(rp)))
    files.sort(reverse=True)
    out = []
    for mtime, path in files[:limit]:
        meta = {}
        try:
            with path.open("rb") as f:
                first = f.readline(262144)
            d0 = json.loads(first.decode("utf-8", errors="ignore"))
            if d0.get("type") == "session_meta" and isinstance(d0.get("payload"), dict):
                meta = d0["payload"]
        except (OSError, ValueError):
            pass
        # cada turno grava contexto grande (ferramentas, estado do mundo): o início do turno pode estar a >64 KB do fim
        for span in (65536, 524288, 4194304):
            lines, _ = _tail_lines(path, max_bytes=span)
            if any('"task_started"' in ln or '"task_complete"' in ln or '"turn_aborted"' in ln for ln in lines):
                break
        open_turn = None
        state, task = "think", "Raciocinando"
        title = ""
        for line in lines:
            try:
                d = json.loads(line)
            except ValueError:
                continue
            pl = d.get("payload") if isinstance(d.get("payload"), dict) else {}
            t, pt = d.get("type"), pl.get("type")
            if t == "event_msg" and pt == "task_started":
                open_turn = True
                state, task = "think", "Analisando pedido"
            elif t == "event_msg" and pt in ("task_complete", "turn_aborted"):
                open_turn = False
            elif t == "event_msg" and pt in ("exec_approval_request", "apply_patch_approval_request", "request_user_input"):
                state, task = "wait", "Aguardando aprovação"
            elif t == "event_msg" and pt == "user_message" and isinstance(pl.get("message"), str):
                txt = pl["message"].strip()
                if txt and not txt.startswith("<"):
                    title = txt.splitlines()[0]
            elif t == "response_item" and pt in ("function_call", "custom_tool_call", "local_shell_call"):
                name = str(pl.get("name") or "")
                if "apply_patch" in name or "edit" in name or "write" in name:
                    state, task = "edit", "Editando arquivos"
                elif "exec" in name or "shell" in name or "bash" in name or pt == "local_shell_call":
                    state, task = "run", "Executando comando"
                else:
                    state, task = "read", _clip(f"Usando {name}" if name else "Analisando projeto", 34)
            elif t == "response_item" and pt == "reasoning":
                state, task = "think", "Raciocinando"
            elif t == "response_item" and pt == "message" and pl.get("role") == "assistant":
                state, task = "think", "Respondendo"
        cwd = str(meta.get("cwd") or "")
        origin = str(meta.get("originator") or "")
        started = 0.0
        ts = str(meta.get("timestamp") or "")
        if ts:
            try:
                started = datetime.fromisoformat(ts.replace("Z", "+00:00")).timestamp()
            except ValueError:
                started = 0.0
        roots = meta.get("runtime_workspace_roots") if isinstance(meta.get("runtime_workspace_roots"), list) else []
        out.append(
            {
                "roots": [str(x) for x in roots],
                "id": str(meta.get("id") or path.stem),
                "path": path,
                "mtime": mtime,
                "age": max(0.0, now - mtime),
                "cwd": cwd,
                "origin": origin,
                "started": started,
                "open": bool(open_turn),
                "state": state,
                "task": task,
                "title": title,
            }
        )
    return out


def _codex_titles(codex_dir, ids):
    """id -> título da conversa."""
    if not ids:
        return {}
    db = codex_dir / "state_5.sqlite"
    if not db.exists():
        return {}
    out = {}
    try:
        conn = sqlite3.connect(f"file:{db}?mode=ro", uri=True, timeout=0.3)
        try:
            q = "SELECT id, COALESCE(NULLIF(name,''), NULLIF(title,''), first_user_message) FROM threads WHERE id IN (%s)" % ",".join("?" * len(ids))
            for tid, ttl in conn.execute(q, list(ids)):
                if ttl:
                    out[str(tid)] = str(ttl).strip().splitlines()[0]
        finally:
            conn.close()
    except sqlite3.Error:
        pass
    return out


def _copilot_sessions(copilot_dir, now, max_age=6 * 3600, limit=8):
    root = copilot_dir / "session-state"
    cands = []
    try:
        for e in os.scandir(root):
            if not e.is_dir():
                continue
            ev = Path(e.path) / "events.jsonl"
            try:
                mt = ev.stat().st_mtime
            except OSError:
                continue
            if now - mt <= max_age:
                cands.append((mt, Path(e.path)))
    except OSError:
        return []
    cands.sort(reverse=True)
    out = []
    for mtime, sdir in cands[:limit]:
        name, cwd = "", ""
        try:
            for ln in (sdir / "workspace.yaml").read_text(errors="ignore").splitlines():
                if ln.startswith("name:"):
                    name = ln.split(":", 1)[1].strip().strip('"')
                elif ln.startswith("cwd:"):
                    cwd = ln.split(":", 1)[1].strip().strip('"')
        except OSError:
            pass
        lines, _ = _tail_lines(sdir / "events.jsonl", max_bytes=65536)
        busy = False
        shut = False
        state, task = "think", "Pensando"
        for line in lines:
            try:
                d = json.loads(line)
            except ValueError:
                continue
            t = str(d.get("type") or "")
            data = d.get("data") if isinstance(d.get("data"), dict) else {}
            if t in ("assistant.turn_start", "user.message"):
                busy, shut = True, False
                state, task = "think", "Pensando"
            elif t == "tool.execution_start":
                busy = True
                tn = str(data.get("toolName") or data.get("name") or "")
                low = tn.lower()
                if "edit" in low or "write" in low or "create" in low:
                    state, task = "edit", "Editando arquivos"
                elif "bash" in low or "shell" in low or "command" in low:
                    state, task = "run", "Executando comando"
                elif tn:
                    state, task = "read", _clip(f"Usando {tn}", 34)
            elif t in ("permission.requested", "user_input.requested", "external_tool.requested"):
                state, task = "wait", "Aguardando você"
            elif t in ("assistant.turn_end", "session.idle"):
                busy = False
            elif t == "session.shutdown":
                busy, shut = False, True
        out.append(
            {
                "id": sdir.name,
                "mtime": mtime,
                "age": max(0.0, now - mtime),
                "title": name,
                "cwd": "" if "/.copilot/chats/" in cwd else cwd,
                "busy": busy,
                "shutdown": shut,
                "state": state,
                "task": task,
            }
        )
    return out


def _dsh_sessions(dsh_dir, now, max_age=3600):
    root = dsh_dir / "sessions"
    out = []
    try:
        for wdir in os.scandir(root):
            if not wdir.is_dir():
                continue
            for sdir in os.scandir(wdir.path):
                if not sdir.is_dir() or not sdir.name.startswith("session-"):
                    continue
                best = 0.0
                for f in os.scandir(sdir.path):
                    if f.name.startswith("session.") and not f.name.endswith(".lock"):
                        try:
                            best = max(best, f.stat().st_mtime)
                        except OSError:
                            pass
                if best and now - best <= max_age:
                    out.append({"id": sdir.name[8:], "mtime": best, "age": now - best})
    except OSError:
        return []
    out.sort(key=lambda x: x["mtime"], reverse=True)
    return out


# agentes CLI genéricos: nome do executável (ou trecho do caminho do script) -> (id, nome, mascote)
GENERIC_CLI_AGENTS = (
    (("cursor-agent",), "cursor-agent", "cursor", "Cursor Agent", "cursor"),
    (("opencode",), "/opencode", "opencode", "OpenCode", "opencode"),
    (("aider",), "/aider", "aider", "Aider", "aider"),
    (("goose",), "", "goose", "Goose", "goose"),
    (("hermes",), "", "hermes", "Hermes", "hermes"),
    (("qwen",), "@qwen-code/", "qwen", "Qwen Code", "qwen"),
    (("kiro-cli", "kiro"), "", "kiro", "Kiro", "kiro"),
    (("grok",), "@vibe-kit/grok", "grok", "Grok CLI", "grok"),
    (("cline",), "/cline/", "cline", "Cline", "cline"),
    (("amp",), "@sourcegraph/amp", "amp", "Amp", "amp"),
    (("crush",), "", "crush", "Crush", "generic"),
    (("windsurf",), "", "windsurf", "Windsurf", "windsurf"),
    (("mistral-vibe", "vibe"), "mistral_vibe", "mistral", "Mistral Vibe", "mistral"),
    (("pplx", "perplexity"), "", "perplexity", "Perplexity", "perplexity"),
    (("pi",), "@mariozechner/pi", "pi", "Pi", "pi"),
)


STATE_RANK = {"wait": 5, "edit": 4, "run": 3, "read": 2, "think": 1, "idle": 0}


def _group_agents(entries):
    """Um mascote por agente: junta as sessões do mesmo agente e organiza suas tarefas dentro dele."""
    groups = {}
    for e in entries:
        groups.setdefault(e["id"], []).append(e)
    out = []
    for aid, items in groups.items():
        items.sort(key=lambda x: (-STATE_RANK.get(x["state"], 0), -float(x.get("_mtime") or 0.0), x.get("project") or ""))
        lead = dict(items[0])
        lead.pop("_mtime", None)
        sessions = []
        for it in items:
            sessions.append(
                {
                    "key": it["key"],
                    "state": it["state"],
                    "state_label": it["state_label"],
                    "project": it["project"],
                    "title": it["title"],
                    "task": it["task"],
                    "focus": it["focus"],
                    "meta": it["meta"],
                    "resume_cmd": it["resume_cmd"],
                    "cwd": it["cwd"],
                    "subagents": it["subagents"],
                    "steps_done": it["steps_done"],
                    "steps_total": it["steps_total"],
                }
            )
        lead["key"] = aid
        lead["sessions"] = sessions
        lead["count"] = len(sessions)
        lead["active_count"] = sum(1 for s in sessions if s["state"] != "idle")
        lead["subagents"] = sum(int(s["subagents"] or 0) for s in sessions)
        lead["uptime_min"] = max(int(it.get("uptime_min") or 0) for it in items)
        out.append(lead)
    out.sort(key=lambda a: (a["state"] == "idle", a["priority"], a["name"]))
    return out


def _shallow_latest_mtime(path, max_depth=2):
    best = 0.0
    if not path.exists():
        return best
    stack = [(path, 0)]
    while stack:
        cur, depth = stack.pop()
        try:
            for e in os.scandir(cur):
                try:
                    best = max(best, e.stat().st_mtime)
                except OSError:
                    pass
                if depth < max_depth and e.is_dir(follow_symlinks=False):
                    stack.append((Path(e.path), depth + 1))
        except OSError:
            continue
    return best


def _build_entry(
    agent_id,
    key,
    name,
    mascot,
    state,
    project,
    task,
    priority,
    uptime_min=0,
    focus="",
    title="",
    meta="",
    resume_cmd="",
    cwd="",
    subagents=0,
    steps_done=0,
    steps_total=0,
    steps=None,
):
    return {
        "id": agent_id,
        "key": key,
        "name": name,
        "mascot": mascot,
        "state": state,
        "state_label": STATE_LABELS.get(state, "Ocioso"),
        "project": project,
        "task": task,
        "focus": focus or title or task,
        "title": title,
        "meta": meta,
        "resume_cmd": resume_cmd,
        "cwd": cwd,
        "subagents": int(subagents or 0),
        "uptime_min": int(uptime_min or 0),
        "priority": priority,
        "steps_done": int(steps_done or 0),
        "steps_total": int(steps_total or 0),
        "steps": steps if isinstance(steps, list) else [],
        "can_focus": agent_id in FOCUSABLE_AGENTS,
    }


def collect_agents(
    procs=None,
    clk_tck=100,
    claude_dir=None,
    agy_dir=None,
    codex_dir=None,
    nod_dir=None,
    copilot_dir=None,
    dsh_dir=None,
    cpu_cache_path=CPU_CACHE,
    now=None,
    voice_socket=None,
):
    now = time.time() if now is None else float(now)
    if voice_socket is None:
        voice_socket = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}") / "minerva" / "voice.sock"
    claude_dir = Path(claude_dir) if claude_dir else Path.home() / ".claude"
    agy_dir = Path(agy_dir) if agy_dir else Path.home() / ".gemini" / "antigravity"
    codex_dir = Path(codex_dir) if codex_dir else Path.home() / ".codex"
    nod_dir = Path(nod_dir) if nod_dir else Path.home() / ".var" / "app" / "io.n8n.Nod"
    copilot_dir = Path(copilot_dir) if copilot_dir else Path.home() / ".copilot"
    dsh_dir = Path(dsh_dir) if dsh_dir else Path.home() / ".dsh"

    if procs is None:
        procs, clk_tck = _read_proc_list()

    proc_by_pid = {}
    children_by_ppid = {}
    for p in procs:
        pid = int(p.get("pid") or 0)
        ppid = int(p.get("ppid") or 0)
        proc_by_pid[pid] = p
        children_by_ppid.setdefault(ppid, []).append(p)

    cpu_cache = _load_cpu_cache(cpu_cache_path)
    prev_ticks = cpu_cache.get("ticks") or {}
    prev_streaks = cpu_cache.get("streaks") or {}
    prev_ts = float(cpu_cache.get("ts") or 0.0)
    raw_dt = now - prev_ts if prev_ts > 0 else 0.0
    dt_valid = 0.2 <= raw_dt <= 30.0
    dt = max(0.5, raw_dt) if dt_valid else 1.0
    new_ticks = {}
    new_streaks = {}

    def tree_ticks(root_pid, exclude_gpu=True):
        total = 0
        visited = set()
        queue = [int(root_pid)]
        while queue:
            cur = queue.pop()
            if cur in visited:
                continue
            visited.add(cur)
            pr = proc_by_pid.get(cur)
            if pr:
                cl = pr.get("cmdline") or ""
                if exclude_gpu and cur != int(root_pid) and ("--type=gpu-process" in cl or "--type=crashpad" in cl):
                    continue
                total += int(pr.get("ticks") or 0)
            for child in children_by_ppid.get(cur, ()):
                cpid = int(child.get("pid") or 0)
                if cpid not in visited:
                    queue.append(cpid)
        return total

    def tree_has_child(root_pid, predicate):
        visited = {int(root_pid)}
        queue = list(children_by_ppid.get(int(root_pid), ()))
        while queue:
            ch = queue.pop()
            if predicate(ch):
                return True
            cpid = int(ch.get("pid") or 0)
            if cpid not in visited:
                visited.add(cpid)
                queue.extend(children_by_ppid.get(cpid, ()))
        return False

    def cpu_pct(p):
        pid_key = str(p["pid"])
        cur_t = int(p.get("ticks") or 0)
        new_ticks[pid_key] = cur_t
        if not dt_valid or pid_key not in prev_ticks:
            return 0.0
        delta = max(0, cur_t - int(prev_ticks[pid_key] or 0))
        return (delta / max(1, clk_tck)) / dt * 100.0

    def is_cpu_active(p, threshold_pct=2.0):
        return cpu_pct(p) >= threshold_pct

    def tree_cpu_pct(root_pid, exclude_gpu=True):
        pid_str = str(root_pid)
        t_key = f"tree:{pid_str}"
        cur_t = tree_ticks(root_pid, exclude_gpu=exclude_gpu)
        new_ticks[t_key] = cur_t
        new_ticks[pid_str] = int((proc_by_pid.get(int(root_pid)) or {}).get("ticks") or 0)
        if not dt_valid:
            return 0.0
        ref_key = t_key if t_key in prev_ticks else (pid_str if pid_str in prev_ticks and not children_by_ppid.get(int(root_pid)) else None)
        if not ref_key:
            return 0.0
        delta = max(0, cur_t - int(prev_ticks[ref_key] or 0))
        return (delta / max(1, clk_tck)) / dt * 100.0

    def is_tree_cpu_active(root_pid, threshold_pct=2.0, exclude_gpu=True):
        return tree_cpu_pct(root_pid, exclude_gpu=exclude_gpu) >= threshold_pct

    def is_sustained_cpu(key, pct, threshold_pct, min_streak=2, burst_pct=None):
        if not dt_valid:
            new_streaks[key] = 0
            return False
        if pct >= threshold_pct:
            streak = int(prev_streaks.get(key) or 0) + 1
            new_streaks[key] = streak
            return streak >= min_streak or (burst_pct is not None and pct >= burst_pct)
        new_streaks[key] = 0
        return False

    # filtra helpers gráficos/wrappers
    clean = []
    for p in procs:
        cl = p.get("cmdline") or ""
        comm = p.get("comm") or ""
        if any(h in cl for h in HELPER_ARGS):
            continue
        if comm == "disclaimer" or (p.get("argv") and Path(p["argv"][0]).name == "disclaimer"):
            continue
        if "antigravity" in cl and "main.mjs" in cl and "--import=" in cl:
            continue
        if comm == "language_server" or "resources/bin/language_server" in cl:
            continue
        clean.append(p)

    entries = {}

    def put_agent(key, item):
        prev = entries.get(key)
        if not prev:
            entries[key] = item
            return
        rank = {"wait": 5, "edit": 4, "run": 3, "read": 2, "think": 1, "idle": 0}
        if rank.get(item["state"], 0) > rank.get(prev["state"], 0):
            entries[key] = item

    # 1) Claude Code + Claude Desktop
    claude_clis = []
    claude_desktop_proc = None
    for p in clean:
        argv0 = Path(p["argv"][0]).name if p.get("argv") else p["comm"]
        cl = p["cmdline"]
        if argv0 == "claude" or p["comm"] == "claude":
            if "--handle-uri" not in cl:
                claude_clis.append(p)
        elif p["comm"] == "claude-desktop" or "claude-desktop" in argv0:
            claude_desktop_proc = p

    by_pid = {q["pid"]: q for q in clean}
    minerva_dev_hosts = set()  # pais (minerva_dev, fcc-*, app) que já têm um Claude Code com sessão própria
    if claude_clis:
        claude_reg = _claude_registry(claude_dir)
        claimed_sids = set()
        # processos com sessão conhecida primeiro: assim o fallback por pasta nunca "rouba" a sessão de outro
        ordered = sorted(claude_clis, key=lambda q: 0 if _claude_registry_entry(claude_reg, q) else 1)
        for p in ordered:
            owner, host_pid = _minerva_owner(p, by_pid)
            if owner == "voice":
                continue  # o Modo Voz é mostrado pelo estado real do daemon de voz (seção 5)
            if owner == "dev" and host_pid:
                minerva_dev_hosts.add(host_pid)
            cl = p["cmdline"]
            reg = _claude_registry_entry(claude_reg, p)
            m_res = re.search(r"--resume[= ]([0-9a-fA-F-]{36})", cl)
            m_sid = re.search(r"--session-id[= ]([0-9a-fA-F-]{36})", cl)
            m_dir = re.search(r"--add-dir=([^\s]+)", cl)
            rid = str((reg or {}).get("sessionId") or "") or ((m_res or m_sid).group(1) if (m_res or m_sid) else "")
            reg_cwd = str((reg or {}).get("cwd") or "")
            proj_path = m_dir.group(1) if m_dir else (reg_cwd or p.get("cwd") or "")
            sfile = _find_claude_session_file(
                claude_dir, resume_id=rid, project_dir=reg_cwd or p.get("cwd") or "", exclude=claimed_sids, strict=True
            )
            has_live_child = _has_active_cli_child(p["pid"], children_by_ppid)
            if sfile:
                claimed_sids.add(sfile.stem)
                info = _analyze_claude_jsonl(sfile, now, has_live_child=has_live_child)
                state, task, focus = info["state"], info["task"], info["focus"]
                subs, proj_name = info["subagents"], info["project"]
                title, meta, sid, cwd_full = info["title"], info["meta"], info["session_id"], info["cwd"]
                steps_done, steps_total, steps = info["steps_done"], info["steps_total"], info["steps"]
                s_mtime = info["mtime"]
            else:
                state = "think" if has_live_child else "idle"
                task = "Sessão ativa" if state != "idle" else "Pronto"
                focus = task
                subs = 0
                proj_name = "Desktop" if _is_scratch_workspace(proj_path) else (_short_path_name(proj_path) or "Claude")
                title, meta, sid = "", "", rid
                cwd_full = "" if _is_scratch_workspace(proj_path) else proj_path
                steps_done, steps_total, steps = 0, 0, []
                s_mtime = 0.0
            # status oficial do Claude Code (busy/idle) manda: evita falso "trabalhando" e falso "ocioso"
            reg_status = str((reg or {}).get("status") or "").lower()
            if reg_status == "busy":
                if state == "idle":
                    state, task = "think", "Trabalhando"
                    focus = steps and focus or task
            elif reg_status in ("idle", "ready"):
                if state != "wait":
                    state, task = "idle", "Pronto · aguardando pedido"
            elif reg_status and any(w in reg_status for w in ("wait", "permission", "input", "approval")):
                state, task = "wait", "Aguardando você"
            if reg and reg.get("name"):
                title = str(reg["name"]).strip()[:64]
                if state == "idle":
                    focus = title
            if m_dir and not _is_scratch_workspace(m_dir.group(1)):
                proj_name = _short_path_name(m_dir.group(1))
            elif _is_scratch_workspace(proj_path):
                proj_name = "Desktop"
                cwd_full = ""
            is_mdev = owner == "dev"
            # a Minerva é um agente só: as sessões do modo Dev entram no mesmo mascote do chat e da voz
            k = f"{'minerva:dev' if is_mdev else 'claude'}:{sid or p['pid']}"
            entry = _build_entry(
                agent_id="minerva" if is_mdev else "claude",
                key=k,
                name="Minerva" if is_mdev else "Claude",
                mascot="minerva" if is_mdev else "claude",
                state=state,
                project=proj_name,
                task=task,
                focus=focus,
                title=title,
                meta=meta,
                resume_cmd=f"claude --resume {sid}" if sid and not is_mdev else "",
                cwd=cwd_full,
                subagents=subs,
                uptime_min=p.get("uptime_min", 0),
                priority=4 if is_mdev else 1,
                steps_done=steps_done,
                steps_total=steps_total,
                steps=steps,
            )
            entry["_mtime"] = s_mtime
            put_agent(k, entry)
    elif claude_desktop_proc and is_sustained_cpu(
        f"claude_desk:{claude_desktop_proc['pid']}",
        tree_cpu_pct(claude_desktop_proc["pid"], exclude_gpu=True),
        threshold_pct=12.0,
        min_streak=2,
        burst_pct=30.0,
    ):
        put_agent(
            "claude:desktop",
            _build_entry(
                agent_id="claude",
                key="claude:desktop",
                name="Claude",
                mascot="claude",
                state="think",
                project="Desktop",
                task="Respondendo",
                focus="Respondendo no aplicativo",
                uptime_min=claude_desktop_proc.get("uptime_min", 0),
                priority=1,
            ),
        )

    # 2) Antigravity
    has_agy_db = (agy_dir / "conversation_summaries.db").exists()
    agy_summaries = _read_agy_summaries(agy_dir, limit=12)
    agy_locks = _active_agy_locks(agy_dir)
    agy_proc = next(
        (
            p
            for p in clean
            if (p["comm"] in ("antigravity", "agy") or (p.get("argv") and Path(p["argv"][0]).name in ("antigravity", "agy")))
            and (len(p.get("argv") or []) <= 1 or not str(p["argv"][1]).startswith("--"))
        ),
        None,
    )
    if not agy_proc:
        agy_proc = next(
            (p for p in clean if p["comm"] in ("antigravity", "agy") or "/Antigravity" in p["cmdline"]),
            None,
        )
    if agy_proc:
        agy_info = _analyze_agy_transcript(agy_dir, now, summaries=agy_summaries, active_locks=agy_locks)
        st = agy_info["state"]
        task = agy_info["task"]
        focus = agy_info["focus"]
        agy_cpu = False
        if not has_agy_db and st == "idle":
            agy_cpu = is_tree_cpu_active(agy_proc["pid"], 12.0, exclude_gpu=True)
            if agy_cpu:
                st, task = "think", "Processando no editor"
                focus = agy_info["title"] or task
        has_agy_ui = tree_has_child(
            agy_proc["pid"],
            lambda c: "--type=renderer" in (c.get("cmdline") or "") or "language_server" in (c.get("cmdline") or ""),
        )
        if st != "idle" or agy_cpu or bool(agy_locks) or has_agy_ui or agy_info["age"] <= 7200:
            put_agent(
                "antigravity",
                _build_entry(
                    agent_id="antigravity",
                    key="antigravity",
                    name="Antigravity",
                    mascot="antigravity",
                    state=st,
                    project=agy_info["project"],
                    task=task,
                    focus=focus,
                    title=agy_info["title"],
                    meta=agy_info["meta"],
                    cwd=agy_info["cwd"],
                    subagents=agy_info["subagents"],
                    uptime_min=agy_proc.get("uptime_min", 0),
                    priority=2,
                    steps_done=agy_info["steps_done"],
                    steps_total=agy_info["steps_total"],
                    steps=agy_info["steps"],
                ),
            )

    # 3) Nod (io.n8n.Nod)
    midnight_ts = datetime.fromtimestamp(now).replace(hour=0, minute=0, second=0, microsecond=0).timestamp()
    nod_info = _analyze_nod_session(nod_dir, now, midnight_ts=midnight_ts)
    nod_proc = next(
        (
            p
            for p in clean
            if p["comm"].lower() == "nod"
            or "io.n8n.Nod" in p["cmdline"]
            or (p.get("argv") and Path(p["argv"][0]).name.lower() == "nod")
        ),
        None,
    )
    if nod_proc:
        if nod_info["has_sessions"]:
            st = nod_info["state"]
            task = nod_info["task"]
            nod_show = (st != "idle") or (nod_info["age"] <= 1800)
            nod_title = nod_info["title"]
            nod_meta = nod_info["meta"]
        else:
            nod_cpu = is_tree_cpu_active(nod_proc["pid"], 12.0, exclude_gpu=True)
            prof_dir = nod_dir / "config" / "nod" / "profiles"
            nod_recent = (now - _shallow_latest_mtime(prof_dir, max_depth=2)) <= 600 if prof_dir.exists() else False
            st = "run" if nod_cpu else "idle"
            task = "Executando fluxo" if nod_cpu else "Aberto · pronto"
            nod_show = nod_cpu or nod_recent
            nod_title = ""
            nod_meta = ""
        if nod_show:
            put_agent(
                "nod",
                _build_entry(
                    agent_id="nod",
                    key="nod",
                    name="Nod",
                    mascot="nod",
                    state=st,
                    project="Fluxos",
                    task=task,
                    focus=nod_title if st != "idle" and nod_title else task,
                    title=nod_title,
                    meta=nod_meta,
                    uptime_min=nod_proc.get("uptime_min", 0),
                    priority=3,
                ),
            )

    # 4) Minerva Dev + Free Claude Code CLIs ativos (os que já têm um Claude Code filho viraram sessão precisa na seção 1)
    mdev_procs = [
        p
        for p in clean
        if p["pid"] not in minerva_dev_hosts
        and ("-m minerva_dev" in p["cmdline"] or (p.get("argv") and Path(p["argv"][0]).name in FCC_CLIS))
    ]
    for p in mdev_procs:
        cpu_on = is_cpu_active(p, 2.0)
        cwd_p = "" if _is_scratch_workspace(p.get("cwd")) else (p.get("cwd") or "")
        proj = _short_path_name(cwd_p) or "Dev"
        tool = Path(p["argv"][0]).name if p.get("argv") else "minerva_dev"
        st = "run" if cpu_on else "idle"
        task = f"Rodando via {tool}" if cpu_on else f"Pronto ({tool})"
        put_agent(
            f"minerva:dev:{proj.lower()}",
            _build_entry(
                agent_id="minerva",
                key=f"minerva:dev:{proj.lower()}",
                name="Minerva",
                mascot="minerva",
                state=st,
                project=proj,
                task=task,
                focus=task,
                cwd=cwd_p,
                uptime_min=p.get("uptime_min", 0),
                priority=4,
            ),
        )

    # 5) Minerva (chat no app e Modo Voz) — o Minerva Dev já saiu nas seções 1 e 4
    def _is_auren_ui_proc(proc):
        argv = proc.get("argv") or []
        if not argv:
            return False
        exe = Path(argv[0]).name.lower()
        if not exe.startswith("python"):
            return False
        return any(a == "auren_app.py" or a.endswith("/auren_app.py") for a in argv[1:])

    mdev_busy = any(str(e.get("key", "")).startswith("minerva:dev:") and e["state"] not in ("idle", "wait") for e in entries.values())
    minerva_ui = next((p for p in clean if _is_auren_ui_proc(p)), None)
    webui = next((p for p in clean if "open_webui.main:app" in p["cmdline"]), None)
    # o servidor (auren-backend) sobe com o sistema: sozinho, só aparece respondendo com CPU alta e sustentada
    webui_active = (
        webui is not None
        and not mdev_busy
        and webui.get("uptime_min", 0) >= 2
        and is_sustained_cpu(f"minerva_srv:{webui['pid']}", cpu_pct(webui), threshold_pct=25.0, min_streak=2, burst_pct=45.0)
    )
    if minerva_ui or webui_active:
        target = minerva_ui or webui
        # CPU do app só conta como resposta do chat se não for o Minerva Dev (que roda pelo mesmo servidor)
        cpu_on = not mdev_busy and is_sustained_cpu(
            f"minerva:{target['pid']}", cpu_pct(target), threshold_pct=5.0, min_streak=2, burst_pct=20.0
        )
        st = "think" if cpu_on else "idle"
        task = "Respondendo no chat" if cpu_on else "Chat aberto · pronta"
        e = _build_entry(
            agent_id="minerva",
            key="minerva:chat",
            name="Minerva",
            mascot="minerva",
            state=st,
            project="Chat",
            task=task,
            focus=task,
            uptime_min=target.get("uptime_min", 0),
            priority=5,
        )
        put_agent(e["key"], e)

    # Modo Voz: o daemon só existe com a voz aberta e publica o estado real no socket (lido sem enviar comandos)
    voice_proc = next((p for p in clean if "-m minerva_voice" in p["cmdline"]), None)
    if voice_proc:
        snap = _minerva_voice_snapshot(voice_socket)
        vstate = str(snap.get("state") or "")
        detail = str(snap.get("detail") or "")
        st, task = {
            "listening": ("idle", "Ouvindo você"),
            "thinking": ("think", detail or "Pensando"),
            "tool_call": ("run", _clip(f"Usando {detail}" if detail else "Usando ferramenta", 34)),
            "speaking": ("run", "Falando"),
            "idle": ("idle", "Voz pausada"),
            "starting": ("idle", "Iniciando a voz"),
        }.get(vstate, ("idle", "Voz aberta"))
        e = _build_entry(
            agent_id="minerva",
            key="minerva:voz",
            name="Minerva",
            mascot="minerva",
            state=st,
            project="Voz",
            task=task,
            focus=task,
            uptime_min=voice_proc.get("uptime_min", 0),
            priority=5,
        )
        put_agent(e["key"], e)

    # 6) Codex (CLI, app ChatGPT/Codex e extensão) — estado vem do rollout da sessão, nunca de pico de CPU
    codex_procs = []
    codex_host_alive = False
    for p in clean:
        argv0 = Path(p["argv"][0]).name if p.get("argv") else p["comm"]
        if argv0 == "codex" or p["comm"] == "codex":
            sub = _codex_subcmd(p.get("argv"))
            if sub in CODEX_IGNORED_SUBCMDS:
                # app-server/mcp-server: serviço de apoio (daemon do app, extensão, MCP de outro agente)
                if sub == "app-server":
                    codex_host_alive = True
                continue
            codex_procs.append(p)
    chatgpt_proc = next(
        (
            p
            for p in clean
            if (p.get("argv") and Path(p["argv"][0]).name in ("ChatGPT", "chatgpt"))
            or "/opt/chatgpt/ChatGPT" in (p.get("cmdline") or "")
        ),
        None,
    )
    rollouts = _codex_rollouts(codex_dir, now) if (codex_procs or codex_host_alive or chatgpt_proc) else []
    codex_titles = _codex_titles(codex_dir, [r["id"] for r in rollouts[:12]])
    used_rollouts = set()

    def thread_title(r):
        return codex_titles.get(r["id"]) or r["title"]

    def codex_entry(key, state, task, project, title, cwd, uptime, mtime, resume=""):
        e = _build_entry(
            agent_id="codex",
            key=key,
            name="Codex",
            mascot="codex",
            state=state,
            project=project,
            task=task,
            focus=(title if state == "idle" and title else task),
            title=title,
            resume_cmd=resume,
            cwd=cwd,
            uptime_min=uptime,
            priority=6,
        )
        e["_mtime"] = mtime
        put_agent(key, e)

    def rollout_state(r):
        # turno aberto e arquivo vivo = trabalhando; turno aberto mas parado há muito tempo = sessão travada/fechada
        if r["open"] and r["age"] <= 900:
            return r["state"], r["task"]
        return "idle", "Pronto"

    for p in sorted(codex_procs, key=lambda q: -float(q.get("started_at") or 0.0)):
        pcwd = p.get("cwd") or ""
        started = float(p.get("started_at") or 0.0)
        match = next(
            (
                r
                for r in rollouts
                if r["id"] not in used_rollouts and r["cwd"] == pcwd and (not started or not r["started"] or r["started"] >= started - 120)
            ),
            None,
        )
        proj = _short_path_name(pcwd) or "Codex"
        if match:
            used_rollouts.add(match["id"])
            st, task = rollout_state(match)
            codex_entry(f"codex:{match['id']}", st, task, proj, _clip(thread_title(match), 64), pcwd, p.get("uptime_min", 0), match["mtime"], f"codex resume {match['id']}")
        else:
            codex_entry(f"codex:pid{p['pid']}", "idle", "Terminal pronto", proj, "", pcwd, p.get("uptime_min", 0), 0.0)

    # sessões do app ChatGPT/Codex (conversas incluídas) e da extensão: tudo é Codex, e o estado vem só do turno
    # do rollout. CPU do app não decide nada: digitar ou rolar a janela consome CPU sem resposta sendo gerada.
    if codex_host_alive or chatgpt_proc:
        for r in rollouts:
            if r["id"] in used_rollouts or r["origin"] == "codex_exec":
                continue
            st, task = rollout_state(r)
            if st == "idle" and not (chatgpt_proc and r["age"] <= 300):
                continue
            used_rollouts.add(r["id"])
            proj = "Desktop" if _is_scratch_workspace(r["cwd"]) else (_short_path_name(r["cwd"]) or "Codex")
            ttl = _clip(thread_title(r), 64)
            codex_entry(f"codex:{r['id']}", st, task, proj, ttl, r["cwd"], (chatgpt_proc or {}).get("uptime_min", 0), r["mtime"])

    # 7) Gemini CLI
    for p in clean:
        argv0 = Path(p["argv"][0]).name if p.get("argv") else p["comm"]
        if argv0 == "gemini" or p["comm"] == "gemini" or "/@google/gemini-cli/" in p["cmdline"]:
            cpu_on = is_cpu_active(p, 2.0)
            proj = _short_path_name(p.get("cwd")) or "Gemini"
            st = "think" if cpu_on else "idle"
            task = "Gerando resposta" if cpu_on else "Terminal pronto"
            put_agent(
                f"gemini:{proj.lower()}",
                _build_entry(
                    agent_id="gemini",
                    key=f"gemini:{proj.lower()}",
                    name="Gemini CLI",
                    mascot="gemini",
                    state=st,
                    project=proj,
                    task=task,
                    focus=task,
                    cwd=p.get("cwd", ""),
                    uptime_min=p.get("uptime_min", 0),
                    priority=7,
                ),
            )

    # 8) GitHub Copilot (app desktop e CLI) — estado pelos eventos da sessão
    copilot_proc = next(
        (
            p
            for p in clean
            if p.get("argv")
            and (Path(p["argv"][0]).name in ("github-copilot-desktop", "copilot") or "@github/copilot" in p["cmdline"])
        ),
        None,
    )
    if copilot_proc:
        cp_sessions = _copilot_sessions(Path(copilot_dir), now)
        shown = 0
        for cs in cp_sessions:
            working = cs["busy"] and not cs["shutdown"] and cs["age"] <= 900
            if not working and (shown > 0 or cs["age"] > 1800):
                continue
            st, task = (cs["state"], cs["task"]) if working else ("idle", "Aberto · pronto")
            k = f"copilot:{cs['id']}"
            e = _build_entry(
                agent_id="copilot",
                key=k,
                name="Copilot",
                mascot="copilot",
                state=st,
                project=_short_path_name(cs["cwd"]) or "Copilot",
                task=task,
                focus=(cs["title"] if st == "idle" and cs["title"] else task),
                title=_clip(cs["title"], 64),
                cwd=cs["cwd"],
                uptime_min=copilot_proc.get("uptime_min", 0),
                priority=7,
            )
            e["_mtime"] = cs["mtime"]
            put_agent(k, e)
            shown += 1
        if not shown:
            put_agent(
                "copilot:app",
                _build_entry(
                    agent_id="copilot",
                    key="copilot:app",
                    name="Copilot",
                    mascot="copilot",
                    state="idle",
                    project="Copilot",
                    task="Aberto · pronto",
                    uptime_min=copilot_proc.get("uptime_min", 0),
                    priority=7,
                ),
            )

    # 9) DeepSeek Harness — o serviço `dsh web` fica sempre ligado; trabalho real = sessão sendo gravada agora
    dsh_cli = [p for p in clean if p.get("argv") and Path(p["argv"][0]).name == "dsh" and " web" not in p["cmdline"]]
    dsh_alive = bool(dsh_cli) or any("@deepseek-ai/dsh" in (p.get("cmdline") or "") for p in clean)
    dsh_list = _dsh_sessions(Path(dsh_dir), now) if dsh_alive else []
    if dsh_list or dsh_cli:
        for ds in dsh_list[:3]:
            if ds["age"] <= 20:
                st, task = "think", "Trabalhando"
            elif ds["age"] <= 600 or dsh_cli:
                st, task = "idle", "Pronto"
            else:
                continue
            k = f"deepseek:{ds['id']}"
            e = _build_entry(
                agent_id="deepseek",
                key=k,
                name="DeepSeek",
                mascot="deepseek",
                state=st,
                project="Harness",
                task=task,
                focus=task,
                priority=8,
            )
            e["_mtime"] = ds["mtime"]
            put_agent(k, e)
            if st == "idle":
                break

    # 10) Outros agentes CLI (Cursor Agent, OpenCode, Aider, Goose, Qwen, Kiro…): CPU sustentada, não pico isolado
    for p in clean:
        argv = p.get("argv") or []
        argv0 = Path(argv[0]).name if argv else p["comm"]
        cl = p["cmdline"]
        spec = None
        for names, needle, aid, label, mascot in GENERIC_CLI_AGENTS:
            if argv0 in names or p["comm"] in names or (needle and needle in cl and argv0 in ("node", "bun", "python3", "python", "deno")):
                spec = (aid, label, mascot)
                break
        if not spec:
            continue
        aid, label, mascot = spec
        if " mcp" in cl or "--mcp" in cl or " acp" in cl:
            continue
        proj = _short_path_name(p.get("cwd")) or label
        busy = is_sustained_cpu(f"cli:{p['pid']}", tree_cpu_pct(p["pid"], exclude_gpu=True), threshold_pct=3.0, min_streak=2, burst_pct=25.0)
        st = "run" if busy else "idle"
        task = "Trabalhando" if busy else "Aberto · pronto"
        k = f"{aid}:{p['pid']}"
        put_agent(
            k,
            _build_entry(
                agent_id=aid,
                key=k,
                name=label,
                mascot=mascot,
                state=st,
                project=proj,
                task=task,
                focus=task,
                cwd=p.get("cwd", ""),
                uptime_min=p.get("uptime_min", 0),
                priority=10,
            ),
        )

    _save_cpu_cache(cpu_cache_path, now, new_ticks, new_streaks)

    # contagens por sessão (tarefas reais); a lista mostrada é agrupada: um mascote por agente
    all_sessions = list(entries.values())
    waiting = sum(1 for a in all_sessions if a["state"] == "wait")
    working = sum(1 for a in all_sessions if a["state"] not in ("idle", "wait"))
    idle_count = sum(1 for a in all_sessions if a["state"] == "idle")
    agents = _group_agents(all_sessions)

    sessions_today = nod_info.get("sessions_today", 0)

    # Histórico recente unificado (Claude Code + Antigravity) com varredura rápida por mtime
    recent = []
    proj_root = claude_dir / "projects"
    if proj_root.exists():
        try:
            proj_dirs = sorted(
                (Path(e.path) for e in os.scandir(proj_root) if e.is_dir()),
                key=lambda d: d.stat().st_mtime,
                reverse=True,
            )[:10]
        except OSError:
            proj_dirs = []
        c_files = []
        for pd in proj_dirs:
            for p in pd.glob("*.jsonl"):
                try:
                    mt = p.stat().st_mtime
                    if mt >= midnight_ts:
                        sessions_today += 1
                    c_files.append((mt, p))
                except OSError:
                    continue
        c_files.sort(reverse=True)
        for mtime, p in c_files[:4]:
            info = _analyze_claude_jsonl(p, now)
            recent.append(
                {
                    "id": "claude",
                    "agent": "Claude",
                    "mascot": "claude",
                    "title": info["title"] or info["project"] or "Sessão Claude",
                    "project": info["project"],
                    "ago": _format_ago(now - mtime),
                    "mtime": mtime,
                    "running": info["state"] != "idle",
                    "meta": info["meta"],
                    "resume_cmd": f"claude --resume {info['session_id']}",
                    "cwd": info["cwd"],
                }
            )

    for s in agy_summaries:
        if s["mtime"] >= midnight_ts:
            sessions_today += 1
    for s in agy_summaries[:4]:
        recent.append(
            {
                "id": "antigravity",
                "agent": "Antigravity",
                "mascot": "antigravity",
                "title": s["title"] or "Sessão Antigravity",
                "project": s["project"],
                "ago": _format_ago(now - s["mtime"]) if s["mtime"] > 0 else "",
                "mtime": s["mtime"],
                "running": s["running"],
                "meta": f"{s['steps']} passos" if s["steps"] > 0 else "",
                "resume_cmd": "",
                "cwd": s["cwd"],
            }
        )
    recent.extend(nod_info.get("recent", []))
    recent.sort(key=lambda r: r.get("mtime", 0.0), reverse=True)
    recent = recent[:5]

    return {
        "ok": True,
        "agents": agents,
        "recent": recent,
        "total": len(agents),
        "waiting": waiting,
        "launchers": _available_launchers(),
        "summary": {
            "sessions": len(all_sessions),
            "sessions_today": sessions_today,
            "working": working,
            "waiting": waiting,
            "idle": idle_count,
            "ts": int(now),
        },
    }


def main():
    args = sys.argv[1:]
    if len(args) >= 2 and args[0] == "--launch":
        print(json.dumps(launch_agent(args[1]), ensure_ascii=False))
        return
    print(json.dumps(collect_agents(), ensure_ascii=False))


if __name__ == "__main__":
    main()
