import json
import statistics

path = "dart_devtools_2026-12-23_20_00_02.560.json"

with open(path, "r", encoding="utf-8") as f:
    data = json.load(f)

perf = data.get("performance", {})
refresh_rate = perf.get("displayRefreshRate") or 60.0
budget_ms = 1000.0 / refresh_rate
frames = perf.get("flutterFrames") or perf.get("frames") or []

if not frames:
    print("Key 'flutterFrames' tidak ditemukan. Key tersedia:", list(perf.keys()))
else:
    def get_ms(frame, keys):
        for k in keys:
            val = frame.get(k)
            if isinstance(val, (int, float)):
                return val / 1000.0  # mikrodetik -> milidetik
            if isinstance(val, dict) and "duration" in val:
                return val["duration"] / 1000.0
        return None

    ui_times, raster_times, jank_frames = [], [], []
    for fr in frames:
        ui = get_ms(fr, ["build", "buildDuration", "ui", "uiDuration"])
        ra = get_ms(fr, ["raster", "rasterDuration", "gpu", "gpuDuration"])
        if ui is not None:
            ui_times.append(ui)
        if ra is not None:
            raster_times.append(ra)
        if (ui is not None and ui > budget_ms) or (ra is not None and ra > budget_ms):
            jank_frames.append((fr.get("number"), ui, ra))

    def summarize(arr):
        s = sorted(arr)
        p = lambda q: s[min(int(len(s) * q), len(s) - 1)]
        return (
            f"Avg: {statistics.mean(s):.2f} ms | "
            f"Median (P50): {statistics.median(s):.2f} ms | "
            f"P90: {p(0.90):.2f} ms | P95: {p(0.95):.2f} ms | "
            f"P99: {p(0.99):.2f} ms | Max: {max(s):.2f} ms"
        )

    total = len(frames)
    jank = len(jank_frames)
    print(f"Refresh Rate : {refresh_rate:.0f} Hz (Budget: {budget_ms:.2f} ms/frame)")
    print(f"Total Frames : {total}")
    print(f"Janky Frames : {jank} ({(jank / total * 100):.2f}%)")
    if ui_times:
        print(f"UI Thread    : {summarize(ui_times)}")
    if raster_times:
        print(f"Raster Thread: {summarize(raster_times)}")

    # Buat salinan ringan tanpa traceBinary agar bisa diunggah kembali ke chat
    perf_light = {k: v for k, v in perf.items() if k != "traceBinary"}
    with open("devtools_light.json", "w", encoding="utf-8") as out:
        json.dump({**data, "performance": perf_light}, out)
    print("\nFile ringan tersimpan ke: devtools_light.json")