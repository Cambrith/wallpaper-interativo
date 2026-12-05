#!/usr/bin/env python3
"""Testes automatizados para organizar.py, sistema.py e mpris.py."""
import importlib.util
import json
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from types import SimpleNamespace

from gi.repository import Gio, GLib

CODE_DIR = Path(__file__).resolve().parent.parent / "package" / "contents" / "code"


def load_mod(name):
    spec = importlib.util.spec_from_file_location(name, CODE_DIR / f"{name}.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


organizar = load_mod("organizar")
sistema = load_mod("sistema")
agentes = load_mod("agentes")
mpris = load_mod("mpris")


class TestOrganizar(unittest.TestCase):
    def test_clean_and_candidates(self):
        self.assertEqual(organizar.clean("In The End [Official HD Music Video] - Linkin Park"), "In The End - Linkin Park")
        pairs = organizar.candidates(Path("In The End [Official Video] - Linkin Park.flac"), {"artist": "Linkin Park"})
        self.assertEqual(pairs, [("Linkin Park", "In The End")])

    def test_cmd_criar_e_editar_move_capas_e_letras(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            organizar.cmd_criar(root, "Foco: Estudos?")
            dest = root / "Foco Estudos"
            self.assertTrue(dest.is_dir())

            # arquivo FLAC mínimo válido ou mock de write_file
            track = root / "Teste - Musica.mp3"
            track.write_bytes(b"\x00" * 2048)
            (root / ".capas").mkdir()
            (root / ".capas" / "Teste - Musica.jpg").write_bytes(b"jpg")
            (root / ".letras").mkdir()
            (root / ".letras" / "Teste - Musica.lrc").write_text("[00:01.00]Oi")
            (root / "Teste - Musica.lrc").write_text("[00:01.00]Oi")

            orig_write = organizar.write_file
            try:
                organizar.write_file = lambda *a, **kw: None
                args = SimpleNamespace(
                    arquivo=str(track),
                    artista="Artista",
                    titulo="Musica",
                    album="Album",
                    playlist="Foco Estudos",
                    raiz=str(root),
                    sem_busca=True,
                )
                organizar.cmd_editar(args)
            finally:
                organizar.write_file = orig_write

            self.assertFalse(track.exists())
            self.assertTrue((dest / "Teste - Musica.mp3").exists())
            self.assertTrue((dest / ".capas" / "Teste - Musica.jpg").exists())
            self.assertTrue((dest / ".letras" / "Teste - Musica.lrc").exists())
            self.assertTrue((dest / "Teste - Musica.lrc").exists())

    def test_atraso_letra_favoritar_agrupar_e_otimizar_opus(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            offsets_file = root / "offsets.json"
            wav = root / "Banda X - Faixa Teste.wav"

            # gera WAV válido (2 s, 44.1 kHz) com metadados via ffmpeg
            r = subprocess.run(
                [
                    "ffmpeg", "-v", "error", "-y",
                    "-f", "lavfi", "-i", "sine=frequency=440:duration=2",
                    "-metadata", "artist=Banda X",
                    "-metadata", "title=Faixa Teste",
                    "-metadata", "album=Disco Um",
                    str(wav),
                ],
                capture_output=True,
                text=True,
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            (root / ".letras").mkdir()
            (root / ".letras" / "Banda X - Faixa Teste.lrc").write_text("[00:01.00]Teste")

            # atraso de letra
            organizar.cmd_atraso_letra(str(wav), 1.5, offsets_file=offsets_file)
            self.assertEqual(organizar._load_offsets(offsets_file)[str(wav)], 1.5)
            organizar.cmd_atraso_letra(str(wav), 0.0, offsets_file=offsets_file)
            self.assertNotIn(str(wav), organizar._load_offsets(offsets_file))

            # restaura offset e testa agrupar por artista
            organizar.cmd_atraso_letra(str(wav), -0.5, offsets_file=offsets_file)
            organizar.cmd_agrupar(root, "artista", offsets_file=offsets_file)
            moved = root / "Banda X" / "Banda X - Faixa Teste.wav"
            self.assertTrue(moved.exists())
            self.assertTrue((root / "Banda X" / ".letras" / "Banda X - Faixa Teste.lrc").exists())
            self.assertEqual(organizar._load_offsets(offsets_file)[str(moved)], -0.5)

            # otimiza WAV -> Opus 128k e testa favoritar + limpar originais
            organizar.cmd_otimizar(root, bitrate=128, remover_originais=False, offsets_file=offsets_file)
            opus = root / "Banda X" / "Banda X - Faixa Teste.opus"
            self.assertTrue(opus.exists())
            self.assertTrue((root / "Banda X" / ".originais" / "Banda X - Faixa Teste.wav").exists())
            self.assertLess(opus.stat().st_size, (root / "Banda X" / ".originais" / "Banda X - Faixa Teste.wav").stat().st_size)
            self.assertEqual(organizar._load_offsets(offsets_file)[str(opus)], -0.5)

            organizar.cmd_favoritar(str(opus), "1")
            self.assertEqual(organizar.tags_of(opus).get("wp_favorite"), "1")

            organizar.cmd_limpar_originais(root)
            self.assertFalse((root / "Banda X" / ".originais").exists())


class TestSistema(unittest.TestCase):
    def test_stats_schema_and_bounds(self):
        res = sistema.cmd_stats()
        self.assertTrue(res["ok"])
        self.assertIsInstance(res["cpu"], int)
        self.assertIsInstance(res["ram"], int)
        self.assertGreaterEqual(res["cpu"], 0)
        self.assertLessEqual(res["cpu"], 100)
        self.assertGreaterEqual(res["ram"], 0)
        self.assertLessEqual(res["ram"], 100)
        self.assertIsInstance(res["ram_used_gb"], float)
        self.assertIsInstance(res["ram_total_gb"], float)
        self.assertGreater(res["ram_total_gb"], 0)
        self.assertIsInstance(res["swap"], int)
        self.assertGreaterEqual(res["swap"], 0)
        self.assertLessEqual(res["swap"], 100)
        self.assertIsInstance(res["swap_used_gb"], float)
        self.assertIsInstance(res["swap_total_gb"], float)
        self.assertIsInstance(res["swap_zram"], bool)
        self.assertTrue(res["cpu_ghz"] is None or isinstance(res["cpu_ghz"], float))
        self.assertTrue(res["gpu"] is None or (isinstance(res["gpu"], int) and 0 <= res["gpu"] <= 100))
        self.assertTrue(res["gpu_mhz"] is None or isinstance(res["gpu_mhz"], int))
        self.assertIsInstance(res["disk"], int)
        self.assertGreaterEqual(res["disk"], 0)
        self.assertLessEqual(res["disk"], 100)
        self.assertIsInstance(res["disk_free_gb"], int)
        self.assertIsInstance(res["uptime_sec"], int)
        self.assertGreater(res["uptime_sec"], 0)
        self.assertIsInstance(res["net_rx_bps"], int)
        self.assertIsInstance(res["net_tx_bps"], int)
        self.assertGreaterEqual(res["net_rx_bps"], 0)
        self.assertGreaterEqual(res["net_tx_bps"], 0)
        self.assertIsInstance(res["net_name"], str)
        self.assertIn(res["net_type"], ("", "wifi", "ethernet"))
        self.assertIsInstance(res["net_band"], str)
        self.assertTrue(res["net_signal"] is None or (0 <= res["net_signal"] <= 100))
        self.assertIsInstance(res["net_ip"], str)
        self.assertIsInstance(res["bat_status"], str)
        self.assertTrue(res["bat"] is None or (0 <= res["bat"] <= 100))

    def test_wmo_mapping_and_clima_cache(self):
        self.assertEqual(sistema.wmo_desc(0), "Céu limpo")
        self.assertEqual(sistema.wmo_desc(95), "Tempestade")
        self.assertEqual(sistema.wmo_icon(0, 1), "weather-clear-symbolic")
        self.assertEqual(sistema.wmo_icon(0, 0), "weather-clear-night-symbolic")
        self.assertEqual(sistema.wmo_icon(95, 1), "weather-storm-symbolic")
        with tempfile.TemporaryDirectory() as tmp:
            cache = Path(tmp) / "clima.json"
            # cache legado v3 deve ser ignorado para atualizar ao formato v4
            cache.write_text(json.dumps({"campinas": {"v": 3, "temp": 19, "desc": "Nublado", "ts": time.time()}}))
            calls = []

            def fake_fetch(url):
                calls.append(url)
                if "geocoding-api" in url:
                    return {
                        "results": [
                            {"name": "Campinas", "admin1": "Outro", "country_code": "PT", "latitude": 38.0, "longitude": -8.0},
                            {"name": "Campinas", "admin1": "São Paulo", "country_code": "BR", "latitude": -22.9, "longitude": -47.0},
                        ]
                    }
                self.assertIn("latitude=-22.9", url)
                return {
                    "current": {
                        "time": "2026-12-04T15:00",
                        "temperature_2m": 24.4,
                        "apparent_temperature": 25.2,
                        "relative_humidity_2m": 74,
                        "wind_speed_10m": 13.6,
                        "is_day": 1,
                        "precipitation": 0.0,
                        "weather_code": 2,
                    },
                    "hourly": {
                        "time": [f"2026-12-04T{h:02d}:00" for h in range(15, 24)] + [f"2026-12-05T{h:02d}:00" for h in range(0, 6)],
                        "temperature_2m": [24, 24, 23, 22, 21, 20, 19, 19, 18, 18, 17, 17, 17, 17, 17],
                        "precipitation_probability": [20, 35, 70, 80, 60, 40, 20, 15, 10, 10, 10, 10, 10, 10, 10],
                        "precipitation": [0.0, 0.2, 1.4, 2.1, 0.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
                        "weather_code": [2, 2, 61, 63, 61, 3, 2, 2, 1, 1, 0, 0, 0, 0, 0],
                        "uv_index": [6.1, 4.8, 2.5, 0.9, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
                    },
                    "daily": {
                        "time": ["2026-12-04", "2026-12-05", "2026-12-06", "2026-12-07"],
                        "weather_code": [2, 61, 0, 3],
                        "temperature_2m_max": [26.2, 24.1, 28.4, 25.0],
                        "temperature_2m_min": [17.4, 16.8, 15.9, 17.2],
                        "precipitation_probability_max": [80, 75, 10, 30],
                        "precipitation_sum": [4.2, 6.5, 0.0, 0.8],
                        "uv_index_max": [7.2, 5.4, 8.1, 6.0],
                        "sunrise": ["2026-12-04T05:21", "2026-12-05T05:22", "2026-12-06T05:22", "2026-12-07T05:23"],
                        "sunset": ["2026-12-04T18:42", "2026-12-05T18:43", "2026-12-06T18:43", "2026-12-07T18:44"],
                    },
                }

            r1 = sistema.cmd_clima("Campinas", cache_path=cache, fetch_fn=fake_fetch)
            self.assertTrue(r1["ok"])
            self.assertEqual(r1["temp"], 24)
            self.assertEqual(r1["feels_like"], 25)
            self.assertEqual(r1["humidity"], 74)
            self.assertEqual(r1["wind_kmh"], 14)
            self.assertEqual(r1["desc"], "Parcialmente nublado")
            self.assertEqual(r1["icon"], "weather-clouds-symbolic")
            self.assertEqual(r1["cidade"], "Campinas, São Paulo")
            self.assertFalse(r1["raining_now"])
            self.assertTrue(r1["rain_likely"])
            self.assertEqual(r1["rain_short"], "Chuva às 17h (70%)")
            self.assertIn("80%", r1["rain_detail"])
            self.assertIn("4,2 mm", r1["rain_detail"])
            self.assertEqual(r1["today_min"], 17)
            self.assertEqual(r1["today_max"], 26)
            self.assertEqual(r1["precip_today"], "4,2 mm")
            self.assertEqual(r1["uv_text"], "6 · Alto")
            self.assertEqual(r1["sun_label"], "Pôr do sol")
            self.assertEqual(r1["sun_time"], "18:42")
            self.assertRegex(r1["updated_at"], r"^\d{2}:\d{2}$")
            self.assertEqual(len(r1["hourly"]), 6)
            self.assertEqual(r1["hourly"][0]["hora"], "16h")
            self.assertEqual(len(r1["daily"]), 3)
            self.assertEqual(r1["daily"][0]["dia"], "Sáb")
            self.assertEqual(len(calls), 2)

            # segunda chamada usa cache v4
            r2 = sistema.cmd_clima("campinas", cache_path=cache, fetch_fn=fake_fetch)
            self.assertTrue(r2.get("cache"))
            self.assertEqual(len(calls), 2)

            # estado chovendo agora retorna resumo objetivo sem repetição
            rain_now, rain_likely, short, detail, _ = sistema._summarize_rain(
                {"weather_code": 63, "precipitation": 2.4},
                {"time": ["2026-12-04T20:00"], "precipitation_probability": [85], "precipitation": [2.4], "weather_code": [63]},
                "2026-12-04T20:00",
            )
            self.assertTrue(rain_now)
            self.assertTrue(rain_likely)
            self.assertEqual(short, "Chovendo")
            self.assertIn("2,4 mm/h", detail)
            self.assertIn("85%", detail)
            self.assertNotIn("Chovendo agora", detail)

            # estado chovendo agora retorna resumo objetivo sem duplicação
            rain_now, rain_likely, short, detail, _ = sistema._summarize_rain(
                {"weather_code": 63, "precipitation": 2.4},
                {"time": ["2026-12-04T20:00"], "precipitation_probability": [85], "precipitation": [2.4], "weather_code": [63]},
                "2026-12-04T20:00",
            )
            self.assertTrue(rain_now)
            self.assertTrue(rain_likely)
            self.assertEqual(short, "Chovendo")
            self.assertIn("2,4 mm/h", detail)
            self.assertIn("85%", detail)


class TestMprisIntegration(unittest.TestCase):
    def test_mpris_bridge_dbus_and_shutdown(self):
        with tempfile.TemporaryDirectory() as tmp:
            state_file = Path(tmp) / "mpris.json"
            bus_name = f"org.mpris.MediaPlayer2.cambrith_test_{int(time.time() * 1000)}"
            proc = subprocess.Popen(
                [
                    sys.executable,
                    "-I",
                    str(CODE_DIR / "mpris.py"),
                    "--daemon",
                    "--state-file",
                    str(state_file),
                    "--idle-timeout",
                    "15",
                    "--bus-name",
                    bus_name,
                ],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            try:
                for _ in range(40):
                    if state_file.exists():
                        break
                    time.sleep(0.05)
                self.assertTrue(state_file.exists(), "mpris.json não foi criado")
                info = json.loads(state_file.read_text())
                port, token = info["port"], info["token"]

                # 403 sem token
                req_no_auth = urllib.request.Request(f"http://127.0.0.1:{port}/health")
                with self.assertRaises(urllib.error.HTTPError) as ctx:
                    urllib.request.urlopen(req_no_auth, timeout=2)
                self.assertEqual(ctx.exception.code, 403)

                # envia estado
                state_payload = json.dumps(
                    {
                        "playing": True,
                        "url": "file:///tmp/in_the_end.flac",
                        "title": "In The End",
                        "artist": "Linkin Park",
                        "album": "Hybrid Theory",
                        "pos": 42.0,
                        "dur": 216.0,
                        "volume": 0.6,
                        "shuffle": True,
                        "repeatCount": 0,
                        "canGoNext": True,
                        "canGoPrev": True,
                    }
                ).encode("utf-8")
                req_state = urllib.request.Request(
                    f"http://127.0.0.1:{port}/state",
                    data=state_payload,
                    method="POST",
                    headers={"X-Token": token, "Content-Type": "application/json"},
                )
                with urllib.request.urlopen(req_state, timeout=2) as r:
                    self.assertTrue(json.loads(r.read())["ok"])

                # lê propriedades via D-Bus
                bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
                proxy = Gio.DBusProxy.new_sync(
                    bus,
                    Gio.DBusProxyFlags.NONE,
                    None,
                    bus_name,
                    "/org/mpris/MediaPlayer2",
                    "org.mpris.MediaPlayer2.Player",
                    None,
                )
                status = proxy.get_cached_property("PlaybackStatus")
                self.assertIsNotNone(status)
                self.assertEqual(status.unpack(), "Playing")
                meta = proxy.get_cached_property("Metadata").unpack()
                self.assertEqual(meta["xesam:title"], "In The End")
                self.assertEqual(meta["xesam:artist"], ["Linkin Park"])

                # inicia long-poll em outra thread e dispara PlayPause pelo D-Bus
                poll_res = {}

                def do_poll():
                    req_poll = urllib.request.Request(
                        f"http://127.0.0.1:{port}/poll",
                        headers={"X-Token": token},
                    )
                    with urllib.request.urlopen(req_poll, timeout=5) as r:
                        poll_res.update(json.loads(r.read()))

                t = threading.Thread(target=do_poll, daemon=True)
                t.start()
                time.sleep(0.15)
                proxy.call_sync("PlayPause", None, Gio.DBusCallFlags.NONE, 2000, None)
                t.join(timeout=3)
                self.assertTrue(poll_res.get("ok"))
                self.assertEqual(poll_res.get("commands"), [{"cmd": "toggle", "arg": None}])

                # encerra limpo
                req_stop = urllib.request.Request(
                    f"http://127.0.0.1:{port}/shutdown",
                    data=b"{}",
                    method="POST",
                    headers={"X-Token": token, "Content-Type": "application/json"},
                )
                with urllib.request.urlopen(req_stop, timeout=2) as r:
                    self.assertTrue(json.loads(r.read())["ok"])
                rc = proc.wait(timeout=3)
                self.assertEqual(rc, 0)
            finally:
                if proc.poll() is None:
                    proc.terminate()
                    proc.wait(timeout=2)


class TestAgentes(unittest.TestCase):
    def test_collect_agents_triad_dedup_and_ignore_idle_daemons(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            claude_dir = root / ".claude"
            proj_dir = claude_dir / "projects" / "-home-cambrith-Projetos-computer-use-linux"
            proj_dir.mkdir(parents=True)
            sid = "3521c840-3f4b-477c-8297-ead07e55518d"
            (proj_dir / f"{sid}.jsonl").write_text(
                json.dumps(
                    {
                        "type": "assistant",
                        "cwd": "/home/cambrith/Projetos/computer-use-linux",
                        "message": {
                            "role": "assistant",
                            "stop_reason": "tool_use",
                            "content": [
                                {"type": "tool_use", "id": "t2", "name": "Agent", "input": {"description": "pesquisa"}},
                                {"type": "tool_use", "id": "t1", "name": "Edit", "input": {"file_path": "/tmp/server.py"}},
                            ],
                        },
                    }
                )
                + "\n"
            )

            agy_dir = root / ".gemini" / "antigravity"
            tr_dir = agy_dir / "brain" / "conv-1" / ".system_generated" / "logs"
            tr_dir.mkdir(parents=True)
            (tr_dir / "transcript.jsonl").write_text(
                json.dumps({"type": "PLANNER_RESPONSE", "tool_calls": [{"name": "ask_question"}]}) + "\n"
            )

            now = time.time()
            cpu_cache = root / "agentes_cpu.json"
            cpu_cache.write_text(json.dumps({"ts": now - 2.0, "ticks": {"103": 100, "104": 100, "105": 1000}}))

            procs = [
                # daemons dormentes devem ser ignorados
                {"pid": 104, "ppid": 1, "comm": "jarvis", "argv": ["jarvis", "serve"], "cmdline": "jarvis serve --port 8000", "cwd": "/", "ticks": 100, "uptime_min": 90},
                {"pid": 106, "ppid": 1, "comm": "fcc-server", "argv": ["fcc-server"], "cmdline": "fcc-server", "cwd": "/", "ticks": 100, "uptime_min": 90},
                {"pid": 107, "ppid": 1, "comm": "node-MainThread", "argv": ["node", "dsh/bin.js", "web", "--no-open"], "cmdline": "node dsh/bin.js web --no-open", "cwd": "/", "ticks": 100, "uptime_min": 90},
                # helper gráfico ignorado
                {"pid": 201, "ppid": 102, "comm": "antigravity", "argv": ["antigravity", "--type=renderer"], "cmdline": "antigravity --type=renderer", "cwd": "/", "ticks": 50, "uptime_min": 5},
                # Claude Desktop + claude CLI devem consolidar em 1 entrada
                {"pid": 100, "ppid": 1, "comm": "claude-desktop", "argv": ["/usr/lib/claude-desktop/claude-desktop"], "cmdline": "/usr/lib/claude-desktop/claude-desktop", "cwd": "/", "ticks": 100, "uptime_min": 12},
                {"pid": 101, "ppid": 100, "comm": "claude", "argv": ["claude", f"--resume={sid}"], "cmdline": f"claude --resume={sid} --add-dir=/home/cambrith/Projetos/computer-use-linux", "cwd": "/home/cambrith/Projetos/computer-use-linux", "ticks": 200, "uptime_min": 8},
                # Antigravity aguardando pergunta
                {"pid": 102, "ppid": 1, "comm": "antigravity", "argv": ["/home/cambrith/.local/opt/Antigravity-x64/antigravity"], "cmdline": "/home/cambrith/.local/opt/Antigravity-x64/antigravity", "cwd": "/home/cambrith/Projetos/wallpaper-interativo", "ticks": 300, "uptime_min": 20},
                # Nod ativo por CPU
                {"pid": 103, "ppid": 1, "comm": "nod", "argv": ["nod"], "cmdline": "/usr/bin/flatpak run io.n8n.Nod", "cwd": "/", "ticks": 130, "uptime_min": 15},
                # Minerva Dev ativo via fcc-claude
                {"pid": 105, "ppid": 1, "comm": "python", "argv": ["fcc-claude"], "cmdline": "fcc-claude", "cwd": "/home/cambrith/Projetos/Auren", "ticks": 1020, "uptime_min": 4},
            ]

            res = agentes.collect_agents(
                procs=procs,
                clk_tck=100,
                claude_dir=claude_dir,
                agy_dir=agy_dir,
                codex_dir=root / ".codex",
                nod_dir=root / ".nod",
                cpu_cache_path=cpu_cache,
                now=now,
            )
            self.assertTrue(res["ok"])
            self.assertEqual([a["id"] for a in res["agents"]], ["claude", "antigravity", "nod", "minerva_dev"])
            self.assertEqual(res["agents"][0]["state"], "edit")
            self.assertEqual(res["agents"][0]["subagents"], 1)
            self.assertEqual(res["agents"][1]["state"], "wait")
            self.assertEqual(res["waiting"], 1)
            self.assertEqual(res["agents"][2]["state"], "run")
            self.assertEqual(res["agents"][3]["state"], "run")


if __name__ == "__main__":
    unittest.main(verbosity=2)
