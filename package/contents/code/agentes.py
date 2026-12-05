#!/usr/bin/env python3
"""Detector local e leve de agentes de IA ativos no momento (sem APIs externas)."""
import json
import os
import re
import time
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
    "AskUserQuestion": ("wait", "Aguardando escolha"),
    "WebSearch": ("read", "Pesquisando na web"),
    "WebFetch": ("read", "Lendo página web"),
}

AGY_TOOL_MAP = {
    "edit_file": ("edit", "Editando"),
    "write_to_file": ("edit", "Escrevendo"),
    "read_file": ("read", "Lendo"),
    "run_command": ("run", "Executando comando"),
    "search_web": ("read", "Pesquisando na web"),
    "invoke_subagent": ("think", "Coordenando subagente"),
    "ask_question": ("wait", "Aguardando escolha"),
    "exit_plan_mode": ("think", "Revisando plano"),
    "enter_plan_mode": ("think", "Planejando"),
}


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
            uptime_min = max(0, int((uptime_sec - (starttime / max(1, clk_tck))) / 60))
            try:
                cwd = os.readlink(p / "cwd")
            except OSError:
                cwd = ""
            procs.append(
                {
                    "pid": pid,
                    "ppid": ppid,
                    "comm": comm,
                    "argv": argv,
                    "cmdline": " ".join(argv),
                    "cwd": cwd,
                    "ticks": utime + stime,
                    "uptime_min": uptime_min,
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
    return {"ts": 0.0, "ticks": {}}


def _save_cpu_cache(path, ts, ticks_map):
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps({"ts": ts, "ticks": ticks_map}))
        os.replace(tmp, path)
    except OSError:
        pass


def _short_path_name(val):
    if not val:
        return ""
    p = Path(str(val))
    name = p.name or str(val)
    return name


def _encode_claude_project(path_str):
    return re.sub(r"[^A-Za-z0-9]", "-", str(path_str))


def _analyze_claude_jsonl(path, now):
    lines, mtime = _tail_lines(path)
    age = max(0.0, now - mtime)
    state = "idle"
    task = "Pronto · aguardando comando"
    subagents = 0
    project = ""

    # tenta recuperar cwd do tail ou nome da pasta
    active_subagents = set()
    last_kind = ""
    for line in lines:
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if isinstance(d.get("cwd"), str) and d["cwd"]:
            project = _short_path_name(d["cwd"])
        msg = d.get("message")
        if not isinstance(msg, dict):
            continue
        role = msg.get("role")
        content = msg.get("content")
        if not isinstance(content, list):
            continue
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
                mapped_state, prefix = CLAUDE_TOOL_MAP.get(tname, ("run", f"Usando {tname}" if tname else "Trabalhando"))
                target = inp.get("file_path") or inp.get("path") or inp.get("description") or ""
                if mapped_state in ("edit", "read") and target:
                    task = f"{prefix} {_short_path_name(target)}"
                else:
                    task = prefix
                state = mapped_state
                last_kind = "tool_use"
            elif itype == "tool_result":
                tid = str(item.get("tool_use_id") or "")
                active_subagents.discard(tid)
                last_kind = "tool_result"
            elif itype == "thinking" and role == "assistant":
                state = "think"
                task = "Raciocinando"
                last_kind = "thinking"
            elif itype == "text" and role == "assistant":
                last_kind = "text"

    subagents = len(active_subagents)
    stop_reason = None
    for line in reversed(lines):
        try:
            d = json.loads(line)
        except ValueError:
            continue
        msg = d.get("message")
        if isinstance(msg, dict) and msg.get("role") == "assistant":
            stop_reason = msg.get("stop_reason")
            break

    if age > 20 and state != "wait":
        if stop_reason in ("end_turn", "stop_sequence") or last_kind == "text":
            state = "idle"
            task = "Pronto · aguardando pedido"
        elif age > 90:
            state = "idle"
            task = "Sessão aberta"
    elif last_kind == "tool_result" and age <= 15:
        state = "think"
        task = "Analisando resultado"

    if not project:
        raw_parent = path.parent.name.strip("-")
        parts = [x for x in raw_parent.split("-") if x and x not in ("home", "cambrith", "Projetos", "Documentos")]
        project = "-".join(parts[-2:]) if len(parts) >= 2 else (parts[-1] if parts else "Claude")

    return state, task, subagents, project


def _find_claude_session_file(claude_dir, resume_id="", project_dir=""):
    proj_root = claude_dir / "projects"
    if not proj_root.exists():
        return None
    if resume_id:
        for hit in proj_root.glob(f"*/{resume_id}.jsonl"):
            return hit
    if project_dir:
        enc = _encode_claude_project(project_dir)
        cand = proj_root / enc
        if cand.exists():
            files = sorted(cand.glob("*.jsonl"), key=lambda p: p.stat().st_mtime, reverse=True)
            if files:
                return files[0]
    all_files = sorted(proj_root.glob("*/*.jsonl"), key=lambda p: p.stat().st_mtime, reverse=True)
    return all_files[0] if all_files else None


def _analyze_agy_transcript(agy_dir, now):
    brain = agy_dir / "brain"
    if not brain.exists():
        return "idle", "IDE aberto", 0, "Antigravity"
    files = []
    for p in brain.glob("*/.system_generated/logs/transcript.jsonl"):
        try:
            files.append((p.stat().st_mtime, p))
        except OSError:
            continue
    if not files:
        return "idle", "IDE aberto", 0, "Antigravity"
    files.sort(reverse=True)
    mtime, latest = files[0]
    age = max(0.0, now - mtime)
    if age > 900:
        return "idle", "Pronto no editor", 0, "Antigravity"

    lines, _ = _tail_lines(latest, max_bytes=24576)
    state = "idle"
    task = "Pronto no editor"
    subagents = 0
    project = ""

    for line in lines:
        try:
            d = json.loads(line)
        except ValueError:
            continue
        t = d.get("type") or ""
        if t == "USER_INPUT":
            state = "think"
            task = "Analisando pedido"
        elif t == "PLANNER_RESPONSE":
            tc = d.get("tool_calls") or d.get("toolCalls")
            if isinstance(tc, list) and tc:
                for call in tc:
                    if not isinstance(call, dict):
                        continue
                    name = str(call.get("name") or "")
                    if name == "invoke_subagent":
                        subagents += 1
                    mapped_state, prefix = AGY_TOOL_MAP.get(name, ("run", f"Usando {name}" if name else "Trabalhando"))
                    state = mapped_state
                    task = prefix
            else:
                if age <= 12:
                    state = "think"
                    task = "Respondendo"
                else:
                    state = "idle"
                    task = "Pronto no editor"

    if age > 25 and state != "wait":
        state = "idle"
        task = "Pronto no editor"

    return state, task, subagents, project or "Antigravity"


def _analyze_codex_session(codex_dir, cwd, now):
    sess_root = codex_dir / "sessions"
    project = _short_path_name(cwd) or "Codex"
    if not sess_root.exists():
        return "idle", "Pronto", project
    files = []
    for p in sess_root.rglob("*.jsonl"):
        try:
            files.append((p.stat().st_mtime, p))
        except OSError:
            continue
    if not files:
        return "idle", "Pronto", project
    files.sort(reverse=True)
    mtime, latest = files[0]
    age = max(0.0, now - mtime)
    if age > 120:
        return "idle", "Pronto · terminal", project

    lines, _ = _tail_lines(latest, max_bytes=24576)
    state = "idle"
    task = "Pronto · terminal"
    for line in lines:
        try:
            d = json.loads(line)
        except ValueError:
            continue
        t = d.get("type")
        pl = d.get("payload") if isinstance(d.get("payload"), dict) else {}
        pt = pl.get("type")
        if t == "event_msg" and pt == "task_complete":
            state = "idle"
            task = "Tarefa concluída"
        elif t == "response_item" and pt in ("function_call", "custom_tool_call"):
            name = str(pl.get("name") or "")
            if "exec" in name or "shell" in name or "bash" in name:
                state, task = "run", "Executando comando"
            elif "apply" in name or "edit" in name or "write" in name:
                state, task = "edit", "Editando arquivos"
            else:
                state, task = "read", "Analisando projeto"
        elif t == "event_msg" and pt == "agent_reasoning":
            state, task = "think", "Raciocinando"

    if age > 20:
        state = "idle"
    return state, task, project


def _latest_mtime(path):
    best = 0.0
    if not path.exists():
        return best
    try:
        for p in path.rglob("*"):
            if p.is_file():
                try:
                    best = max(best, p.stat().st_mtime)
                except OSError:
                    continue
    except OSError:
        pass
    return best


def collect_agents(
    procs=None,
    clk_tck=100,
    claude_dir=None,
    agy_dir=None,
    codex_dir=None,
    nod_dir=None,
    cpu_cache_path=CPU_CACHE,
    now=None,
):
    now = time.time() if now is None else float(now)
    claude_dir = Path(claude_dir) if claude_dir else Path.home() / ".claude"
    agy_dir = Path(agy_dir) if agy_dir else Path.home() / ".gemini" / "antigravity"
    codex_dir = Path(codex_dir) if codex_dir else Path.home() / ".codex"
    nod_dir = Path(nod_dir) if nod_dir else Path.home() / ".var" / "app" / "io.n8n.Nod"

    if procs is None:
        procs, clk_tck = _read_proc_list()

    cpu_cache = _load_cpu_cache(cpu_cache_path)
    prev_ticks = cpu_cache.get("ticks") or {}
    dt = max(0.5, now - float(cpu_cache.get("ts") or now))
    new_ticks = {}

    def is_cpu_active(p, threshold_pct=2.0):
        pid_key = str(p["pid"])
        cur_t = int(p.get("ticks") or 0)
        new_ticks[pid_key] = cur_t
        if pid_key not in prev_ticks:
            return False
        delta = max(0, cur_t - int(prev_ticks[pid_key] or 0))
        pct = (delta / max(1, clk_tck)) / dt * 100.0
        return pct >= threshold_pct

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

    # agrupa por identidade sem repetição
    entries = {}

    def put_agent(key, item):
        prev = entries.get(key)
        if not prev:
            entries[key] = item
            return
        # prefere estado mais ativo sobre idle
        rank = {"wait": 5, "edit": 4, "run": 3, "read": 2, "think": 1, "idle": 0}
        if rank.get(item["state"], 0) > rank.get(prev["state"], 0):
            entries[key] = item

    # 1) Claude Code + Claude Desktop (mesma entidade "claude" sem duplicata por projeto)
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

    if claude_clis:
        for p in claude_clis:
            cl = p["cmdline"]
            m_res = re.search(r"--resume=([0-9a-fA-F-]+)", cl)
            m_sid = re.search(r"--session-id=([0-9a-fA-F-]+)", cl)
            m_dir = re.search(r"--add-dir=([^\s]+)", cl)
            rid = (m_res or m_sid).group(1) if (m_res or m_sid) else ""
            proj_path = m_dir.group(1) if m_dir else (p.get("cwd") or "")
            sfile = _find_claude_session_file(claude_dir, resume_id=rid, project_dir=proj_path)
            if sfile:
                state, task, subs, proj_name = _analyze_claude_jsonl(sfile, now)
            else:
                state = "think" if is_cpu_active(p) else "idle"
                task = "Sessão ativa" if state != "idle" else "Pronto"
                subs = 0
                proj_name = _short_path_name(proj_path) or "Claude"
            if m_dir:
                proj_name = _short_path_name(m_dir.group(1))
            if state == "idle" and is_cpu_active(p, 3.0):
                state, task = "think", "Processando"
            k = f"claude:{proj_name.lower()}"
            put_agent(
                k,
                {
                    "id": "claude",
                    "key": k,
                    "name": "Claude",
                    "mascot": "claude",
                    "state": state,
                    "state_label": STATE_LABELS[state],
                    "project": proj_name,
                    "task": task,
                    "subagents": subs,
                    "uptime_min": p.get("uptime_min", 0),
                    "priority": 1,
                },
            )
    elif claude_desktop_proc:
        cpu_on = is_cpu_active(claude_desktop_proc, 3.0)
        st = "think" if cpu_on else "idle"
        put_agent(
            "claude:desktop",
            {
                "id": "claude",
                "key": "claude:desktop",
                "name": "Claude",
                "mascot": "claude",
                "state": st,
                "state_label": STATE_LABELS[st],
                "project": "Desktop",
                "task": "Respondendo" if cpu_on else "Aberto · pronto",
                "subagents": 0,
                "uptime_min": claude_desktop_proc.get("uptime_min", 0),
                "priority": 1,
            },
        )

    # 2) Antigravity
    agy_proc = next(
        (
            p
            for p in clean
            if (p["comm"] in ("antigravity", "agy") or (p.get("argv") and Path(p["argv"][0]).name in ("antigravity", "agy")))
            and "--" not in (p["argv"][1:2] or [""])[:1]
        ),
        None,
    )
    if not agy_proc:
        agy_proc = next(
            (p for p in clean if p["comm"] in ("antigravity", "agy") or "/Antigravity" in p["cmdline"]),
            None,
        )
    if agy_proc:
        st, task, subs, proj = _analyze_agy_transcript(agy_dir, now)
        if st == "idle" and is_cpu_active(agy_proc, 5.0):
            st, task = "think", "Processando no editor"
        put_agent(
            "antigravity",
            {
                "id": "antigravity",
                "key": "antigravity",
                "name": "Antigravity",
                "mascot": "antigravity",
                "state": st,
                "state_label": STATE_LABELS[st],
                "project": proj,
                "task": task,
                "subagents": subs,
                "uptime_min": agy_proc.get("uptime_min", 0),
                "priority": 2,
            },
        )

    # 3) Nod (io.n8n.Nod)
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
        nod_active = is_cpu_active(nod_proc, 2.5)
        st = "run" if nod_active else "idle"
        put_agent(
            "nod",
            {
                "id": "nod",
                "key": "nod",
                "name": "Nod",
                "mascot": "nod",
                "state": st,
                "state_label": STATE_LABELS[st],
                "project": "Fluxos",
                "task": "Executando fluxo" if nod_active else "Aberto · pronto",
                "subagents": 0,
                "uptime_min": nod_proc.get("uptime_min", 0),
                "priority": 3,
            },
        )

    # 4) Minerva Dev + Free Claude Code CLIs ativos (ignora daemon fcc-server parado)
    fcc_clis = ("fcc-claude", "fcc-codex", "fcc-dsh", "fcc-opencode", "fcc-aider", "fcc-cline", "fcc-grok", "fcc-hermes", "fcc-muse", "fcc-pi", "fcc-agy")
    mdev_procs = [
        p
        for p in clean
        if "-m minerva_dev" in p["cmdline"]
        or (p.get("argv") and Path(p["argv"][0]).name in fcc_clis)
    ]
    for p in mdev_procs:
        cpu_on = is_cpu_active(p, 2.0)
        proj = _short_path_name(p.get("cwd")) or "Minerva Dev"
        tool = Path(p["argv"][0]).name if p.get("argv") else "minerva_dev"
        st = "run" if cpu_on else "idle"
        put_agent(
            f"minerva_dev:{proj.lower()}",
            {
                "id": "minerva_dev",
                "key": f"minerva_dev:{proj.lower()}",
                "name": "Minerva Dev",
                "mascot": "minerva_dev",
                "state": st,
                "state_label": STATE_LABELS[st],
                "project": proj,
                "task": f"Rodando via {tool}" if cpu_on else f"Pronto ({tool})",
                "subagents": 0,
                "uptime_min": p.get("uptime_min", 0),
                "priority": 4,
            },
        )

    # 5) Minerva comum (só aparece se janela auren/minerva aberta OU backend com atividade real de CPU)
    minerva_ui = next(
        (
            p
            for p in clean
            if "Auren IA" in p["cmdline"]
            and "uvicorn" not in p["cmdline"]
            and "jarvis serve" not in p["cmdline"]
        ),
        None,
    )
    minerva_srv = next(
        (p for p in clean if "jarvis serve" in p["cmdline"] or "open_webui.main:app" in p["cmdline"]),
        None,
    )
    if minerva_ui or (minerva_srv and is_cpu_active(minerva_srv, 4.0)):
        target = minerva_ui or minerva_srv
        cpu_on = is_cpu_active(target, 2.5)
        st = "think" if cpu_on else "idle"
        put_agent(
            "minerva",
            {
                "id": "minerva",
                "key": "minerva",
                "name": "Minerva",
                "mascot": "minerva",
                "state": st,
                "state_label": STATE_LABELS[st],
                "project": "Assistente",
                "task": "Respondendo" if cpu_on else "Aberta · pronta",
                "subagents": 0,
                "uptime_min": target.get("uptime_min", 0),
                "priority": 5,
            },
        )

    # 6) Codex CLI
    for p in clean:
        argv0 = Path(p["argv"][0]).name if p.get("argv") else p["comm"]
        if argv0 == "codex" or p["comm"] == "codex":
            st, task, proj = _analyze_codex_session(codex_dir, p.get("cwd", ""), now)
            if st == "idle" and is_cpu_active(p, 2.5):
                st, task = "run", "Executando tarefa"
            put_agent(
                f"codex:{proj.lower()}",
                {
                    "id": "codex",
                    "key": f"codex:{proj.lower()}",
                    "name": "Codex",
                    "mascot": "codex",
                    "state": st,
                    "state_label": STATE_LABELS[st],
                    "project": proj,
                    "task": task,
                    "subagents": 0,
                    "uptime_min": p.get("uptime_min", 0),
                    "priority": 6,
                },
            )

    # 7) Gemini CLI
    for p in clean:
        argv0 = Path(p["argv"][0]).name if p.get("argv") else p["comm"]
        if argv0 == "gemini" or p["comm"] == "gemini" or "/@google/gemini-cli/" in p["cmdline"]:
            cpu_on = is_cpu_active(p, 2.0)
            proj = _short_path_name(p.get("cwd")) or "Gemini"
            st = "think" if cpu_on else "idle"
            put_agent(
                f"gemini:{proj.lower()}",
                {
                    "id": "gemini",
                    "key": f"gemini:{proj.lower()}",
                    "name": "Gemini CLI",
                    "mascot": "gemini",
                    "state": st,
                    "state_label": STATE_LABELS[st],
                    "project": proj,
                    "task": "Gerando resposta" if cpu_on else "Terminal pronto",
                    "subagents": 0,
                    "uptime_min": p.get("uptime_min", 0),
                    "priority": 7,
                },
            )

    # 8) Outros agentes CLI/Desktop quando abertos interativamente
    for p in clean:
        argv0 = Path(p["argv"][0]).name if p.get("argv") else p["comm"]
        cl = p["cmdline"]
        if argv0 in ("cursor-agent", "github-copilot-desktop") or (argv0 == "dsh" and " web " not in cl):
            label = "Copilot" if "copilot" in argv0 else ("DeepSeek" if argv0 == "dsh" else "Cursor Agent")
            cpu_on = is_cpu_active(p, 2.0)
            proj = _short_path_name(p.get("cwd")) or label
            st = "run" if cpu_on else "idle"
            put_agent(
                f"{argv0}:{proj.lower()}",
                {
                    "id": argv0,
                    "key": f"{argv0}:{proj.lower()}",
                    "name": label,
                    "mascot": "generic",
                    "state": st,
                    "state_label": STATE_LABELS[st],
                    "project": proj,
                    "task": "Trabalhando" if cpu_on else "Aberto · pronto",
                    "subagents": 0,
                    "uptime_min": p.get("uptime_min", 0),
                    "priority": 8,
                },
            )

    _save_cpu_cache(cpu_cache_path, now, new_ticks)

    agents = sorted(entries.values(), key=lambda a: (a["priority"], a["state"] == "idle", a["name"], a["project"]))
    waiting = sum(1 for a in agents if a["state"] == "wait")
    return {
        "ok": True,
        "agents": agents,
        "total": len(agents),
        "waiting": waiting,
    }


def main():
    print(json.dumps(collect_agents(), ensure_ascii=False))


if __name__ == "__main__":
    main()
