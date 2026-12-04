#!/usr/bin/env python3
"""
Dados discretos do sistema e clima para a área de trabalho.

Subcomandos (imprimem JSON de uma linha):
  stats                     CPU, GPU, RAM, Swap/ZRAM, disco, rede (nome, banda, sinal, IP, tráfego), uptime e bateria
  clima <cidade> [--forcar] temperatura e condição atual via Open-Meteo (cache de 30 min)
  abrir-monitor             abre o Monitor do Sistema do KDE (plasma-systemmonitor)
"""
import argparse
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
WEATHER_TTL = 1800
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


def wmo_desc(code):
    try:
        c = int(code)
    except (TypeError, ValueError):
        return "Variável"
    return WMO_PT.get(c, "Variável")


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
    if not force and cached and (now - cached.get("ts", 0)) < WEATHER_TTL:
        return {
            "ok": True,
            "temp": cached["temp"],
            "desc": cached["desc"],
            "cidade": cached.get("cidade", city),
            "ts": cached["ts"],
            "cache": True,
        }
    try:
        geo_url = "https://geocoding-api.open-meteo.com/v1/search?" + urllib.parse.urlencode(
            {"name": city, "count": 1, "language": "pt", "format": "json"}
        )
        geo = fetch_fn(geo_url)
        results = geo.get("results") or []
        if not results:
            return {"ok": False, "erro": "Cidade não encontrada"}
        place = results[0]
        fc_url = "https://api.open-meteo.com/v1/forecast?" + urllib.parse.urlencode(
            {
                "latitude": place["latitude"],
                "longitude": place["longitude"],
                "current": "temperature_2m,weather_code",
                "timezone": "auto",
            }
        )
        fc = fetch_fn(fc_url)
        cur = fc.get("current") or {}
        if "temperature_2m" not in cur:
            return {"ok": False, "erro": "Sem dados de temperatura"}
        temp = round(float(cur["temperature_2m"]))
        desc = wmo_desc(cur.get("weather_code"))
        resolved = place.get("name") or city
        entry = {"temp": temp, "desc": desc, "cidade": resolved, "ts": round(now)}
        cache[key] = entry
        _write_atomic(cache_path, cache)
        return {"ok": True, **entry}
    except (urllib.error.URLError, TimeoutError, OSError, ValueError):
        if cached:
            return {
                "ok": True,
                "temp": cached["temp"],
                "desc": cached["desc"],
                "cidade": cached.get("cidade", city),
                "ts": cached["ts"],
                "stale": True,
            }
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
