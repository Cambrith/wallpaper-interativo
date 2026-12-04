#!/usr/bin/env python3
"""
Dados discretos do sistema e clima para a área de trabalho.

Subcomandos (imprimem JSON de uma linha):
  stats                     CPU, GPU, RAM, Swap/ZRAM, disco, rede (nome, banda, sinal, IP, tráfego), uptime e bateria
  clima <cidade> [--forcar] temperatura e condição atual via Open-Meteo (cache de 30 min)
  abrir-monitor             abre o Monitor do Sistema do KDE (plasma-systemmonitor)
"""
import argparse
import datetime
import json
import os
import re
import shutil
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

UA = "CambrithWallpaper/1.0 (papel de parede local)"
CACHE_DIR = Path.home() / ".cache" / "cambrith-wallpaper"
CPU_CACHE = CACHE_DIR / "cpu.json"
WEATHER_CACHE = CACHE_DIR / "clima.json"
WEATHER_TTL = 1200
NET_NAME_TTL = 10.0
NET_IGNORE_PREFIXES = ("lo", "virbr", "docker", "veth", "br-", "waydroid", "tun", "tap")

WMO_PT = {
    0: "Céu limpo",
    1: "Poucas nuvens",
    2: "Parcialmente nublado",
    3: "Nublado",
    45: "Neblina",
    48: "Neblina",
    51: "Chuvisco",
    53: "Chuvisco",
    55: "Chuvisco",
    56: "Chuvisco",
    57: "Chuvisco",
    61: "Chuva",
    63: "Chuva",
    65: "Chuva forte",
    66: "Chuva",
    67: "Chuva forte",
    71: "Neve",
    73: "Neve",
    75: "Neve",
    77: "Neve",
    80: "Chuva",
    81: "Chuva",
    82: "Chuva forte",
    85: "Neve",
    86: "Neve",
    95: "Tempestade",
    96: "Tempestade",
    99: "Tempestade",
}


PT_DAYS = ("Seg", "Ter", "Qua", "Qui", "Sex", "Sáb", "Dom")
RAIN_CODES = {51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82, 95, 96, 99}


def wmo_desc(code):
    try:
        c = int(code)
    except (TypeError, ValueError):
        return "Variável"
    return WMO_PT.get(c, "Variável")


def wmo_icon(code, is_day=1):
    try:
        c = int(code)
    except (TypeError, ValueError):
        c = -1
    day = bool(is_day)
    if c == 0:
        return "weather-clear-symbolic" if day else "weather-clear-night-symbolic"
    if c == 1:
        return "weather-few-clouds-symbolic" if day else "weather-few-clouds-night-symbolic"
    if c == 2:
        return "weather-clouds-symbolic" if day else "weather-clouds-night-symbolic"
    if c == 3:
        return "weather-overcast-symbolic"
    if c in (45, 48):
        return "weather-fog-symbolic"
    if c in (51, 53, 55, 56, 57, 61, 80):
        return "weather-showers-scattered-symbolic"
    if c in (63, 65, 66, 67, 81, 82):
        return "weather-showers-symbolic"
    if c in (71, 73, 75, 77, 85, 86):
        return "weather-snow-symbolic"
    if c in (95, 96, 99):
        return "weather-storm-symbolic"
    return "weather-few-clouds-symbolic" if day else "weather-few-clouds-night-symbolic"


def _uv_label(uv):
    if uv < 3:
        return "Baixo"
    if uv < 6:
        return "Moderado"
    if uv < 8:
        return "Alto"
    if uv < 11:
        return "Muito alto"
    return "Extremo"


def _fmt_mm(val):
    v = max(0.0, float(val or 0.0))
    if v < 0.05:
        return "0 mm"
    if v < 10:
        return f"{v:.1f}".replace(".", ",") + " mm"
    return f"{round(v)} mm"


def _summarize_rain(cur, hourly, cur_time):
    try:
        cur_code = int(cur.get("weather_code"))
    except (TypeError, ValueError):
        cur_code = -1
    cur_precip = float(cur.get("precipitation") or 0.0)
    raining_now = cur_code in RAIN_CODES or cur_precip > 0.1

    times = hourly.get("time") or []
    probs = hourly.get("precipitation_probability") or []
    precips = hourly.get("precipitation") or []
    codes = hourly.get("weather_code") or []

    prefix = str(cur_time or "")[:13]
    start = 0
    if prefix and times:
        for i, t in enumerate(times):
            if str(t)[:13] >= prefix:
                start = i
                break

    end = min(len(times), len(probs), start + 13)
    max_prob = 0
    max_hh = ""
    first_rain = None
    next12_mm = 0.0
    for i in range(start, end):
        p = int(round(float(probs[i] or 0)))
        if i < len(precips) and precips[i] is not None:
            next12_mm += max(0.0, float(precips[i]))
        c = -1
        if i < len(codes):
            try:
                c = int(codes[i])
            except (TypeError, ValueError):
                c = -1
        hh = str(times[i])[11:13]
        if p >= max_prob:
            max_prob = p
            max_hh = hh
        if first_rain is None and (p >= 50 or c in RAIN_CODES):
            first_rain = (i, hh, p)

    if raining_now:
        if cur_code in (95, 96, 99):
            short = "Tempestade"
        elif cur_code in (65, 67, 82) or cur_precip >= 2.5:
            short = "Chuva forte"
        else:
            short = "Chovendo"
        if cur_precip >= 0.1 and max_prob > 0:
            detail = f"{_fmt_mm(cur_precip)}/h no momento · até {max_prob}% nas próximas horas"
        elif cur_precip >= 0.1:
            detail = f"{_fmt_mm(cur_precip)}/h no momento"
        elif max_prob > 0:
            detail = f"Precipitação ativa · chance de até {max_prob}% nas próximas horas"
        else:
            detail = "Precipitação ativa no momento"
        return True, True, short, detail, start

    if first_rain is not None:
        idx, hh, prob = first_rain
        show_prob = max(prob, max_prob if idx == start else prob)
        short = (
            f"Chuva prevista ({show_prob}%)"
            if idx == start
            else f"Chuva às {hh}h ({show_prob}%)"
        )
        mm_part = f" · ~{_fmt_mm(next12_mm)}" if next12_mm >= 0.1 else ""
        detail = (
            f"Chance de {max_prob}% nas próximas 12h · pico às {max_hh}h{mm_part}"
            if max_hh
            else f"Chance de {max_prob}% nas próximas 12h{mm_part}"
        )
        return False, True, short, detail, start

    if max_prob >= 30:
        short = f"Chance de chuva ({max_prob}%)"
        detail = (
            f"Possibilidade leve a moderada ({max_prob}%) por volta das {max_hh}h"
            if max_hh
            else f"Possibilidade leve a moderada ({max_prob}%)"
        )
        return False, False, short, detail, start

    short = "Sem previsão de chuva"
    detail = (
        f"Tempo firme nas próximas 12h (chance máx. {max_prob}%)"
        if end > start
        else "Sem previsão de chuva no momento"
    )
    return False, False, short, detail, start


def _write_atomic(path, obj):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(obj, ensure_ascii=False))
    os.replace(tmp, path)


def _read_prev_sample(cache_path=CPU_CACHE):
    try:
        return json.loads(cache_path.read_text())
    except (OSError, ValueError):
        return {}


def _read_net_totals():
    rx_sum, tx_sum = 0, 0
    try:
        lines = Path("/proc/net/dev").read_text().splitlines()[2:]
    except OSError:
        return 0, 0
    for line in lines:
        if ":" not in line:
            continue
        iface, rest = line.split(":", 1)
        iface = iface.strip()
        if any(iface == p or iface.startswith(p) for p in NET_IGNORE_PREFIXES):
            continue
        cols = rest.split()
        if len(cols) >= 9:
            try:
                rx_sum += int(cols[0])
                tx_sum += int(cols[8])
            except ValueError:
                continue
    return rx_sum, tx_sum


def _read_wifi_details():
    try:
        r = subprocess.run(
            ["nmcli", "-t", "-f", "IN-USE,SIGNAL,FREQ", "device", "wifi", "list", "--rescan", "no"],
            capture_output=True,
            text=True,
            timeout=2,
        )
        if r.returncode != 0:
            return None, ""
    except (OSError, subprocess.SubprocessError):
        return None, ""
    for line in r.stdout.splitlines():
        if not line.startswith("*:"):
            continue
        parts = line.split(":")
        if len(parts) < 3:
            continue
        try:
            sig = max(0, min(100, int(parts[1])))
        except ValueError:
            sig = None
        m = re.search(r"(\d+)", parts[2])
        freq = int(m.group(1)) if m else 0
        if freq >= 5900:
            band = "6 GHz"
        elif freq >= 4900:
            band = "5 GHz"
        elif freq > 0:
            band = "2,4 GHz"
        else:
            band = ""
        return sig, band
    return None, ""


def _read_dev_ip(dev):
    if not dev:
        return ""
    try:
        r = subprocess.run(
            ["ip", "-4", "-br", "addr", "show", "dev", dev],
            capture_output=True,
            text=True,
            timeout=1.5,
        )
        if r.returncode != 0:
            return ""
    except (OSError, subprocess.SubprocessError):
        return ""
    m = re.search(r"\b(\d{1,3}(?:\.\d{1,3}){3})/\d+", r.stdout)
    return m.group(1) if m else ""


def _query_active_net():
    try:
        r = subprocess.run(
            ["nmcli", "-t", "-f", "NAME,TYPE,DEVICE", "connection", "show", "--active"],
            capture_output=True,
            text=True,
            timeout=2,
        )
        if r.returncode != 0:
            return "", "", "", None, ""
    except (OSError, subprocess.SubprocessError):
        return "", "", "", None, ""

    chosen = None
    for line in r.stdout.splitlines():
        if line.count(":") < 2:
            continue
        name, ctype, dev = line.rsplit(":", 2)
        if ctype in ("loopback", "bridge", "tun", "tap", "dummy"):
            continue
        if any(dev == p or dev.startswith(p) for p in NET_IGNORE_PREFIXES):
            continue
        if ctype == "802-11-wireless":
            chosen = (name, "wifi", dev)
            break
        if ctype == "802-3-ethernet" and chosen is None:
            chosen = (name, "ethernet", dev)
        elif chosen is None:
            chosen = (name, "wifi", dev)

    if not chosen:
        return "", "", "", None, ""

    name, ntype, dev = chosen
    if ntype == "wifi":
        sig, band = _read_wifi_details()
    else:
        sig, band = None, "Cabo"
    ip_addr = _read_dev_ip(dev)
    return name, ntype, band, sig, ip_addr


def _read_gpu_hw():
    drm = Path("/sys/class/drm")
    if not drm.exists():
        return None, None
    for rc6_path in sorted(drm.glob("card*/gt/gt0/rc6_residency_ms")):
        try:
            rc6_ms = int(rc6_path.read_text().strip())
        except (OSError, ValueError):
            continue
        card_dir = rc6_path.parent.parent.parent
        mhz = None
        for fp in (rc6_path.parent / "rps_act_freq_mhz", card_dir / "gt_act_freq_mhz"):
            if fp.exists():
                try:
                    mhz = int(fp.read_text().strip())
                    break
                except (OSError, ValueError):
                    continue
        return rc6_ms, mhz
    return None, None


def read_cpu_gpu_and_net(cache_path=CPU_CACHE):
    line = Path("/proc/stat").read_text().splitlines()[0]
    parts = [int(x) for x in line.split()[1:]]
    total = sum(parts)
    idle = parts[3] + (parts[4] if len(parts) > 4 else 0)
    rx_now, tx_now = _read_net_totals()
    rc6_now, gpu_mhz = _read_gpu_hw()
    now = time.monotonic()

    prev = _read_prev_sample(cache_path)

    if "net_ts" in prev and 0.0 <= (now - float(prev["net_ts"])) < NET_NAME_TTL:
        net_name = prev.get("net_name", "")
        net_type = prev.get("net_type", "")
        net_band = prev.get("net_band", "")
        net_signal = prev.get("net_signal", None)
        net_ip = prev.get("net_ip", "")
        net_ts = float(prev["net_ts"])
    else:
        net_name, net_type, net_band, net_signal, net_ip = _query_active_net()
        net_ts = now

    sample = {
        "total": total,
        "idle": idle,
        "rx": rx_now,
        "tx": tx_now,
        "ts": now,
        "net_name": net_name,
        "net_type": net_type,
        "net_band": net_band,
        "net_signal": net_signal,
        "net_ip": net_ip,
        "net_ts": net_ts,
    }
    if rc6_now is not None:
        sample["gpu_rc6"] = rc6_now
    _write_atomic(cache_path, sample)

    cpu = 0
    if "total" in prev and "idle" in prev:
        dt = total - prev["total"]
        di = idle - prev["idle"]
        if dt > 0:
            cpu = max(0, min(100, round((dt - di) * 100 / dt)))

    rx_bps, tx_bps = 0, 0
    gpu_pct = 0 if rc6_now is not None else None
    if "ts" in prev:
        elapsed = now - float(prev["ts"])
        if 0.2 <= elapsed <= 60.0:
            if "rx" in prev and "tx" in prev:
                rx_bps = max(0, round((rx_now - prev["rx"]) / elapsed))
                tx_bps = max(0, round((tx_now - prev["tx"]) / elapsed))
            if rc6_now is not None and "gpu_rc6" in prev:
                d_rc6 = max(0, rc6_now - int(prev["gpu_rc6"]))
                gpu_pct = max(0, min(100, round(100.0 * (1.0 - d_rc6 / (elapsed * 1000.0)))))

    return cpu, gpu_pct, gpu_mhz, rx_bps, tx_bps, net_name, net_type, net_band, net_signal, net_ip


def read_cpu_ghz():
    freqs = []
    for p in Path("/sys/devices/system/cpu").glob("cpu[0-9]*/cpufreq/scaling_cur_freq"):
        try:
            freqs.append(int(p.read_text().strip()))
        except (OSError, ValueError):
            continue
    if not freqs:
        return None
    return round(sum(freqs) / len(freqs) / 1_000_000.0, 1)


def read_mem_and_swap():
    info = {}
    for line in Path("/proc/meminfo").read_text().splitlines():
        if ":" not in line:
            continue
        k, v = line.split(":", 1)
        nums = v.strip().split()
        if nums and nums[0].isdigit():
            info[k] = int(nums[0])

    gib = 1024.0 * 1024.0
    total_kb = info.get("MemTotal", 0)
    avail_kb = info.get("MemAvailable", info.get("MemFree", 0))
    if total_kb > 0:
        used_kb = max(0, total_kb - avail_kb)
        ram_pct = max(0, min(100, round(used_kb * 100 / total_kb)))
        ram_used_gb = round(used_kb / gib, 1)
        ram_total_gb = round(total_kb / gib, 1)
    else:
        ram_pct, ram_used_gb, ram_total_gb = 0, 0.0, 0.0

    swap_total_kb = info.get("SwapTotal", 0)
    swap_free_kb = info.get("SwapFree", 0)
    if swap_total_kb > 0:
        swap_used_kb = max(0, swap_total_kb - swap_free_kb)
        swap_pct = max(0, min(100, round(swap_used_kb * 100 / swap_total_kb)))
        swap_used_gb = round(swap_used_kb / gib, 1)
        swap_total_gb = round(swap_total_kb / gib, 1)
    else:
        swap_pct, swap_used_gb, swap_total_gb = 0, 0.0, 0.0

    swap_zram = False
    try:
        swap_zram = "zram" in Path("/proc/swaps").read_text().lower()
    except OSError:
        pass

    return ram_pct, ram_used_gb, ram_total_gb, swap_pct, swap_used_gb, swap_total_gb, swap_zram


def read_temps():
    cpu_temp = None
    disk_temp = None
    hwmon_root = Path("/sys/class/hwmon")
    if hwmon_root.exists():
        for hm in sorted(hwmon_root.glob("hwmon*")):
            try:
                name = (hm / "name").read_text().strip()
            except OSError:
                continue
            if name == "coretemp" and cpu_temp is None:
                fallback = None
                for tf in sorted(hm.glob("temp*_input")):
                    try:
                        val = round(int(tf.read_text().strip()) / 1000.0)
                        lbl_path = tf.with_name(tf.name.replace("_input", "_label"))
                        lbl = lbl_path.read_text().strip() if lbl_path.exists() else ""
                        if "Package" in lbl:
                            cpu_temp = val
                            break
                        if fallback is None:
                            fallback = val
                    except (OSError, ValueError):
                        continue
                if cpu_temp is None:
                    cpu_temp = fallback
            elif name == "nvme" and disk_temp is None:
                fallback = None
                for tf in sorted(hm.glob("temp*_input")):
                    try:
                        val = round(int(tf.read_text().strip()) / 1000.0)
                        lbl_path = tf.with_name(tf.name.replace("_input", "_label"))
                        lbl = lbl_path.read_text().strip() if lbl_path.exists() else ""
                        if lbl == "Composite":
                            disk_temp = val
                            break
                        if fallback is None:
                            fallback = val
                    except (OSError, ValueError):
                        continue
                if disk_temp is None:
                    disk_temp = fallback

    if cpu_temp is None:
        tz_root = Path("/sys/class/thermal")
        if tz_root.exists():
            for tz in sorted(tz_root.glob("thermal_zone*")):
                try:
                    if (tz / "type").read_text().strip() == "x86_pkg_temp":
                        cpu_temp = round(int((tz / "temp").read_text().strip()) / 1000.0)
                        break
                except (OSError, ValueError):
                    continue
    return cpu_temp, disk_temp


def read_disk():
    try:
        du = shutil.disk_usage("/")
        pct = max(0, min(100, round(du.used * 100 / du.total))) if du.total > 0 else 0
        free_gb = round(du.free / 1_000_000_000)
        return pct, free_gb
    except OSError:
        return 0, 0


def read_battery():
    ps = Path("/sys/class/power_supply")
    if not ps.exists():
        return None, ""
    for bat in sorted(ps.glob("BAT*")):
        try:
            cap = int((bat / "capacity").read_text().strip())
            status = (bat / "status").read_text().strip() if (bat / "status").exists() else ""
            return max(0, min(100, cap)), status
        except (OSError, ValueError):
            continue
    return None, ""


def read_uptime_sec():
    try:
        return max(0, int(float(Path("/proc/uptime").read_text().split()[0])))
    except (OSError, ValueError, IndexError):
        return 0


def cmd_stats():
    cpu, gpu_pct, gpu_mhz, rx_bps, tx_bps, net_name, net_type, net_band, net_signal, net_ip = read_cpu_gpu_and_net()
    ram_pct, ram_used_gb, ram_total_gb, swap_pct, swap_used_gb, swap_total_gb, swap_zram = read_mem_and_swap()
    cpu_temp, disk_temp = read_temps()
    disk_pct, disk_free_gb = read_disk()
    bat, bat_status = read_battery()
    return {
        "ok": True,
        "cpu": cpu,
        "cpu_ghz": read_cpu_ghz(),
        "cpu_temp": cpu_temp,
        "gpu": gpu_pct,
        "gpu_mhz": gpu_mhz,
        "ram": ram_pct,
        "ram_used_gb": ram_used_gb,
        "ram_total_gb": ram_total_gb,
        "swap": swap_pct,
        "swap_used_gb": swap_used_gb,
        "swap_total_gb": swap_total_gb,
        "swap_zram": swap_zram,
        "disk": disk_pct,
        "disk_free_gb": disk_free_gb,
        "disk_temp": disk_temp,
        "net_rx_bps": rx_bps,
        "net_tx_bps": tx_bps,
        "net_name": net_name,
        "net_type": net_type,
        "net_band": net_band,
        "net_signal": net_signal,
        "net_ip": net_ip,
        "uptime_sec": read_uptime_sec(),
        "bat": bat,
        "bat_status": bat_status,
    }


def _http_json(url, timeout=12):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read())


def cmd_clima(cidade, force=False, cache_path=WEATHER_CACHE, fetch_fn=_http_json):
    city = " ".join(str(cidade or "").split())
    if not city:
        return {"ok": False, "erro": "Informe o nome da cidade"}
    key = city.casefold()
    now = time.time()
    try:
        cache = json.loads(cache_path.read_text())
    except (OSError, ValueError):
        cache = {}
    cached = cache.get(key)
    if not force and cached and cached.get("v") == 3 and (now - cached.get("ts", 0)) < WEATHER_TTL:
        return {"ok": True, **cached, "cache": True}
    try:
        def _geo_search(q):
            url = "https://geocoding-api.open-meteo.com/v1/search?" + urllib.parse.urlencode(
                {"name": q, "count": 5, "language": "pt", "format": "json"}
            )
            return (fetch_fn(url) or {}).get("results") or []

        results = _geo_search(city)
        if not results and "," in city:
            results = _geo_search(city.split(",")[0].strip())
        if not results:
            return {"ok": False, "erro": "Cidade não encontrada"}

        place = next((r for r in results if r.get("country_code") == "BR"), results[0])
        fc_url = "https://api.open-meteo.com/v1/forecast?" + urllib.parse.urlencode(
            {
                "latitude": place["latitude"],
                "longitude": place["longitude"],
                "current": "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,weather_code,wind_speed_10m",
                "hourly": "temperature_2m,precipitation_probability,precipitation,weather_code,uv_index",
                "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,precipitation_sum,uv_index_max,sunrise,sunset",
                "forecast_days": 4,
                "timezone": "auto",
            }
        )
        fc = fetch_fn(fc_url) or {}
        cur = fc.get("current") or {}
        if "temperature_2m" not in cur:
            return {"ok": False, "erro": "Sem dados de temperatura"}

        hourly_raw = fc.get("hourly") or {}
        daily_raw = fc.get("daily") or {}

        temp = round(float(cur["temperature_2m"]))
        feels_like = round(float(cur.get("apparent_temperature", cur["temperature_2m"])))
        humidity = round(float(cur.get("relative_humidity_2m", 0)))
        wind_kmh = round(float(cur.get("wind_speed_10m", 0)))
        is_day = 1 if int(cur.get("is_day", 1) or 0) else 0
        code = cur.get("weather_code")
        desc = wmo_desc(code)
        icon = wmo_icon(code, is_day)

        rain_now, rain_likely, rain_short, rain_detail, start_idx = _summarize_rain(
            cur, hourly_raw, cur.get("time")
        )

        h_times = hourly_raw.get("time") or []
        h_temps = hourly_raw.get("temperature_2m") or []
        h_probs = hourly_raw.get("precipitation_probability") or []
        h_codes = hourly_raw.get("weather_code") or []
        h_uv = hourly_raw.get("uv_index") or []
        hourly_slots = []
        for idx in range(start_idx + 1, min(len(h_times), start_idx + 13), 2):
            t_str = str(h_times[idx])
            hh = t_str[11:13]
            try:
                slot_day = 1 if 6 <= int(hh) < 18 else 0
            except ValueError:
                slot_day = is_day
            hourly_slots.append(
                {
                    "hora": f"{hh}h",
                    "temp": round(float(h_temps[idx])) if idx < len(h_temps) and h_temps[idx] is not None else temp,
                    "prob": int(round(float(h_probs[idx] or 0))) if idx < len(h_probs) else 0,
                    "icon": wmo_icon(h_codes[idx] if idx < len(h_codes) else code, slot_day),
                }
            )
            if len(hourly_slots) >= 6:
                break

        d_times = daily_raw.get("time") or []
        d_codes = daily_raw.get("weather_code") or []
        d_max = daily_raw.get("temperature_2m_max") or []
        d_min = daily_raw.get("temperature_2m_min") or []
        d_probs = daily_raw.get("precipitation_probability_max") or []
        d_precip_sum = daily_raw.get("precipitation_sum") or []
        d_sunrise = daily_raw.get("sunrise") or []
        d_sunset = daily_raw.get("sunset") or []

        today_min = round(float(d_min[0])) if d_min and d_min[0] is not None else temp
        today_max = round(float(d_max[0])) if d_max and d_max[0] is not None else temp
        precip_today = _fmt_mm(d_precip_sum[0] if d_precip_sum else 0)

        uv_raw = float(h_uv[start_idx] or 0) if (is_day and start_idx < len(h_uv) and h_uv[start_idx] is not None) else 0.0
        uv_index = max(0, round(uv_raw))
        uv_text = f"{uv_index} · {_uv_label(uv_index)}"

        if is_day:
            sun_label = "Pôr do sol"
            raw_sun = str(d_sunset[0]) if d_sunset else ""
        else:
            sun_label = "Nascer do sol"
            raw_sun = str(d_sunrise[1]) if len(d_sunrise) > 1 else (str(d_sunrise[0]) if d_sunrise else "")
        sun_time = raw_sun[11:16] if len(raw_sun) >= 16 else "--"

        daily_slots = []
        for idx in range(1, min(len(d_times), 4)):
            try:
                day_obj = datetime.date.fromisoformat(str(d_times[idx])[:10])
                dia_nome = PT_DAYS[day_obj.weekday()]
            except ValueError:
                dia_nome = str(d_times[idx])[:10]
            d_code = d_codes[idx] if idx < len(d_codes) else code
            daily_slots.append(
                {
                    "dia": dia_nome,
                    "min": round(float(d_min[idx])) if idx < len(d_min) and d_min[idx] is not None else temp,
                    "max": round(float(d_max[idx])) if idx < len(d_max) and d_max[idx] is not None else temp,
                    "prob": int(round(float(d_probs[idx] or 0))) if idx < len(d_probs) else 0,
                    "icon": wmo_icon(d_code, 1),
                    "desc": wmo_desc(d_code),
                }
            )

        name = place.get("name") or city
        admin1 = place.get("admin1") or ""
        resolved = f"{name}, {admin1}" if admin1 and admin1.casefold() != name.casefold() else name

        entry = {
            "v": 3,
            "temp": temp,
            "feels_like": feels_like,
            "humidity": humidity,
            "wind_kmh": wind_kmh,
            "is_day": is_day,
            "desc": desc,
            "icon": icon,
            "raining_now": rain_now,
            "rain_likely": rain_likely,
            "rain_short": rain_short,
            "rain_detail": rain_detail,
            "today_min": today_min,
            "today_max": today_max,
            "precip_today": precip_today,
            "uv_index": uv_index,
            "uv_text": uv_text,
            "sun_label": sun_label,
            "sun_time": sun_time,
            "updated_at": datetime.datetime.now().strftime("%H:%M"),
            "hourly": hourly_slots,
            "daily": daily_slots,
            "cidade": resolved,
            "fonte": "Open-Meteo (ECMWF)",
            "ts": round(now),
        }
        cache[key] = entry
        _write_atomic(cache_path, cache)
        return {"ok": True, **entry}
    except (urllib.error.URLError, TimeoutError, OSError, ValueError):
        if cached and cached.get("v") == 3:
            return {"ok": True, **cached, "stale": True}
        return {"ok": False, "erro": "Sem conexão para atualizar o clima"}


def cmd_abrir_monitor():
    exe = shutil.which("plasma-systemmonitor") or "/usr/bin/plasma-systemmonitor"
    subprocess.Popen(
        [exe],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    return {"ok": True}


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("stats")
    sub.add_parser("abrir-monitor")
    cl = sub.add_parser("clima")
    cl.add_argument("cidade", nargs="?", default="")
    cl.add_argument("--forcar", action="store_true")
    a = ap.parse_args()
    try:
        if a.cmd == "stats":
            res = cmd_stats()
        elif a.cmd == "abrir-monitor":
            res = cmd_abrir_monitor()
        else:
            res = cmd_clima(a.cidade, a.forcar)
    except Exception as e:  # noqa: BLE001
        res = {"ok": False, "erro": str(e)[:180]}
    print(json.dumps(res, ensure_ascii=False))


if __name__ == "__main__":
    main()
