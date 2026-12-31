#!/usr/bin/env python3
"""Compare only complete, strictly matched reports; software/headless are diagnostics."""
import argparse, csv, json, math, re, statistics
from pathlib import Path

LEGACY = ["street", "market", "tavern", "vegetation-edge", "night-city", "merchant"]
GRAPH = ["street", "market", "tavern", "merchant"]
DIRECT_CPU = LEGACY + ["street-third","market-rain","tavern-night","market-night-rain","gate-first","gate-third","church-exterior","church-hall","rathaus-exterior","rathaus-hall","manor-exterior","manor-hall","forge-exterior","forge-interior","cottage"]

def require(ok, message):
    if not ok:
        raise ValueError(message)

def finite(x):
    return isinstance(x, (int,float)) and not isinstance(x,bool) and math.isfinite(x)

def rss_bytes(path):
    match = re.search(r"Maximum resident set size \(kbytes\):\s*(\d+)", path.read_text())
    require(match is not None, f"missing actual time -v RSS: {path}")
    return int(match.group(1))*1024

def load_report(path, expected=None, count=None, quality=2):
    s=json.loads((path/"summary.json").read_text())
    r=json.loads((path/"frames.json").read_text())
    with (path/"frames.csv").open() as f:
        c=list(csv.DictReader(f))
    m=s["metadata"]; rows=s["scenarios"]; raw=r["samples"]
    require("BENCH_COMPLETE true" in (path/"run.log").read_text(), f"{path}: no successful completion marker")
    require(m["startup_quality"]==m["quality"]==quality, f"{path}: startup quality mismatch")
    require(m["frames_per_view"]==(240 if m["mode"].startswith("headless") else 4),f"{path}: unexpected sample target")
    require(isinstance(rows,list) and rows, f"{path}: no scenarios")
    names=[x["name"] for x in rows]
    require(names==m["scenario_names"] and len(set(names))==len(names),f"{path}: wrong scenario order/duplicates")
    if expected is not None:require(names==expected,f"{path}: expected {expected}, got {names}")
    if count is not None:require(len(names)==count,f"{path}: wrong scenario count")
    for x in rows:
        require(x["valid_view"] and x["zone_matches"] and x["placement_matches"] and x["weather_matches"] and x["perspective_matches"],f"{path}/{x['name']}: failed placement/zone/weather/perspective oracle")
        require(x["expected_zone"]==x["actual_zone"] and bool(x["expected_zone"]),f"{path}/{x['name']}: missing zone oracle")
        require(x["samples"]==m["frames_per_view"],f"{path}/{x['name']}: incomplete samples")
        require(finite(x["wall_p95_ms"]) and x["wall_p95_ms"]>0,f"{path}/{x['name']}: invalid timing")
    expected_rows=sum(x["samples"] for x in rows)
    require(len(raw)==len(c)==expected_rows and all(x["finite_camera_and_player"] for x in raw),f"{path}: raw files incomplete/invalid")
    for x in rows:
        group=[f for f in raw if f["scenario"]==x["name"]]
        require(len(group)==x["samples"] and [f["frame"] for f in group]==list(range(x["samples"])),f"{path}/{x['name']}: raw index mismatch")
    route=s["route"]
    if "skipped" not in route:
        require(route["route_matches"] and route["invalid_camera_frames"]==0 and route["manual_outside_physics_frames"]==0, f"{path}: movement route failed")
    if not m["mode"].startswith("headless"):
        require(all(x["screenshot_saved"] is True for x in rows),f"{path}: missing real screenshots")
    if m["mode"].startswith("headless"):
        require(all(x["mean_fps"] is None and x["render_gpu_ms"] is None for x in rows),f"{path}: impossible headless FPS/GPU")
    return {"meta":m,"rows":rows,"rss_B":rss_bytes(path/"rss.txt"),"path":str(path)}

def matched(a,b, *, historical=False, occlusion_ab=False):
    m,n=a["meta"],b["meta"]
    keys=["godot","mode","renderer","gpu","cpu_name","viewport","quality","startup_quality","frames_per_view","warmup_frames","scenario_names","display_policy","native_game_physics","fps_limit_effective","vsync_effective","fullscreen_actual"]
    if not occlusion_ab:keys+=["occlusion"]
    if not historical:keys+=["graphics_profile","graphics_controls","room_streaming_requested","room_streaming_active","cinematic","effective_msaa_3d","memory_policy","requested_memory_policy"]
    for key in keys:require(m.get(key)==n.get(key),f"{a['path']} vs {b['path']}: {key} mismatch")
    pairs=list(zip(a["rows"],b["rows"]))
    require(len(pairs)==len(a["rows"])==len(b["rows"]), "scene counts mismatch")
    diffs=[]
    for x,y in pairs:
        for key in ["name","samples","perspective","actual_hour","actual_weather","actual_zone","expected_zone","eye_requested","target_requested"]:
            require(x.get(key)==y.get(key),f"{a['path']} vs {b['path']} /{x['name']}: {key} mismatch")
        diffs.append({"name":x["name"],"baseline_wall_p95_ms":x["wall_p95_ms"],"candidate_wall_p95_ms":y["wall_p95_ms"],"candidate_minus_baseline_wall_p95_pct":100*(y["wall_p95_ms"]-x["wall_p95_ms"])/x["wall_p95_ms"],"baseline_allocator_B":x["engine_static_memory_B"],"candidate_allocator_B":y["engine_static_memory_B"]})
    return {"baseline":a["path"],"candidate":b["path"],"baseline_peak_process_rss_B":a["rss_B"],"candidate_peak_process_rss_B":b["rss_B"],"candidate_minus_baseline_peak_rss_B":b["rss_B"]-a["rss_B"],"mode":m["mode"],"renderer":m.get("renderer"),"hardware_fps_comparison":False,"scenes":diffs}

def historical(root, mode):
    expected=LEGACY if mode=="cpu" else GRAPH
    a=load_report(root/f"baseline-{mode}",expected)
    b=load_report(root/f"candidate-{mode}",expected)
    require(a["meta"]["historical_adapter"],"legacy adapter missing")
    require(not b["meta"]["historical_adapter"],"candidate is not current API")
    require(b["meta"]["memory_policy"]=="normal","candidate memory is not normal")
    result={"scope":"Historical 91fcc38 before landmarks; shared existing sites. Software/headless diagnostics only.","matched":[matched(a,b,historical=True)]}
    if mode=="graph":
        e=load_report(root/"candidate-graph-occlusion",expected)
        require(not b["meta"]["occlusion"] and e["meta"]["occlusion"],"occlusion toggle not active")
        result["candidate_occlusion"]=matched(b,e,occlusion_ab=True)
    return result

def direct(root, mode, quality):
    reports={}
    for policy in ("normal","economy"):
        for mode, reps, expected, count in ((mode,3,DIRECT_CPU,21),) if mode=="cpu" else ((mode,1,GRAPH,None),):
            pairs=[]
            for run in range(1,reps+1):
                a=load_report(root/f"stage40-{policy}-{mode}-{run}",expected,count,quality)
                b=load_report(root/f"candidate-{policy}-{mode}-{run}",expected,count,quality)
                for data in (a,b):
                    require(data["meta"]["memory_policy"]==policy, f"{data['path']}: effective memory mismatch")
                    require(data["meta"]["civic_layout_available"] and not data["meta"]["historical_adapter"],f"{data['path']}: current layout/adapter mismatch")
                pairs.append(matched(a,b))
            median={"candidate_minus_baseline_peak_rss_B":statistics.median(p["candidate_minus_baseline_peak_rss_B"] for p in pairs),"scenes":[]}
            for i, scene in enumerate(pairs[0]["scenes"]):
                for pair in pairs:require(pair["scenes"][i]["name"]==scene["name"],"repeat scene mismatch")
                median["scenes"].append({"name":scene["name"],"median_candidate_minus_baseline_wall_p95_pct":statistics.median(p["scenes"][i]["candidate_minus_baseline_wall_p95_pct"] for p in pairs)})
            reports[f"{policy}-{mode}"]={"pairs":pairs,"median_diagnostic_deltas":median}
    return {"scope":"Pinned 4f41a8a stage40 versus candidate; same benchmark, independent sequential processes, Normal/Normal and Economy/Economy. Headless/llvmpipe graphical diagnostics only, not hardware FPS.","matched":reports}

def main():
    parser=argparse.ArgumentParser()
    modes=parser.add_mutually_exclusive_group(required=True)
    for name in ("historical-cpu","historical-graph","direct-cpu","direct-graph"):
        modes.add_argument("--"+name, dest="mode", action="store_const", const=name)
    parser.add_argument("--quality", type=int, default=2, choices=(0,1,2,3))
    parser.add_argument("root",type=Path)
    a=parser.parse_args()
    family,mode=a.mode.split("-")
    report=historical(a.root,mode) if family=="historical" else direct(a.root,mode,a.quality)
    (a.root/"comparison.json").write_text(json.dumps(report,indent=2,ensure_ascii=False)+"\n")
    print("MATCHED_REPORTS_OK",a.root/"comparison.json")

if __name__=="__main__":
    main()
