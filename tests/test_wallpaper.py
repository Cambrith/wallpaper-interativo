#!/usr/bin/env python3
"""Testes automatizados para organizar.py, sistema.py e mpris.py."""
import contextlib
import fcntl
import importlib.util
import io
import json
import os
import sqlite3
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
foco = load_mod("foco")
pomodoro = load_mod("pomodoro")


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
            favorites_file = root / "favorites.json"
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

            # restaura offset + favorito e testa agrupar por artista (migra chaves)
            organizar.cmd_atraso_letra(str(wav), -0.5, offsets_file=offsets_file)
            organizar.cmd_favoritar(str(wav), "1", favorites_file=favorites_file)
            self.assertTrue(organizar._load_favorites(favorites_file)[str(wav)])
            organizar.cmd_agrupar(root, "artista", offsets_file=offsets_file, favorites_file=favorites_file)
            moved = root / "Banda X" / "Banda X - Faixa Teste.wav"
            self.assertTrue(moved.exists())
            self.assertTrue((root / "Banda X" / ".letras" / "Banda X - Faixa Teste.lrc").exists())
            self.assertEqual(organizar._load_offsets(offsets_file)[str(moved)], -0.5)
            self.assertTrue(organizar._load_favorites(favorites_file)[str(moved)])

            # otimiza WAV -> Opus 128k e testa favoritar/desfavoritar sem reescrever o arquivo
            organizar.cmd_otimizar(root, bitrate=128, remover_originais=False, offsets_file=offsets_file, favorites_file=favorites_file)
            opus = root / "Banda X" / "Banda X - Faixa Teste.opus"
            self.assertTrue(opus.exists())
            self.assertTrue((root / "Banda X" / ".originais" / "Banda X - Faixa Teste.wav").exists())
            self.assertLess(opus.stat().st_size, (root / "Banda X" / ".originais" / "Banda X - Faixa Teste.wav").stat().st_size)
            self.assertEqual(organizar._load_offsets(offsets_file)[str(opus)], -0.5)
            self.assertTrue(organizar._load_favorites(favorites_file)[str(opus)])

            st_before = opus.stat()
            organizar.cmd_favoritar(str(opus), "0", favorites_file=favorites_file)
            self.assertFalse(organizar._load_favorites(favorites_file)[str(opus)])
            st_after = opus.stat()
            self.assertEqual(st_after.st_size, st_before.st_size)
            self.assertEqual(st_after.st_mtime_ns, st_before.st_mtime_ns)

            organizar.cmd_favoritar(str(opus), "1", favorites_file=favorites_file)
            self.assertTrue(organizar._load_favorites(favorites_file)[str(opus)])

            organizar.cmd_limpar_originais(root)
            self.assertFalse((root / "Banda X" / ".originais").exists())

    def test_favoritar_nao_altera_opus_e_sobrescreve_tag_legada(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            opus = root / "Banda - Som.opus"
            favorites_file = root / "favorites.json"
            offsets_file = root / "offsets.json"
            temp_cache = root / "tags.json"

            r = subprocess.run(
                [
                    "ffmpeg", "-v", "error", "-y",
                    "-f", "lavfi", "-i", "sine=frequency=440:duration=2",
                    "-c:a", "libopus", "-b:a", "96k",
                    "-metadata", "artist=Banda",
                    "-metadata", "title=Som",
                    "-metadata", "WP_FAVORITE=1",
                    str(opus),
                ],
                capture_output=True,
                text=True,
            )
            self.assertEqual(r.returncode, 0, r.stderr)

            def run_listar():
                buf = io.StringIO()
                with contextlib.redirect_stdout(buf):
                    organizar.cmd_listar(root, offsets_file=offsets_file, favorites_file=favorites_file)
                return json.loads(buf.getvalue())["faixas"][0]

            orig_cache = organizar.CACHE
            organizar.CACHE = temp_cache
            try:
                # Mede e simula LUFS no cache
                f1 = run_listar()
                self.assertTrue(f1["favorite"])
                cache_data = json.loads(temp_cache.read_text())
                cache_data[str(opus)]["lufs"] = -14.2
                temp_cache.write_text(json.dumps(cache_data))

                st0 = opus.stat()
                organizar.cmd_favoritar(str(opus), "0", favorites_file=favorites_file)
                st1 = opus.stat()
                self.assertEqual(st1.st_size, st0.st_size)
                self.assertEqual(st1.st_mtime_ns, st0.st_mtime_ns)

                f2 = run_listar()
                self.assertFalse(f2["favorite"])
                self.assertEqual(f2["lufs"], -14.2)

                organizar.cmd_favoritar(str(opus), "1", favorites_file=favorites_file)
                f3 = run_listar()
                self.assertTrue(f3["favorite"])
                self.assertEqual(f3["lufs"], -14.2)
            finally:
                organizar.CACHE = orig_cache

    def test_fetch_official_lyrics_ranks_exact_duration_and_rejects_wrong_versions(self):
        valid_lrc = "[00:10.00]Line one\n[00:14.00]Line two\n[00:18.00]Line three"
        live_lrc = "[00:10.00]Live intro\n[00:14.00]Live two\n[00:18.00]Live three"

        self.assertFalse(organizar._is_valid_synced_lrc("[00:00.00]Instrumental\n[00:10.00]"))
        self.assertTrue(organizar._is_valid_synced_lrc(valid_lrc))

        # 1) /api/get com correspondência exata de duração retorna direto
        def fake_get_exact(url):
            if "/api/get?" in url:
                return {
                    "artistName": "Linkin Park",
                    "trackName": "In The End",
                    "albumName": "Hybrid Theory",
                    "duration": 216,
                    "instrumental": False,
                    "syncedLyrics": valid_lrc,
                }
            return []

        res = organizar.fetch_official_lyrics("Linkin Park", "In The End [Official HD Video]", "Hybrid Theory", 216.4, get_fn=fake_get_exact)
        self.assertEqual(res, valid_lrc)

        # 2) /api/get falha, /api/search rejeita versão ao vivo (+30s) e escolhe versão oficial exata
        def fake_search_ranked(url):
            if "/api/get?" in url:
                return None
            return [
                {"artistName": "Linkin Park", "trackName": "In The End (Live)", "albumName": "Live", "duration": 248, "syncedLyrics": live_lrc},
                {"artistName": "Linkin Park", "trackName": "In The End", "albumName": "Hybrid Theory", "duration": 216, "syncedLyrics": valid_lrc},
            ]

        res2 = organizar.fetch_official_lyrics("Linkin Park", "In The End", "Hybrid Theory", 216.0, get_fn=fake_search_ranked)
        self.assertEqual(res2, valid_lrc)

    def test_lyricsfile_elrc_conversion_collapsed_validation_priority_and_silence_offset(self):
        sample_yaml = """version: '1.0'
metadata:
  title: Test Track
  artist: Tester
lines:
- text: 'One thing, I don''t know'
  start_ms: 19440
  end_ms: 21260
  words:
  - text: 'One '
    start_ms: 19440
  - text: 'thing, '
    start_ms: 19510
  - text: 'I '
    start_ms: 20280
  - text: 'don''t '
    start_ms: 20500
  - text: know
    start_ms: 20850
- text: Collapsed chorus line here now
  start_ms: 22000
  end_ms: 24800
  words:
  - text: 'Collapsed '
    start_ms: 22000
  - text: 'chorus '
    start_ms: 24610
  - text: 'line '
    start_ms: 24625
  - text: 'here '
    start_ms: 24640
  - text: now
    start_ms: 24655
- text: Third valid line today
  start_ms: 25500
  end_ms: 27400
  words:
  - text: 'Third '
    start_ms: 25500
  - text: 'valid '
    start_ms: 25850
  - text: 'line '
    start_ms: 26300
  - text: today
    start_ms: 26800
- text: Fourth valid line ends
  start_ms: 28000
  end_ms: 29900
  words:
  - text: 'Fourth '
    start_ms: 28000
  - text: 'valid '
    start_ms: 28450
  - text: 'line '
    start_ms: 28900
  - text: ends
    start_ms: 29400
"""
        parsed = organizar._parse_lrclib_lyricsfile(sample_yaml)
        self.assertEqual(len(parsed), 4)
        self.assertEqual(parsed[0]["text"], "One thing, I don't know")
        self.assertEqual(parsed[0]["words"][3]["text"], "don't")

        self.assertTrue(organizar._words_are_sane(parsed[0]["words"], 19440, 21260))
        self.assertFalse(organizar._words_are_sane(parsed[1]["words"], 22000, 24800))

        elrc = organizar._lyricsfile_to_elrc(parsed)
        elrc_lines = elrc.splitlines()
        self.assertEqual(len(elrc_lines), 4)
        self.assertIn("<00:20.500>don't <00:20.850>know<00:21.260>", elrc_lines[0])
        # Linha colapsada cai para LRC por linha sem tags quebradas de palavra
        self.assertEqual(elrc_lines[1], "[00:22.000] Collapsed chorus line here now")
        self.assertIn("<00:29.900>", elrc_lines[3])

        # Prioriza candidato com hasWordSync + lyricsfile no /api/search mesmo se /api/get trouxe só por linha
        plain_lrc = "[00:19.44]One thing\n[00:22.00]Second\n[00:25.50]Third\n[00:28.00]Fourth"

        def fake_prefer_ws(url):
            if "/api/get?" in url:
                return {
                    "artistName": "Tester", "trackName": "Test Track", "albumName": "Album",
                    "duration": 180, "hasWordSync": False, "syncedLyrics": plain_lrc,
                }
            return [
                {
                    "artistName": "Tester", "trackName": "Test Track", "albumName": "Album",
                    "duration": 180, "hasWordSync": True, "syncedLyrics": plain_lrc, "lyricsfile": sample_yaml,
                }
            ]

        got_lrc, cand_dur, has_ws = organizar.fetch_official_lyrics(
            "Tester", "Test Track", "Album", 180.0, get_fn=fake_prefer_ws, return_meta=True
        )
        self.assertTrue(has_ws)
        self.assertEqual(cand_dur, 180.0)
        self.assertIn("<00:20.500>don't", got_lrc)

        # Auto-offset de silêncio inicial (caso clipe mais longo vs versão de estúdio)
        shifted = organizar._apply_leading_silence_offset(got_lrc, 0.964, local_dur=182.2, cand_dur=180.0)
        self.assertTrue(shifted.startswith("[offset:-964]\n"))
        # Não aplica duas vezes se já existe [offset:]
        self.assertEqual(organizar._apply_leading_silence_offset(shifted, 0.964, local_dur=182.2, cand_dur=180.0), shifted)
        # Também aplica quando primeira letra aparece antes do fim do silêncio (caso Duality)
        early = "[00:00.37]First line\n[00:06.11]Second\n[00:11.97]Third"
        shifted_early = organizar._apply_leading_silence_offset(early, 1.15, local_dur=214.6, cand_dur=215.0)
        self.assertTrue(shifted_early.startswith("[offset:-1150]\n"))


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
            self.assertEqual([a["id"] for a in res["agents"]], ["claude", "antigravity", "nod", "minerva"])
            self.assertEqual(res["agents"][0]["state"], "edit")
            self.assertEqual(res["agents"][0]["subagents"], 1)
            self.assertEqual(res["agents"][1]["state"], "wait")
            self.assertEqual(res["waiting"], 1)
            self.assertEqual(res["agents"][2]["state"], "run")
            self.assertEqual(res["agents"][3]["state"], "run")
            self.assertTrue(len(res["recent"]) >= 1)

    def test_collect_agents_ignores_boot_idle_autostarts_and_minerva_spike(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            now = time.time()
            cpu_cache = root / "agentes_cpu.json"
            # Simula 10% de CPU no uvicorn/jarvis logo no boot (uptime_min=0), sem janela auren_app.py
            cpu_cache.write_text(json.dumps({"ts": now - 2.0, "ticks": {"201": 100, "202": 100}}))
            procs = [
                {"pid": 200, "ppid": 1, "comm": "claude-desktop", "argv": ["/usr/lib/claude-desktop/claude-desktop"], "cmdline": "/usr/lib/claude-desktop/claude-desktop", "cwd": "/", "ticks": 100, "uptime_min": 0},
                {"pid": 201, "ppid": 1, "comm": "uvicorn", "argv": ["uvicorn", "open_webui.main:app"], "cmdline": "uvicorn open_webui.main:app", "cwd": "/", "ticks": 120, "uptime_min": 0},
                {"pid": 202, "ppid": 1, "comm": "nod", "argv": ["nod"], "cmdline": "/app/nod/nod", "cwd": "/", "ticks": 100, "uptime_min": 0},
            ]
            res = agentes.collect_agents(
                procs=procs,
                clk_tck=100,
                claude_dir=root / ".claude",
                agy_dir=root / ".gemini" / "antigravity",
                codex_dir=root / ".codex",
                nod_dir=root / ".nod",
                cpu_cache_path=cpu_cache,
                now=now,
            )
            self.assertEqual(res["agents"], [])

    def test_antigravity_stays_active_when_db_running_and_parses_steps_focus_workspace(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            agy_dir = root / ".gemini" / "antigravity"
            tr_dir = agy_dir / "brain" / "conv-run" / ".system_generated" / "logs"
            tr_dir.mkdir(parents=True)

            # Cria DB com conversa RUNNING, workspace_uris e subagente filho em andamento
            db = agy_dir / "conversation_summaries.db"
            con = sqlite3.connect(db)
            con.execute(
                "CREATE TABLE conversation_summaries ("
                "conversation_id text PRIMARY KEY, title text, step_count integer, "
                "last_modified_time text, status text, workspace_uris text, "
                "not_fully_idle integer, parent_conversation_id text, killed integer)"
            )
            con.execute(
                "INSERT INTO conversation_summaries VALUES (?,?,?,?,?,?,?,?,?)",
                (
                    "conv-run",
                    "Refatorar Widget",
                    18,
                    "2026-12-05 20:30:00.000000+00:00",
                    "CASCADE_RUN_STATUS_RUNNING",
                    json.dumps(["file:///home/cambrith/Projetos/wallpaper-interativo/"]),
                    1,
                    "",
                    0,
                ),
            )
            con.execute(
                "INSERT INTO conversation_summaries VALUES (?,?,?,?,?,?,?,?,?)",
                (
                    "conv-sub",
                    "",
                    2,
                    "2026-12-05 20:30:01.000000+00:00",
                    "CASCADE_RUN_STATUS_RUNNING",
                    json.dumps(["file:///home/cambrith/Projetos/wallpaper-interativo/"]),
                    1,
                    "conv-run",
                    0,
                ),
            )
            con.commit()
            con.close()

            tr_file = tr_dir / "transcript.jsonl"
            tr_file.write_text(
                "\n".join(
                    [
                        json.dumps(
                            {
                                "type": "PLANNER_RESPONSE",
                                "model": "gemini-4-neon-high",
                                "input_tokens": 12000,
                                "cache_read_tokens": 88000,
                                "tool_calls": [
                                    {
                                        "name": "update_steps",
                                        "args": {
                                            "steps": json.dumps(
                                                [
                                                    {"title": "Investigar causa", "status": "done"},
                                                    {"title": "Corrigir detector", "status": "in_progress"},
                                                    {"title": "Rodar testes", "status": "pending"},
                                                ]
                                            )
                                        },
                                    },
                                    {"name": "update_focus", "args": {"focus": '"Corrigindo sincronia"'}},
                                    {"name": "edit_file", "args": {"Path": '"/tmp/agentes.py"'}},
                                ],
                            }
                        ),
                        json.dumps({"type": "GENERIC", "status": "DONE"}),
                    ]
                )
                + "\n"
            )
            now = time.time()
            # Mesmo com mtime de 90s atrás, DB RUNNING mantém Antigravity ativo
            import os

            os.utime(tr_file, (now - 90, now - 90))
            procs = [
                {
                    "pid": 500,
                    "ppid": 1,
                    "comm": "antigravity",
                    "argv": ["/home/cambrith/.local/opt/Antigravity-x64/antigravity"],
                    "cmdline": "/home/cambrith/.local/opt/Antigravity-x64/antigravity",
                    "cwd": "/",
                    "ticks": 100,
                    "uptime_min": 15,
                }
            ]
            res = agentes.collect_agents(
                procs=procs,
                claude_dir=root / ".claude",
                agy_dir=agy_dir,
                codex_dir=root / ".codex",
                nod_dir=root / ".nod",
                cpu_cache_path=root / "cpu.json",
                now=now,
            )
            self.assertEqual(len(res["agents"]), 1)
            agy = res["agents"][0]
            self.assertEqual(agy["id"], "antigravity")
            self.assertNotEqual(agy["state"], "idle")
            self.assertEqual(agy["project"], "wallpaper-interativo")
            self.assertEqual(agy["cwd"], "/home/cambrith/Projetos/wallpaper-interativo")
            self.assertGreaterEqual(agy["subagents"], 1)
            self.assertEqual(agy["steps_done"], 1)
            self.assertEqual(agy["steps_total"], 3)
            self.assertEqual(agy["focus"], "Corrigir detector")
            self.assertIn("Gemini 4 Neon", agy["meta"])
            self.assertIn("100k ctx", agy["meta"])

    def test_antigravity_present_when_open_with_old_transcript_and_lock(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            agy_dir = root / ".gemini" / "antigravity"
            tr_dir = agy_dir / "brain" / "conv-old" / ".system_generated" / "logs"
            pres_dir = agy_dir / "presence"
            tr_dir.mkdir(parents=True)
            pres_dir.mkdir(parents=True)

            tr_file = tr_dir / "transcript.jsonl"
            tr_file.write_text(json.dumps({"type": "PLANNER_RESPONSE"}) + "\n")
            now = time.time()
            import os

            os.utime(tr_file, (now - 10800, now - 10800))

            lock_path = pres_dir / "conv-old.lock"
            lock_path.write_bytes(b"")
            with lock_path.open("rb+") as lf:
                fcntl.flock(lf.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                procs = [
                    {
                        "pid": 600,
                        "ppid": 1,
                        "comm": "antigravity",
                        "argv": ["/home/cambrith/.local/opt/Antigravity-x64/antigravity"],
                        "cmdline": "/home/cambrith/.local/opt/Antigravity-x64/antigravity",
                        "cwd": "/",
                        "ticks": 100,
                        "uptime_min": 60,
                    }
                ]
                res = agentes.collect_agents(
                    procs=procs,
                    claude_dir=root / ".claude",
                    agy_dir=agy_dir,
                    codex_dir=root / ".codex",
                    nod_dir=root / ".nod",
                    cpu_cache_path=root / "cpu.json",
                    now=now,
                )
            self.assertEqual(len(res["agents"]), 1)
            self.assertEqual(res["agents"][0]["id"], "antigravity")
            self.assertEqual(res["agents"][0]["state"], "idle")

    def test_claude_scratch_workspace_normalized_to_desktop(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            claude_dir = root / ".claude"
            slug = "-home-cambrith--config-Claude-scratch-workspaces-abc-scratch-2026-12-05-969006"
            proj_dir = claude_dir / "projects" / slug
            proj_dir.mkdir(parents=True)
            sid = "29cca92d-2d10-451f-95c3-07ffb6d227c5"
            (proj_dir / f"{sid}.jsonl").write_text(
                json.dumps(
                    {
                        "type": "assistant",
                        "cwd": "/home/cambrith/.config/Claude/scratch-workspaces/abc/scratch-2026-12-05-969006",
                        "message": {"role": "assistant", "content": [{"type": "text", "text": "ok"}], "stop_reason": "end_turn"},
                    }
                )
                + "\n"
            )
            info = agentes._analyze_claude_jsonl(proj_dir / f"{sid}.jsonl", time.time())
            self.assertEqual(info["project"], "Desktop")
            self.assertEqual(info["cwd"], "")
            self.assertNotIn("969006", info["project"])

    def test_process_tree_cpu_and_summary_schema(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            agy_dir = root / ".gemini" / "antigravity"
            agy_dir.mkdir(parents=True)
            now = time.time()
            cpu_cache = root / "agentes_cpu.json"
            cpu_cache.write_text(json.dumps({"ts": now - 2.0, "ticks": {"tree:700": 100}}))
            procs = [
                {
                    "pid": 700,
                    "ppid": 1,
                    "comm": "antigravity",
                    "argv": ["/home/cambrith/.local/opt/Antigravity-x64/antigravity"],
                    "cmdline": "/home/cambrith/.local/opt/Antigravity-x64/antigravity",
                    "cwd": "/",
                    "ticks": 100,
                    "uptime_min": 5,
                },
                {
                    "pid": 701,
                    "ppid": 700,
                    "comm": "language_server",
                    "argv": ["/home/cambrith/.local/opt/Antigravity-x64/resources/bin/language_server"],
                    "cmdline": "/home/cambrith/.local/opt/Antigravity-x64/resources/bin/language_server",
                    "cwd": "/",
                    "ticks": 40,
                    "uptime_min": 5,
                },
            ]
            res = agentes.collect_agents(
                procs=procs,
                clk_tck=100,
                claude_dir=root / ".claude",
                agy_dir=agy_dir,
                codex_dir=root / ".codex",
                nod_dir=root / ".nod",
                cpu_cache_path=cpu_cache,
                now=now,
            )
            self.assertEqual(len(res["agents"]), 1)
            self.assertEqual(res["agents"][0]["state"], "think")
            self.assertIn("launchers", res)
            self.assertIn("summary", res)
            self.assertIn("sessions_today", res["summary"])

    def test_nod_jsonl_stops_flicker_and_detects_real_tool_use(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            nod_dir = root / ".var" / "app" / "io.n8n.Nod"
            sess_dir = nod_dir / "config" / "nod" / "profiles" / "local" / "sessions" / "s1"
            sess_dir.mkdir(parents=True)
            jf = sess_dir / "run.jsonl"
            jf.write_text(
                "\n".join(
                    [
                        json.dumps({"type": "model_change", "modelId": "nvidia/nemotron-3-ultra-550b-a55b"}),
                        json.dumps({"type": "message", "message": {"role": "user", "content": [{"type": "text", "text": "Criar automação"}]}}),
                        json.dumps({"type": "message", "message": {"role": "assistant", "stopReason": "stop", "content": [{"type": "text", "text": "Pronto"}]}}),
                    ]
                )
                + "\n"
            )
            now = time.time()
            cpu_cache = root / "cpu.json"
            cpu_cache.write_text(json.dumps({"ts": now - 2.0, "ticks": {"tree:800": 100}}))
            procs = [
                {"pid": 800, "ppid": 1, "comm": "nod", "argv": ["/app/nod/nod"], "cmdline": "/app/nod/nod", "cwd": "/", "ticks": 107, "uptime_min": 20},
            ]
            res1 = agentes.collect_agents(
                procs=procs,
                clk_tck=100,
                claude_dir=root / ".claude",
                agy_dir=root / ".gemini" / "antigravity",
                codex_dir=root / ".codex",
                nod_dir=nod_dir,
                cpu_cache_path=cpu_cache,
                now=now,
            )
            self.assertEqual([a["id"] for a in res1["agents"]], ["nod"])
            self.assertEqual(res1["agents"][0]["state"], "idle")

            # Agora simula toolUse ativo em Nod
            jf.write_text(
                "\n".join(
                    [
                        json.dumps({"type": "model_change", "modelId": "nvidia/nemotron-3-ultra-550b-a55b"}),
                        json.dumps({"type": "message", "message": {"role": "assistant", "stopReason": "toolUse", "content": [{"type": "toolCall", "name": "send_message"}]}}),
                    ]
                )
                + "\n"
            )
            res2 = agentes.collect_agents(
                procs=procs,
                clk_tck=100,
                claude_dir=root / ".claude",
                agy_dir=root / ".gemini" / "antigravity",
                codex_dir=root / ".codex",
                nod_dir=nod_dir,
                cpu_cache_path=cpu_cache,
                now=now + 2.0,
            )
            self.assertEqual(res2["agents"][0]["state"], "run")
            self.assertIn("send_message", res2["agents"][0]["task"])
            self.assertIn("Nemotron 3", res2["agents"][0]["meta"])

    def test_antigravity_db_idle_not_overridden_by_electron_cpu(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            agy_dir = root / ".gemini" / "antigravity"
            tr_dir = agy_dir / "brain" / "conv-idle" / ".system_generated" / "logs"
            tr_dir.mkdir(parents=True)
            db = agy_dir / "conversation_summaries.db"
            con = sqlite3.connect(db)
            con.execute(
                "CREATE TABLE conversation_summaries ("
                "conversation_id text PRIMARY KEY, title text, step_count integer, "
                "last_modified_time text, status text, workspace_uris text, "
                "not_fully_idle integer, parent_conversation_id text, killed integer)"
            )
            con.execute(
                "INSERT INTO conversation_summaries VALUES (?,?,?,?,?,?,?,?,?)",
                ("conv-idle", "Sessão parada", 10, "2026-12-06 10:00:00.000000+00:00", "CASCADE_RUN_STATUS_IDLE", "", 0, "", 0),
            )
            con.commit()
            con.close()
            tr_file = tr_dir / "transcript.jsonl"
            tr_file.write_text(json.dumps({"type": "PLANNER_RESPONSE"}) + "\n")
            now = time.time()
            import os

            os.utime(tr_file, (now - 120, now - 120))
            cpu_cache = root / "cpu.json"
            cpu_cache.write_text(json.dumps({"ts": now - 2.0, "ticks": {"tree:810": 100}}))
            procs = [
                {"pid": 810, "ppid": 1, "comm": "antigravity", "argv": ["/home/cambrith/.local/opt/Antigravity-x64/antigravity"], "cmdline": "/home/cambrith/.local/opt/Antigravity-x64/antigravity", "cwd": "/", "ticks": 136, "uptime_min": 20},
            ]
            res = agentes.collect_agents(
                procs=procs,
                clk_tck=100,
                claude_dir=root / ".claude",
                agy_dir=agy_dir,
                codex_dir=root / ".codex",
                nod_dir=root / ".nod",
                cpu_cache_path=cpu_cache,
                now=now,
            )
            self.assertEqual([a["id"] for a in res["agents"]], ["antigravity"])
            self.assertEqual(res["agents"][0]["state"], "idle")

    def test_claude_end_turn_not_overridden_by_cpu_and_detects_live_child_and_new_prompt(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            claude_dir = root / ".claude"
            proj_dir = claude_dir / "projects" / "-home-cambrith-Projetos-app"
            proj_dir.mkdir(parents=True)
            sid = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
            jf = proj_dir / f"{sid}.jsonl"
            now = time.time()

            # 1) end_turn com 4% CPU -> deve permanecer idle
            jf.write_text(
                json.dumps(
                    {
                        "type": "assistant",
                        "cwd": "/home/cambrith/Projetos/app",
                        "message": {"role": "assistant", "stop_reason": "end_turn", "content": [{"type": "text", "text": "Pronto"}]},
                    }
                )
                + "\n"
            )
            cpu_cache = root / "cpu.json"
            cpu_cache.write_text(json.dumps({"ts": now - 2.0, "ticks": {"820": 100}}))
            procs = [
                {"pid": 820, "ppid": 1, "comm": "claude", "argv": ["claude", f"--resume={sid}"], "cmdline": f"claude --resume={sid}", "cwd": "/home/cambrith/Projetos/app", "ticks": 108, "uptime_min": 10},
            ]
            res1 = agentes.collect_agents(
                procs=procs, clk_tck=100, claude_dir=claude_dir, agy_dir=root / ".agy", codex_dir=root / ".codex", nod_dir=root / ".nod", cpu_cache_path=cpu_cache, now=now
            )
            self.assertEqual(res1["agents"][0]["state"], "idle")

            # 2) Novo prompt de usuário após end_turn antigo -> think
            jf.write_text(
                "\n".join(
                    [
                        json.dumps({"type": "assistant", "cwd": "/home/cambrith/Projetos/app", "message": {"role": "assistant", "stop_reason": "end_turn", "content": [{"type": "text", "text": "Pronto"}]}}),
                        json.dumps({"type": "user", "message": {"role": "user", "content": "Agora rode os testes"}}),
                    ]
                )
                + "\n"
            )
            res2 = agentes.collect_agents(
                procs=procs, clk_tck=100, claude_dir=claude_dir, agy_dir=root / ".agy", codex_dir=root / ".codex", nod_dir=root / ".nod", cpu_cache_path=cpu_cache, now=now
            )
            self.assertEqual(res2["agents"][0]["state"], "think")

            # 3) tool_use: Bash há 80s -> só fica run se houver processo filho vivo
            jf.write_text(
                json.dumps(
                    {
                        "type": "assistant",
                        "cwd": "/home/cambrith/Projetos/app",
                        "message": {"role": "assistant", "stop_reason": "tool_use", "content": [{"type": "tool_use", "id": "b1", "name": "Bash", "input": {"command": "pytest"}}]},
                    }
                )
                + "\n"
            )
            import os

            os.utime(jf, (now - 80, now - 80))
            res_no_child = agentes.collect_agents(
                procs=procs, clk_tck=100, claude_dir=claude_dir, agy_dir=root / ".agy", codex_dir=root / ".codex", nod_dir=root / ".nod", cpu_cache_path=cpu_cache, now=now
            )
            self.assertEqual(res_no_child["agents"][0]["state"], "idle")

            procs_with_child = procs + [
                {"pid": 821, "ppid": 820, "comm": "bash", "argv": ["bash", "-c", "pytest"], "cmdline": "bash -c pytest", "cwd": "/home/cambrith/Projetos/app", "ticks": 5, "uptime_min": 1},
            ]
            res_with_child = agentes.collect_agents(
                procs=procs_with_child, clk_tck=100, claude_dir=claude_dir, agy_dir=root / ".agy", codex_dir=root / ".codex", nod_dir=root / ".nod", cpu_cache_path=cpu_cache, now=now
            )
            self.assertEqual(res_with_child["agents"][0]["state"], "run")

    def test_minerva_ui_does_not_match_bash_mentioning_auren_app(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            procs = [
                {"pid": 900, "ppid": 1, "comm": "bash", "argv": ["bash", "-c", "grep auren_app.py /tmp/x"], "cmdline": "bash -c grep auren_app.py /tmp/x", "cwd": "/", "ticks": 10, "uptime_min": 0},
            ]
            res = agentes.collect_agents(
                procs=procs, claude_dir=root / ".claude", agy_dir=root / ".agy", codex_dir=root / ".codex", nod_dir=root / ".nod", cpu_cache_path=root / "cpu.json", now=time.time()
            )
            self.assertEqual(res["agents"], [])

    def _collect(self, root, procs, now, **kw):
        return agentes.collect_agents(
            procs=procs, clk_tck=100, claude_dir=root / ".claude", agy_dir=root / ".agy", codex_dir=root / ".codex",
            nod_dir=root / ".nod", copilot_dir=root / ".copilot", dsh_dir=root / ".dsh", cpu_cache_path=root / "cpu.json", now=now, **kw
        )

    def test_claude_sessions_grouped_with_registry_status(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            now = time.time()
            proj = root / ".claude" / "projects" / "-home-u-app"
            proj.mkdir(parents=True)
            (root / ".claude" / "sessions").mkdir(parents=True)
            msg = {"type": "assistant", "cwd": "/home/u/app", "message": {"role": "assistant", "stop_reason": "end_turn", "content": [{"type": "text", "text": "ok"}]}}
            procs = []
            for i, status in enumerate(("busy", "idle", "idle")):
                sid = f"0000000{i}-0000-0000-0000-000000000000"
                (proj / f"{sid}.jsonl").write_text(json.dumps(msg) + "\n")
                pid = 700 + i
                (root / ".claude" / "sessions" / f"{pid}.json").write_text(
                    json.dumps({"pid": pid, "sessionId": sid, "cwd": "/home/u/app", "status": status, "name": f"Tarefa {i}", "procStart": str(5000 + i)})
                )
                procs.append({"pid": pid, "ppid": 1, "comm": "claude", "argv": ["claude"], "cmdline": "claude", "cwd": "/home/u/app", "ticks": 1, "uptime_min": 3, "start_ticks": 5000 + i})
            res = self._collect(root, procs, now)
            # três sessões do mesmo agente -> um único mascote/cartão com as tarefas organizadas
            self.assertEqual(len(res["agents"]), 1)
            claude = res["agents"][0]
            self.assertEqual(claude["count"], 3)
            self.assertEqual(claude["active_count"], 1)
            self.assertEqual(claude["state"], "think")  # busy no registro, mesmo com end_turn no log
            self.assertEqual(claude["sessions"][0]["title"], "Tarefa 0")
            self.assertEqual({s["title"] for s in claude["sessions"]}, {"Tarefa 0", "Tarefa 1", "Tarefa 2"})
            self.assertEqual(res["summary"]["working"], 1)

            # PID reaproveitado (procStart diferente) não herda o status "busy" do registro antigo
            procs[0]["start_ticks"] = 9999
            res2 = self._collect(root, procs, now)
            self.assertEqual(res2["agents"][0]["active_count"], 0)

    def test_codex_app_server_and_mcp_are_not_false_positives(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            now = time.time()
            cache = root / "cpu.json"
            cache.write_text(json.dumps({"ts": now - 2.0, "ticks": {"810": 0, "811": 0}}))
            procs = [
                {"pid": 810, "ppid": 1, "comm": "codex", "argv": ["codex", "app-server"], "cmdline": "codex app-server", "cwd": "/", "ticks": 500, "uptime_min": 60},
                {"pid": 811, "ppid": 1, "comm": "codex", "argv": ["codex", "mcp-server"], "cmdline": "codex mcp-server", "cwd": "/", "ticks": 500, "uptime_min": 60},
            ]
            res = self._collect(root, procs, now)
            self.assertEqual(res["agents"], [])

    def test_codex_cli_state_comes_from_rollout_turn(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            now = time.time()
            day = root / ".codex" / "sessions" / "2026" / "12" / "08"
            day.mkdir(parents=True)
            roll = day / "rollout-a.jsonl"
            meta = {"type": "session_meta", "payload": {"id": "abc", "cwd": "/home/u/api", "originator": "codex-tui", "timestamp": "2020-01-01T00:00:00Z"}}
            started = {"type": "event_msg", "payload": {"type": "task_started"}}
            call = {"type": "response_item", "payload": {"type": "function_call", "name": "apply_patch"}}
            roll.write_text("\n".join(json.dumps(x) for x in (meta, started, call)) + "\n")
            procs = [{"pid": 820, "ppid": 1, "comm": "codex", "argv": ["codex"], "cmdline": "codex", "cwd": "/home/u/api", "ticks": 1, "uptime_min": 5}]
            res = self._collect(root, procs, now)
            self.assertEqual(res["agents"][0]["id"], "codex")
            self.assertEqual(res["agents"][0]["state"], "edit")

            done = {"type": "event_msg", "payload": {"type": "task_complete"}}
            roll.write_text("\n".join(json.dumps(x) for x in (meta, started, call, done)) + "\n")
            # CPU alta do TUI não vira "trabalhando" quando o turno já terminou
            (root / "cpu.json").write_text(json.dumps({"ts": now - 2.0, "ticks": {"820": 0}}))
            procs[0]["ticks"] = 400
            res2 = self._collect(root, procs, now)
            self.assertEqual(res2["agents"][0]["state"], "idle")

    def test_chatgpt_app_chats_count_as_codex_and_cpu_alone_is_not_work(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            now = time.time()
            day = root / ".codex" / "sessions" / "2026" / "12" / "08"
            day.mkdir(parents=True)

            def rollout(name, rid, cwd, events):
                meta = {"type": "session_meta", "payload": {"id": rid, "cwd": cwd, "originator": "Codex Desktop", "timestamp": "2020-01-01T00:00:00Z"}}
                (day / name).write_text("\n".join(json.dumps(x) for x in [meta] + events) + "\n")

            app = [
                {"pid": 900, "ppid": 1, "comm": "ChatGPT", "argv": ["/home/u/.local/opt/chatgpt/ChatGPT"], "cmdline": "/home/u/.local/opt/chatgpt/ChatGPT", "cwd": "/", "ticks": 0, "uptime_min": 30},
                {"pid": 901, "ppid": 900, "comm": "codex", "argv": ["/home/u/.local/opt/chatgpt/resources/codex", "app-server"], "cmdline": "codex app-server", "cwd": "/", "ticks": 0, "uptime_min": 30},
            ]
            # app aberto, CPU alta (usuário digitando/rolando), nenhum turno aberto: ninguém trabalhando
            (root / "cpu.json").write_text(json.dumps({"ts": now - 2.0, "ticks": {"900": 0, "901": 0}}))
            busy_app = [dict(p, ticks=900) for p in app]
            for _ in range(4):
                res = self._collect(root, busy_app, now)
            self.assertEqual(res["agents"], [])

            started = {"type": "event_msg", "payload": {"type": "task_started"}}
            answer = {"type": "response_item", "payload": {"type": "message", "role": "assistant"}}
            rollout("rollout-chat.jsonl", "chat1", "/home/u/Documents/Codex/2026-12-08/oi", [started, answer])
            rollout("rollout-proj.jsonl", "proj1", "/home/u/Projetos/api", [started, {"type": "response_item", "payload": {"type": "function_call", "name": "apply_patch"}}])
            res = self._collect(root, app, now)
            # conversa do app e projeto: um único mascote Codex com as duas sessões trabalhando
            self.assertEqual([a["id"] for a in res["agents"]], ["codex"])
            codex = res["agents"][0]
            self.assertEqual(codex["count"], 2)
            self.assertEqual(codex["active_count"], 2)
            self.assertEqual({s["state"] for s in codex["sessions"]}, {"think", "edit"})
            self.assertEqual(res["summary"]["working"], 2)

    def test_resumed_old_chat_found_via_thread_index_with_big_turn(self):
        import sqlite3
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            now = time.time()
            codex = root / ".codex"
            old = codex / "sessions" / "2026" / "11" / "02"  # dia antigo, fora da varredura dos dias recentes
            old.mkdir(parents=True)
            for d in ("03", "04", "05"):
                (codex / "sessions" / "2026" / "11" / d).mkdir()
            roll = old / "rollout-old.jsonl"
            meta = {"type": "session_meta", "payload": {"id": "old1", "cwd": "/home/u/Documents/Codex/2026-11-02/rem", "originator": "Codex Desktop", "timestamp": "2020-01-01T00:00:00Z"}}
            started = {"type": "event_msg", "payload": {"type": "task_started"}}
            ctx = {"type": "world_state", "payload": {"blob": "x" * 120000}}  # contexto grande depois do início do turno
            think = {"type": "response_item", "payload": {"type": "reasoning"}}
            roll.write_text("\n".join(json.dumps(x) for x in (meta, started, ctx, think)) + "\n")
            conn = sqlite3.connect(codex / "state_5.sqlite")
            conn.execute("CREATE TABLE threads (id TEXT, rollout_path TEXT, updated_at INTEGER, name TEXT, title TEXT, first_user_message TEXT, project_id TEXT)")
            conn.execute("INSERT INTO threads VALUES ('old1', ?, ?, 'Ajustar folha', '', '', NULL)", (str(roll), int(now)))
            conn.commit()
            conn.close()
            app = [{"pid": 900, "ppid": 1, "comm": "ChatGPT", "argv": ["/opt/chatgpt/ChatGPT"], "cmdline": "/opt/chatgpt/ChatGPT", "cwd": "/", "ticks": 0, "uptime_min": 3}]
            res = self._collect(root, app, now)
            self.assertEqual([a["id"] for a in res["agents"]], ["codex"])
            self.assertEqual(res["agents"][0]["state"], "think")
            self.assertEqual(res["agents"][0]["title"], "Ajustar folha")


class TestMinervaVsClaude(unittest.TestCase):
    def _collect(self, root, procs, now, **kw):
        return agentes.collect_agents(
            procs=procs, clk_tck=100, claude_dir=root / ".claude", agy_dir=root / ".agy", codex_dir=root / ".codex",
            nod_dir=root / ".nod", copilot_dir=root / ".copilot", dsh_dir=root / ".dsh", cpu_cache_path=root / "cpu.json", now=now, **kw
        )

    def _claude_session(self, root, pid, sid, cwd, status):
        slug = cwd.replace("/", "-")
        proj = root / ".claude" / "projects" / slug
        proj.mkdir(parents=True, exist_ok=True)
        (root / ".claude" / "sessions").mkdir(parents=True, exist_ok=True)
        msg = {"type": "assistant", "cwd": cwd, "message": {"role": "assistant", "stop_reason": "end_turn", "content": [{"type": "text", "text": "ok"}]}}
        (proj / f"{sid}.jsonl").write_text(json.dumps(msg) + "\n")
        (root / ".claude" / "sessions" / f"{pid}.json").write_text(
            json.dumps({"pid": pid, "sessionId": sid, "cwd": cwd, "status": status, "name": f"Sessão {pid}", "procStart": str(pid)})
        )

    def test_claude_launched_by_minerva_is_minerva_not_claude(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            now = time.time()
            self._claude_session(root, 901, "00000000-0000-0000-0000-000000000901", "/home/u/app", "busy")  # Minerva Dev pelo app
            self._claude_session(root, 902, "00000000-0000-0000-0000-000000000902", "/home/u/cli", "busy")  # Minerva Dev pelo terminal
            self._claude_session(root, 903, "00000000-0000-0000-0000-000000000903", "/home/u/eu", "busy")   # Claude do usuário
            self._claude_session(root, 904, "00000000-0000-0000-0000-000000000904", "/home/u/px", "idle")   # só o proxy fcc no ambiente
            procs = [
                {"pid": 800, "ppid": 1, "comm": "uvicorn", "argv": ["/venv/bin/python", "/venv/bin/uvicorn", "open_webui.main:app"], "cmdline": "/venv/bin/python /venv/bin/uvicorn open_webui.main:app", "cwd": "/", "ticks": 0, "uptime_min": 60},
                {"pid": 901, "ppid": 800, "comm": "claude", "argv": ["/opt/bin/claude", "-p", "oi"], "cmdline": "/opt/bin/claude -p oi", "cwd": "/home/u/app", "ticks": 0, "uptime_min": 1, "start_ticks": 901, "minerva_env": True},
                {"pid": 810, "ppid": 1, "comm": "python", "argv": ["python", "-m", "minerva_dev"], "cmdline": "python -m minerva_dev", "cwd": "/home/u/cli", "ticks": 0, "uptime_min": 5},
                {"pid": 902, "ppid": 810, "comm": "claude", "argv": ["/opt/bin/claude"], "cmdline": "/opt/bin/claude", "cwd": "/home/u/cli", "ticks": 0, "uptime_min": 1, "start_ticks": 902},
                {"pid": 903, "ppid": 1, "comm": "claude", "argv": ["claude"], "cmdline": "claude", "cwd": "/home/u/eu", "ticks": 0, "uptime_min": 1, "start_ticks": 903, "minerva_env": False},
                {"pid": 904, "ppid": 1, "comm": "claude", "argv": ["/opt/bin/claude"], "cmdline": "/opt/bin/claude", "cwd": "/home/u/px", "ticks": 0, "uptime_min": 1, "start_ticks": 904, "minerva_env": True},
            ]
            res = self._collect(root, procs, now)
            by_id = {a["id"]: a for a in res["agents"]}
            self.assertEqual(set(by_id), {"claude", "minerva"})
            self.assertEqual(by_id["claude"]["count"], 1)
            self.assertEqual(by_id["claude"]["sessions"][0]["project"], "eu")
            mdev = by_id["minerva"]
            self.assertEqual((mdev["name"], mdev["mascot"]), ("Minerva", "minerva"))
            # 3 sessões precisas (app, terminal e proxy), sem a entrada duplicada por CPU do "python -m minerva_dev"
            self.assertEqual(mdev["count"], 3)
            self.assertEqual(mdev["active_count"], 2)
            self.assertEqual({s["project"] for s in mdev["sessions"]}, {"app", "cli", "px"})
            self.assertEqual(res["summary"]["working"], 3)

    def test_minerva_voice_state_comes_from_daemon_socket(self):
        import socket as socketmod

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            now = time.time()
            sock_path = root / "voice.sock"
            srv = socketmod.socket(socketmod.AF_UNIX, socketmod.SOCK_STREAM)
            srv.bind(str(sock_path))
            srv.listen(2)
            snaps = [{"t": "snapshot", "state": "speaking", "detail": ""}, {"t": "snapshot", "state": "listening", "detail": ""}]

            def serve():
                for snap in snaps:
                    conn, _ = srv.accept()
                    conn.sendall((json.dumps(snap) + "\n").encode())
                    conn.close()

            th = threading.Thread(target=serve, daemon=True)
            th.start()
            procs = [{"pid": 850, "ppid": 1, "comm": "python", "argv": ["python", "-m", "minerva_voice"], "cmdline": "python -m minerva_voice", "cwd": "/", "ticks": 0, "uptime_min": 2}]
            try:
                res = self._collect(root, procs, now, voice_socket=sock_path)
                self.assertEqual([a["id"] for a in res["agents"]], ["minerva"])
                self.assertEqual(res["agents"][0]["count"], 1)
                self.assertEqual((res["agents"][0]["state"], res["agents"][0]["task"], res["agents"][0]["project"]), ("run", "Falando", "Voz"))
                res2 = self._collect(root, procs, now, voice_socket=sock_path)
                self.assertEqual(res2["agents"][0]["state"], "idle")
                self.assertEqual(res2["agents"][0]["task"], "Ouvindo você")
            finally:
                th.join(timeout=2)
                srv.close()


class TestMinervaUnificada(unittest.TestCase):
    def test_dev_chat_and_voice_are_one_minerva_with_three_sessions(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            procs = [
                {"pid": 860, "ppid": 1, "comm": "python", "argv": ["python", "auren_app.py"], "cmdline": "python auren_app.py", "cwd": "/", "ticks": 0, "uptime_min": 9},
                {"pid": 861, "ppid": 1, "comm": "python", "argv": ["python", "-m", "minerva_voice"], "cmdline": "python -m minerva_voice", "cwd": "/", "ticks": 0, "uptime_min": 3},
                {"pid": 862, "ppid": 1, "comm": "fcc-claude", "argv": ["fcc-claude"], "cmdline": "fcc-claude", "cwd": "/home/u/proj", "ticks": 0, "uptime_min": 2},
            ]
            res = agentes.collect_agents(
                procs=procs, clk_tck=100, claude_dir=root / ".claude", agy_dir=root / ".agy", codex_dir=root / ".codex",
                nod_dir=root / ".nod", copilot_dir=root / ".copilot", dsh_dir=root / ".dsh", cpu_cache_path=root / "cpu.json",
                now=time.time(), voice_socket=root / "sem-socket.sock",
            )
            self.assertEqual([a["id"] for a in res["agents"]], ["minerva"])
            minerva = res["agents"][0]
            self.assertEqual((minerva["name"], minerva["mascot"], minerva["count"]), ("Minerva", "minerva", 3))
            self.assertEqual({s["project"] for s in minerva["sessions"]}, {"proj", "Chat", "Voz"})


class TestSpritesheets(unittest.TestCase):
    def test_every_mascot_sheet_keeps_body_fixed_between_frames(self):
        spec = importlib.util.spec_from_file_location("spritesheets", CODE_DIR.parent.parent.parent / "tools" / "spritesheets.py")
        ss = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(ss)
        names = list(ss.CFG) + list(ss.BRAND_ROBOTS)
        for name in names:
            sheet = ss.read_png(ss.ASSETS_DIR / f"{name}_sheet.png")
            self.assertEqual((len(sheet[0]), len(sheet)), (ss.CELL_W * ss.COLS, ss.CELL_H * len(ss.ROWS)), name)
            legs = ss.CFG.get(name, ss.GENERIC_CFG)["legs"]

            def cell(r, c):
                return [row[c * ss.CELL_W:(c + 1) * ss.CELL_W] for row in sheet[r * ss.CELL_H:(r + 1) * ss.CELL_H]]

            def opaque_cols(cl, y):
                return [x for x in range(ss.CELL_W) if cl[y][x][3] > 127]

            base = cell(0, 0)
            # corpo (acima das pernas) tem a mesma silhueta em todo quadro de andar: só as pernas se mexem
            for c in (0, 2):
                walk = cell(1, c)
                for y in range(ss.TOP, ss.TOP + legs - 1):
                    self.assertEqual(opaque_cols(walk, y), opaque_cols(base, y), f"{name} walk{c} linha {y}")
            # nenhum quadro sai da célula pela lateral nem fica vazio
            for r in range(len(ss.ROWS)):
                for c in range(4):
                    self.assertTrue(any(p[3] > 127 for row in cell(r, c) for p in row), f"{name} {r},{c} vazio")


class TestFocoDbus(unittest.TestCase):
    def test_foco_enable_status_idempotent_and_disable(self):
        before = foco._query_dbus_inhibited()
        with tempfile.TemporaryDirectory() as tmp:
            state_file = Path(tmp) / "foco.json"
            r1 = foco.cmd_enable(state_file, "Teste Pomodoro", watch_pid=os.getpid(), max_seconds=30)
            try:
                self.assertTrue(r1["ok"], r1)
                self.assertTrue(r1["inhibited"])
                self.assertFalse(r1["already_active"])
                self.assertTrue(state_file.exists())
                self.assertEqual(state_file.stat().st_mode & 0o777, 0o600)

                st1 = foco.cmd_status(state_file)
                self.assertTrue(st1["active"])
                self.assertEqual(st1["pid"], r1["pid"])
                self.assertTrue(st1["dbus_inhibited"])

                r2 = foco.cmd_enable(state_file, "Teste Pomodoro", watch_pid=os.getpid(), max_seconds=30)
                self.assertTrue(r2["ok"])
                self.assertTrue(r2["inhibited"])
                self.assertTrue(r2["already_active"])
                self.assertEqual(r2["pid"], r1["pid"])

                r3 = foco.cmd_disable(state_file)
                self.assertTrue(r3["ok"])
                self.assertFalse(r3["inhibited"])
                self.assertTrue(r3["was_active"])
                self.assertFalse(state_file.exists())
                self.assertFalse(foco._is_foco_pid(r1["pid"]))

                st2 = foco.cmd_status(state_file)
                self.assertFalse(st2["active"])
                self.assertIsNone(st2["pid"])
                self.assertEqual(st2["dbus_inhibited"], before)
            finally:
                foco.cmd_disable(state_file)


class TestPomodoroDados(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    @staticmethod
    def ms(y, m, d, hh=10, mm=0):
        return int(__import__("datetime").datetime(y, m, d, hh, mm).timestamp() * 1000)

    def rec(self, day, minutes=50, kind="completo", hh=10, rid=None):
        start = self.ms(2026, 12, day, hh)
        raw = {"start": start, "end": start + minutes * 60000, "minutes": minutes, "kind": kind}
        if rid:
            raw["id"] = rid
        return raw

    def test_estado_ida_e_volta_atomica_e_corrompido(self):
        raw = {"phase": "focus", "running": True, "endTimeMs": 5000, "remainingMs": 4000, "totalSeconds": 3000,
               "completedToday": 2, "cycleIndex": 1, "day": "2026-12-09", "focusMode": True}
        saved = pomodoro.write_estado(raw, self.dir)
        self.assertEqual(saved["phase"], "focus")
        self.assertEqual(pomodoro.read_estado(self.dir), saved)
        self.assertEqual((self.dir / "estado.json").stat().st_mode & 0o777, 0o600)
        self.assertFalse((self.dir / "estado.json.tmp").exists())
        (self.dir / "estado.json").write_text("{quebrado", encoding="utf-8")
        self.assertIsNone(pomodoro.read_estado(self.dir))
        self.assertIsNone(pomodoro.write_estado({"phase": "xx", "day": "2026-12-09"}, self.dir))
        self.assertIsNone(pomodoro.write_estado({"phase": "focus", "day": "ontem"}, self.dir))

    def test_registrar_valida_ignora_linhas_ruins_e_nao_duplica(self):
        self.assertIsNotNone(pomodoro.append_record(self.rec(9, rid="a"), self.dir))
        pomodoro.append_record(self.rec(9, rid="a"), self.dir)
        self.assertIsNone(pomodoro.append_record({"start": 0, "end": 0, "minutes": 5}, self.dir))
        self.assertIsNone(pomodoro.append_record({**self.rec(9), "minutes": 0}, self.dir))
        self.assertIsNone(pomodoro.append_record({**self.rec(9), "kind": "outro"}, self.dir))
        with open(self.dir / "historico.jsonl", "a", encoding="utf-8") as fh:
            fh.write("lixo\n{\"id\": 1}\n")
        hist = pomodoro.load_history(self.dir)
        self.assertEqual([r["id"] for r in hist], ["a"])

    def test_resumo_hoje_semana_mes_streak_e_media(self):
        now = __import__("datetime").datetime(2026, 12, 9, 15, 0)  # quarta-feira
        for day, minutes in ((9, 50), (9, 25), (8, 50), (7, 100), (1, 30)):
            pomodoro.append_record(self.rec(day, minutes, hh=8 + day % 3), self.dir)
        r = pomodoro.resumo(self.dir, now=now)
        self.assertEqual(r["today"]["minutes"], 75)
        self.assertEqual(r["week"]["start"], "2026-12-07")
        self.assertEqual([d["minutes"] for d in r["week"]["days"]], [100, 50, 75, 0, 0, 0, 0])
        self.assertEqual(r["week"]["minutes"], 225)
        self.assertEqual(r["month"]["minutes"], 255)
        self.assertEqual(r["streak"], 3)
        self.assertEqual(r["days_used"], 4)
        self.assertEqual(r["total_minutes"], 255)
        self.assertEqual(r["avg_minutes_per_day"], 64)
        dom = pomodoro.resumo(self.dir, week_start="dom", now=now)
        self.assertEqual(dom["week"]["start"], "2026-12-06")

    def test_streak_conta_ate_ontem_se_hoje_vazio_e_para_no_buraco(self):
        now = __import__("datetime").datetime(2026, 12, 9, 9, 0)
        for day in (8, 7, 5):
            pomodoro.append_record(self.rec(day), self.dir)
        self.assertEqual(pomodoro.resumo(self.dir, now=now)["streak"], 2)
        self.assertEqual(pomodoro.resumo(self.dir / "vazio", now=now)["streak"], 0)

    def test_parciais_podem_ser_excluidos(self):
        now = __import__("datetime").datetime(2026, 12, 9, 9, 0)
        pomodoro.append_record(self.rec(9, 50), self.dir)
        pomodoro.append_record(self.rec(9, 10, kind="parcial", hh=14), self.dir)
        self.assertEqual(pomodoro.resumo(self.dir, now=now)["today"]["minutes"], 60)
        self.assertEqual(pomodoro.resumo(self.dir, include_partial=False, now=now)["today"]["minutes"], 50)

    def test_cli_estado_registrar_resumo(self):
        env = {**os.environ, "POMODORO_DIR": str(self.dir)}
        script = str(CODE_DIR / "pomodoro.py")

        def run(*args):
            out = subprocess.run(["python3", "-I", script, *args], capture_output=True, text=True, env=env)
            return json.loads(out.stdout.strip().splitlines()[-1])

        self.assertIsNone(run("estado", "--ler")["estado"])
        est = {"phase": "short", "day": "2026-12-09", "totalSeconds": 300, "remainingMs": 1000}
        self.assertTrue(run("estado", "--gravar", json.dumps(est))["ok"])
        self.assertEqual(run("estado", "--ler")["estado"]["phase"], "short")
        self.assertTrue(run("registrar", json.dumps(self.rec(9)))["ok"])
        self.assertFalse(run("registrar", "{}")["ok"])
        self.assertEqual(run("resumo")["sessions"], 1)


class TestPomodoroTarefasEHistorico(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def act(self, **kw):
        return pomodoro.tarefas_acao(kw, self.dir)

    @staticmethod
    def ms(d, hh=10, mm=0):
        return int(__import__("datetime").datetime(2026, 12, d, hh, mm).timestamp() * 1000)

    def test_tarefas_add_edit_select_e_atual(self):
        st = self.act(action="add", name="  Estudar  ", est=3, project="Faculdade")
        self.assertEqual((st["tasks"][0]["name"], st["tasks"][0]["est"], st["current"]), ("Estudar", 3, st["tasks"][0]["id"]))
        self.act(action="add", name="Ler artigo")
        self.act(action="add", name="")
        st = self.act(action="add", name="x" * 200, est=500)
        self.assertEqual((len(st["tasks"]), len(st["tasks"][2]["name"]), st["tasks"][2]["est"]), (3, 80, 99))
        tid = st["tasks"][1]["id"]
        st = self.act(action="select", id=tid)
        self.assertEqual(st["current"], tid)
        st = self.act(action="edit", id=tid, name="Ler 2 artigos", est=2, note="cap. 3")
        self.assertEqual((st["tasks"][1]["name"], st["tasks"][1]["note"]), ("Ler 2 artigos", "cap. 3"))
        with self.assertRaises(ValueError):
            self.act(action="explodir")

    def test_contar_foco_auto_check_e_proxima(self):
        self.act(action="add", name="A", est=2)
        st = self.act(action="add", name="B", est=1)
        a, b = st["tasks"][0]["id"], st["tasks"][1]["id"]
        st = self.act(action="count", auto_check=True, bottom=True, auto_next=True)
        self.assertEqual((st["tasks"][0]["done_count"], st["tasks"][0]["finished"], st["current"]), (1, False, a))
        st = self.act(action="count", auto_check=True, bottom=True, auto_next=True)
        self.assertEqual([t["id"] for t in st["tasks"]], [b, a])           # concluída vai para o fim
        self.assertTrue(st["tasks"][1]["finished"])
        self.assertEqual(st["current"], b)                                 # avança para a próxima
        st = self.act(action="count", auto_check=False)                    # sem auto check só soma
        self.assertEqual((st["tasks"][0]["done_count"], st["tasks"][0]["finished"]), (1, False))

    def test_toggle_mover_limpar_e_zerar(self):
        for n in "ABC":
            st = self.act(action="add", name=n, est=2)
        ids = [t["id"] for t in st["tasks"]]
        self.act(action="count")
        st = self.act(action="toggle", id=ids[0], bottom=True)
        self.assertEqual([t["name"] for t in st["tasks"]], ["B", "C", "A"])
        self.assertEqual(st["current"], ids[1])                            # A concluída deixa de ser a atual
        st = self.act(action="move", id=ids[2], to=0)
        self.assertEqual([t["name"] for t in st["tasks"]], ["C", "B", "A"])
        st = self.act(action="zero_counts")
        self.assertTrue(all(t["done_count"] == 0 for t in st["tasks"]))
        st = self.act(action="clear_done")
        self.assertEqual([t["name"] for t in st["tasks"]], ["C", "B"])
        st = self.act(action="clear_all")
        self.assertEqual((st["tasks"], st["current"]), ([], None))

    def test_modelos_salvar_carregar_apagar_e_arquivo_corrompido(self):
        self.act(action="add", name="Revisar", est=2, project="P")
        self.act(action="save_template", name="Rotina")
        self.act(action="clear_all")
        st = self.act(action="load_template", name="Rotina")
        self.assertEqual((st["tasks"][0]["name"], st["tasks"][0]["done_count"], st["tasks"][0]["project"]), ("Revisar", 0, "P"))
        st = self.act(action="load_template", name="Rotina", replace=True)
        self.assertEqual(len(st["tasks"]), 1)
        st = self.act(action="delete_template", name="Rotina")
        self.assertEqual(st["templates"], [])
        (self.dir / "tarefas.json").write_text("{lixo", encoding="utf-8")
        self.assertEqual(pomodoro.read_tasks(self.dir)["tasks"], [])
        self.assertTrue((self.dir / "tarefas.json.bak").exists())

    def test_registro_guarda_tarefa_e_projeto_e_resumo_soma_por_projeto(self):
        base = {"start": self.ms(9), "end": self.ms(9) + 50 * 60000, "minutes": 50, "kind": "completo"}
        pomodoro.append_record({**base, "id": "a", "tarefa": "Estudar", "projeto": "Faculdade"}, self.dir)
        pomodoro.append_record({**base, "id": "b", "start": self.ms(9, 12), "end": self.ms(9, 12) + 25 * 60000, "minutes": 25,
                                "projeto": "Faculdade"}, self.dir)
        pomodoro.append_record({**base, "id": "c", "start": self.ms(8), "end": self.ms(8) + 25 * 60000, "minutes": 25}, self.dir)
        res = pomodoro.resumo(self.dir, now=__import__("datetime").datetime(2026, 12, 9, 15, 0))
        self.assertEqual(res["projects"], [{"name": "Faculdade", "minutes": 75}])
        self.assertEqual(len(res["last30"]), 30)
        self.assertEqual(res["last30"][-1], {"date": "2026-12-09", "minutes": 75})

    def test_listar_agrupa_em_blocos_e_pagina(self):
        for i, (hh, mm) in enumerate([(9, 0), (10, 5), (14, 0), (15, 0)]):
            st = self.ms(9, hh, mm)
            pomodoro.append_record({"id": f"r{i}", "start": st, "end": st + 50 * 60000, "minutes": 50, "kind": "completo"}, self.dir)
        res = pomodoro.listar(self.dir, gap_min=20)
        # 9:00-9:50, 10:05 (gap 15) | 14:00-14:50, 15:00 (gap 10) => dois blocos de 2 focos
        self.assertEqual([(b["count"], b["minutes"]) for b in res["blocos"]], [(2, 100), (2, 100)])
        self.assertEqual(res["blocos"][0]["sessions"][0]["id"], "r3")      # mais novo primeiro
        self.assertEqual(pomodoro.listar(self.dir, pagina=2, por=1)["blocos"][0]["sessions"][-1]["id"], "r0")
        self.assertEqual(pomodoro.listar(self.dir, por=1)["paginas"], 2)

    def test_editar_apagar_com_backup_e_validacao(self):
        st = self.ms(9)
        pomodoro.append_record({"id": "e1", "start": st, "end": st + 50 * 60000, "minutes": 50, "kind": "completo"}, self.dir)
        pomodoro.append_record({"id": "e2", "start": st + 3600000 * 3, "end": st + 3600000 * 3 + 25 * 60000, "minutes": 25, "kind": "manual"}, self.dir)
        rec = pomodoro.editar({"id": "e1", "minutes": 40, "tarefa": "Nova"}, self.dir)
        self.assertEqual((rec["minutes"], rec["end"] - rec["start"], rec["tarefa"]), (40, 40 * 60000, "Nova"))
        self.assertTrue((self.dir / "historico.jsonl.bak").exists())
        rec = pomodoro.editar({"id": "e1", "tarefa": ""}, self.dir)
        self.assertNotIn("tarefa", rec)
        with self.assertRaises(ValueError):
            pomodoro.editar({"id": "nao-existe", "minutes": 10}, self.dir)
        with self.assertRaises(ValueError):
            pomodoro.editar({"id": "e1", "minutes": 0}, self.dir)
        self.assertEqual(pomodoro.apagar("e2", self.dir), 1)
        with self.assertRaises(ValueError):
            pomodoro.apagar("e2", self.dir)
        self.assertEqual([r["id"] for r in pomodoro.load_history(self.dir)], ["e1"])

    def test_exportar_csv(self):
        st = self.ms(9, 14, 30)
        pomodoro.append_record({"id": "c1", "start": st, "end": st + 25 * 60000, "minutes": 25, "kind": "completo",
                                "tarefa": "Ler, bem", "projeto": "P"}, self.dir)
        out = pomodoro.exportar(str(self.dir / "x" / "h.csv"), self.dir)
        self.assertEqual(out["registros"], 1)
        rows = list(__import__("csv").reader(open(out["arquivo"], encoding="utf-8")))
        self.assertEqual(rows[0], ["data", "inicio", "fim", "minutos", "tipo", "tarefa", "projeto"])
        self.assertEqual(rows[1], ["2026-12-09", "14:30", "14:55", "25", "completo", "Ler, bem", "P"])

    def test_importar_pomofocus_e_idempotente(self):
        f = self.dir / "pf.json"
        items = [{"date": "2025-10-01", "start": "08:00", "minutes": 25, "task": "A", "project": "P"},
                 {"date": "2025-10-01", "start": "09:00", "minutes": 25.0},
                 {"date": "ruim", "minutes": 25}, {"date": "2025-10-02", "minutes": 0}]
        f.write_text(json.dumps({"items": items}), encoding="utf-8")
        self.assertEqual(pomodoro.importar_pomofocus(str(f), self.dir), {"adicionados": 2, "ignorados": 0, "invalidos": 2})
        self.assertEqual(pomodoro.importar_pomofocus(str(f), self.dir), {"adicionados": 0, "ignorados": 2, "invalidos": 2})
        hist = pomodoro.load_history(self.dir)
        self.assertEqual((len(hist), {r["kind"] for r in hist}, hist[0].get("projeto")), (2, {"importado"}, "P"))

    def test_importar_csv_com_cabecalhos_tolerantes(self):
        f = self.dir / "pf.csv"
        f.write_text("Date,Start,Minutes,Task,Project\n2025-10-03,08:30,25,Ler,Faculdade\n2025-10-03,09:00,50,,\n", encoding="utf-8")
        self.assertEqual(pomodoro.importar_pomofocus(str(f), self.dir)["adicionados"], 2)
        self.assertEqual(pomodoro.importar_pomofocus(str(f), self.dir)["adicionados"], 0)
        self.assertEqual(sum(r["minutes"] for r in pomodoro.load_history(self.dir)), 75)

    def test_cli_tarefas_listar_exportar(self):
        env = {**os.environ, "POMODORO_DIR": str(self.dir)}
        run = lambda *a: json.loads(subprocess.run(["python3", "-I", str(CODE_DIR / "pomodoro.py"), *a], capture_output=True, text=True, env=env).stdout)  # noqa: E731
        self.assertTrue(run("tarefas", "--acao", json.dumps({"action": "add", "name": "CLI", "est": 2}))["ok"])
        self.assertEqual(run("tarefas", "--ler")["tasks"][0]["name"], "CLI")
        self.assertFalse(run("tarefas", "--acao", '{"action":"x"}')["ok"])
        self.assertEqual(run("listar")["total_blocos"], 0)
        self.assertEqual(run("exportar", "--saida", str(self.dir / "o.csv"))["registros"], 0)


class TestPomodoroNotificacao(unittest.TestCase):
    """pomodoro.py notificar contra um servidor de notificações falso num barramento privado."""

    @classmethod
    def setUpClass(cls):
        cls.bus = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--print-address=1"],
                                   stdout=subprocess.PIPE, text=True)
        cls.addr = cls.bus.stdout.readline().strip()
        cls.tmp = tempfile.TemporaryDirectory()

    @classmethod
    def tearDownClass(cls):
        cls.bus.terminate()
        cls.bus.wait(timeout=5)
        cls.tmp.cleanup()

    def run_case(self, mode, args, action="iniciar"):
        log = Path(self.tmp.name) / f"{mode}-{len(args)}.log"
        log.unlink(missing_ok=True)
        env = {**os.environ, "DBUS_SESSION_BUS_ADDRESS": self.addr, "FAKE_MODE": mode, "FAKE_ACTION": action, "FAKE_LOG": str(log)}
        daemon = subprocess.Popen(["python3", str(Path(__file__).parent / "fake_notifd.py")], env=env,
                                  stdout=subprocess.PIPE, text=True)
        try:
            self.assertEqual(daemon.stdout.readline().strip(), "READY")
            out = subprocess.run(["python3", "-I", str(CODE_DIR / "pomodoro.py"), "notificar", *args],
                                 capture_output=True, text=True, env=env, timeout=20)
            result = json.loads(out.stdout.strip().splitlines()[-1])
        finally:
            daemon.terminate()
            daemon.wait(timeout=5)
            daemon.stdout.close()
        entries = [json.loads(l) for l in log.read_text(encoding="utf-8").splitlines()] if log.exists() else []
        return result, entries

    def test_parse_actions(self):
        self.assertEqual(pomodoro.parse_actions(["iniciar:Iniciar pausa", "pular:Pular", "ruim", ":x", "a:"]),
                         ["iniciar", "Iniciar pausa", "pular", "Pular"])

    def test_clique_no_botao_devolve_o_id_e_notificacao_fica_persistente(self):
        res, log = self.run_case("action", ["--titulo", "Foco concluído", "--corpo", "Pausa pronta",
                                            "--acao", "iniciar:Iniciar pausa", "--acao", "pular:Pular", "--espera", "10"])
        self.assertEqual(res["acao"], "iniciar")
        notify = log[0]
        self.assertEqual((notify["title"], notify["actions"], notify["timeout"]), ("Foco concluído", ["iniciar", "Iniciar pausa", "pular", "Pular"], 0))

    def test_botao_pular(self):
        res, _ = self.run_case("action", ["--titulo", "t", "--acao", "iniciar:A", "--acao", "pular:B", "--espera", "10"], action="pular")
        self.assertEqual(res["acao"], "pular")

    def test_fechar_sem_clicar(self):
        res, _ = self.run_case("closed", ["--titulo", "t", "--acao", "iniciar:A", "--espera", "10"])
        self.assertEqual(res["acao"], "fechada")

    def test_sem_resposta_expira_e_fecha_a_notificacao(self):
        res, log = self.run_case("none", ["--titulo", "t", "--acao", "iniciar:A", "--espera", "1"])
        self.assertEqual(res["acao"], "timeout")
        self.assertTrue(any(e["m"] == "Close" for e in log))

    def test_sem_acoes_nao_espera_e_usa_timeout(self):
        res, log = self.run_case("none", ["--titulo", "Lembrete", "--sem-acoes", "--timeout-ms", "6000"])
        self.assertEqual(res["acao"], "sem_acoes")
        self.assertEqual((log[0]["actions"], log[0]["timeout"]), ([], 6000))


class TestAudioJs(unittest.TestCase):
    def test_audio_js_syntax_and_halt_for_focus(self):
        audio_js = CODE_DIR.parent / "ui" / "audio" / "audio.js"
        chk = subprocess.run(["node", "--check", str(audio_js)], capture_output=True, text=True)
        self.assertEqual(chk.returncode, 0, chk.stderr)

        harness = r"""
const fs = require("fs");
const vm = require("vm");
const code = fs.readFileSync(process.argv[1], "utf8");

class FakeAudio {
  constructor() {
    this.src = "";
    this.paused = true;
    this.currentTime = 0;
    this.duration = 180;
    this.preload = "auto";
    this._listeners = {};
    (FakeAudio.all = FakeAudio.all || []).push(this);
  }
  getAttribute(k) { return k === "src" ? (this.src || null) : null; }
  removeAttribute(k) { if (k === "src") this.src = ""; }
  load() {}
  play() {
    this.paused = false;
    (this._listeners.play || []).forEach(fn => fn());
    return Promise.resolve();
  }
  pause() {
    this.paused = true;
    (this._listeners.pause || []).forEach(fn => fn());
  }
  addEventListener(ev, fn) {
    (this._listeners[ev] = this._listeners[ev] || []).push(fn);
  }
}

function makeParam(val) {
  return {
    value: val,
    cancelScheduledValues() {},
    setValueAtTime(v) { this.value = v; },
    linearRampToValueAtTime(v) { this.value = v; },
    exponentialRampToValueAtTime(v) { this.value = v; },
  };
}

class FakeAudioContext {
  constructor() {
    this.currentTime = 1.0; this.sampleRate = 44100; this.state = "running"; this.destination = {};
    this.oscCount = 0; this.disconnectedCount = 0; this.gains = [];
    globalThis._lastAudioCtx = this;
  }
  resume() { return Promise.resolve(); }
  createGain() {
    const self = this;
    const node = { gain: makeParam(1), connect() {}, disconnect() { self.disconnectedCount++; } };
    this.gains.push(node);
    return node;
  }
  createBiquadFilter() { return { type: "", frequency: { value: 0 }, Q: { value: 0 }, gain: makeParam(0), connect() {} }; }
  createDynamicsCompressor() { return { threshold: {}, knee: {}, ratio: {}, attack: {}, release: {}, connect() {} }; }
  createAnalyser() { return { fftSize: 2048, frequencyBinCount: 1024, getByteFrequencyData() {} }; }
  createMediaElementSource() { return { connect() {} }; }
  createOscillator() {
    const self = this;
    this.oscCount++;
    return {
      type: "sine",
      frequency: makeParam(440),
      onended: null,
      connect() {},
      disconnect() { self.disconnectedCount++; },
      start() {},
      stop() { if (typeof this.onended === "function") this.onended(); }
    };
  }
}

const fakeCtx2d = {
  clearRect() {}, beginPath() {}, roundRect() {}, save() {}, restore() {}, fill() {},
  createLinearGradient() { return { addColorStop() {} }; }
};
const fakeCanvas = { clientWidth: 300, clientHeight: 50, width: 300, height: 50, getContext: () => fakeCtx2d };
const doc = { title: "", hidden: false, getElementById: () => fakeCanvas, addEventListener() {} };

const sandbox = {
  console, Math, JSON, Date, Number, String, Array, Object, Boolean, Uint8Array, Float32Array,
  performance: { now: () => 1000 },
  devicePixelRatio: 1,
  requestAnimationFrame: () => 0,
  addEventListener: () => {},
  setTimeout, clearTimeout, setInterval, clearInterval,
  Audio: FakeAudio,
  AudioContext: FakeAudioContext,
  document: doc,
  window: {},
};
sandbox.window = sandbox;
vm.runInNewContext(code, sandbox);

const tracks = [
  { url: "file:///a.opus", name: "Artista A - Faixa 1", lufs: -14 },
  { url: "file:///b.opus", name: "Artista B - Faixa 2", lufs: -14 },
];
sandbox.wp.setSettings({ volume: 0.6, shuffle: false, repeatCount: 0, autoplay: false, visualizer: true, reactive: true, eqEnabled: false, eqBands: [0,0,0,0,0], accent: "#7fc4ff", visible: true, pomodoroActive: false });
sandbox.wp.setPlaylist(tracks, { startPlaying: true });
let st = JSON.parse(doc.title);
if (!st.playing) throw new Error("Esperava playing=true apos startPlaying");
if (typeof st.sentAt !== "number" || st.sentAt <= 0) throw new Error("Esperava sentAt valido no estado");
if (typeof st.latency !== "number" || st.latency < 0) throw new Error("Esperava latency nao-negativa no estado");
const beforeUrl = st.url;

// Atualizacao de playlist sem lufs nao deve zerar o lufs da faixa atual (evita salto de volume)
const loudTracks = [
  { url: "file:///a.opus", name: "Artista A - Faixa 1", lufs: -8 },
  { url: "file:///b.opus", name: "Artista B - Faixa 2", lufs: -14 },
];
sandbox.wp.setPlaylist(loudTracks, { startPlaying: true });
sandbox.wp.setPlaylist([
  { url: "file:///a.opus", name: "Artista A - Faixa 1", lufs: null },
  { url: "file:///b.opus", name: "Artista B - Faixa 2", lufs: -14 },
], {});
// Verifica que nenhum deck foi rebaixado para ganho 1.0 (0 dB); o deck ativo mantém ~0.501 (-6 dB)
const deckGains = globalThis._lastAudioCtx ? globalThis._lastAudioCtx.gains.slice(2, 4).map(g => g.gain.value) : [];
if (!deckGains.some(v => Math.abs(v - 0.501187) < 0.02)) {
  throw new Error("Esperava preservacao do ganho LUFS (~0.501) mesmo com lufs:null, veio " + JSON.stringify(deckGains));
}
sandbox.wp.setPlaylist(tracks, { startPlaying: true });

sandbox.wp.command("seek", 0.25);
sandbox.wp.command("haltForFocus");
st = JSON.parse(doc.title);
if (st.playing) throw new Error("Esperava playing=false apos haltForFocus");
if (st.bass !== 0) throw new Error("Esperava bass=0 apos haltForFocus");
if (st.url !== beforeUrl) throw new Error("Esperava faixa preservada apos haltForFocus");
if (Math.abs(st.pos - 45) > 0.1) throw new Error("Esperava posicao preservada (45s), veio " + st.pos);

// Autoplay nao pode disparar enquanto pomodoroActive=true
sandbox.wp.setSettings({ volume: 0.6, shuffle: false, repeatCount: 0, autoplay: true, visualizer: true, reactive: true, eqEnabled: false, eqBands: [0,0,0,0,0], accent: "#7fc4ff", visible: true, pomodoroActive: true });
sandbox.wp.setPlaylist(tracks, {});
st = JSON.parse(doc.title);
if (st.playing) throw new Error("Autoplay nao deve tocar com pomodoroActive=true");

// Sons do Pomodoro: inicio, fim de foco (cristal), fim de pausa (marimba) e alias chime
const beforeOsc = globalThis._lastAudioCtx ? globalThis._lastAudioCtx.oscCount : 0;
sandbox.wp.command("pomoSound", { kind: "start", style: "sino", volume: 0.7 });
sandbox.wp.command("pomoSound", { kind: "end_focus", style: "cristal", volume: 0.8 });
sandbox.wp.command("pomoSound", { kind: "end_break", style: "marimba", volume: 0.6 });
sandbox.wp.command("chime");
const c = globalThis._lastAudioCtx;
if (!c || (c.oscCount - beforeOsc) < 16) throw new Error("Esperava osciladores criados para os 4 eventos Pomodoro");
if (c.disconnectedCount < 32) throw new Error("Esperava cleanup disconnect dos nos de audio");

// Ruido branco: liga com noiseActive, fica fora da musica, alterna elementos perto do fim e desliga com fade
const base = { volume: 0.6, shuffle: false, repeatCount: 0, autoplay: false, visualizer: true, reactive: true, eqEnabled: false, eqBands: [0,0,0,0,0], accent: "#7fc4ff", visible: true, pomodoroActive: true };
(async () => {
sandbox.wp.setSettings(Object.assign({}, base, { noiseActive: true, noiseVolume: 0.4 }));
const audiosBefore = FakeAudio.all.length;
const nEls = FakeAudio.all.slice(-2);
if (nEls.length !== 2 || !nEls.every(e => /ruido-branco\.opus$/.test(e.src))) throw new Error("Esperava 2 elementos de ruido com ruido-branco.opus");
if (nEls[0].paused) throw new Error("Ruido deveria tocar com noiseActive=true");
st = JSON.parse(doc.title);
if (st.playing) throw new Error("Ruido nao pode retomar a musica");
// perto do fim do arquivo, o segundo elemento assume (crossfade sem corte)
nEls[0].duration = 290; nEls[0].currentTime = 287;
await new Promise(r => setTimeout(r, 320));
if (nEls[1].paused || nEls[1].currentTime !== 0) throw new Error("Esperava o segundo elemento de ruido iniciando do zero na emenda");
sandbox.wp.setSettings(Object.assign({}, base, { noiseActive: false, noiseVolume: 0.4 }));
await new Promise(r => setTimeout(r, 1400));
if (!nEls.every(e => e.paused)) throw new Error("Ruido deveria parar apos noiseActive=false");
sandbox.wp.setSettings(Object.assign({}, base, { noiseActive: true, noiseVolume: 0.4 }));
if (FakeAudio.all.length !== audiosBefore) throw new Error("Nao deve recriar elementos de ruido ao religar");
// tipos de som de foco: grave troca o arquivo; tique-taque para os arquivos e sintetiza cliques
sandbox.wp.setSettings(Object.assign({}, base, { noiseActive: true, noiseVolume: 0.4, noiseType: "grave" }));
if (!nEls.every(e => /ruido-grave\.opus$/.test(e.src))) throw new Error("Esperava ruido-grave.opus no tipo grave");
if (nEls[0].paused) throw new Error("Ruido grave deveria estar tocando");
const oscT = globalThis._lastAudioCtx.oscCount;
sandbox.wp.setSettings(Object.assign({}, base, { noiseActive: true, noiseVolume: 0.4, noiseType: "tique-rapido" }));
await new Promise(r => setTimeout(r, 1200));
if (globalThis._lastAudioCtx.oscCount - oscT < 3) throw new Error("Esperava cliques sintetizados no tique-rapido");
if (!nEls.every(e => e.paused)) throw new Error("Arquivos de ruido devem ficar pausados no tique-taque");
sandbox.wp.setSettings(Object.assign({}, base, { noiseActive: true, noiseVolume: 0.4, noiseType: "invalido" }));
if (!nEls.every(e => /ruido-branco\.opus$/.test(e.src))) throw new Error("Tipo invalido deve cair em ruido-branco");
// alarme repetido 3x e cancelamento
const oscA = globalThis._lastAudioCtx.oscCount;
sandbox.wp.command("pomoSound", { kind: "end_break", style: "digital", volume: 0.5, repeat: 3 });
const perFire = globalThis._lastAudioCtx.oscCount - oscA;
if (perFire !== 2) throw new Error("Esperava 2 osciladores por toque digital de fim de pausa, veio " + perFire);
await new Promise(r => setTimeout(r, 1900));
if (globalThis._lastAudioCtx.oscCount - oscA !== perFire * 2) throw new Error("Esperava o segundo toque apos ~1,7 s");
sandbox.wp.command("pomoSoundCancel");
await new Promise(r => setTimeout(r, 1800));
if (globalThis._lastAudioCtx.oscCount - oscA !== perFire * 2) throw new Error("Cancelar deve impedir o terceiro toque");
for (const st2 of ["madeira", "passaro"]) {
  const o0 = globalThis._lastAudioCtx.oscCount;
  sandbox.wp.command("pomoSound", { kind: "end_focus", style: st2, volume: 0.5 });
  if (globalThis._lastAudioCtx.oscCount - o0 !== 3) throw new Error("Esperava 3 notas no timbre " + st2);
}
sandbox.wp.setSettings(Object.assign({}, base, { noiseActive: false, noiseVolume: 0.4 }));
await new Promise(r => setTimeout(r, 4200));
console.log("OK");
process.exit(0);
})().catch(e => { console.error(e && e.stack || e); process.exit(1); });
"""
        res = subprocess.run(["node", "-e", harness, str(audio_js)], capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
        self.assertEqual(res.stdout.strip(), "OK")


if __name__ == "__main__":
    unittest.main(verbosity=2)
