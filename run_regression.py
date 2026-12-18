"""Regression runner for simulation (iverilog/vvp) and formal (SymbiYosys).

Runs clean verification plus all three bug-injection configs and checks that
every clean run passes while every injected bug is caught.
"""

import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def find_oss_cad_env() -> dict:
    """Return environment dict with iverilog, vvp, and sby reachable."""
    env = os.environ.copy()
    if all(shutil.which(cmd, path=env.get("PATH")) for cmd in ("iverilog", "vvp", "sby")):
        return env

    candidates = []
    if env.get("OSS_CAD_SUITE"):
        candidates.append(Path(env["OSS_CAD_SUITE"]))
    candidates.extend([
        ROOT.parent / "tools" / "oss-cad-suite",
        Path.home() / "oss-cad-suite",
    ])

    for base in candidates:
        bin_dir = base / "bin"
        lib_dir = base / "lib"
        if (bin_dir / "iverilog.exe").exists() or (bin_dir / "iverilog").exists():
            sep = os.pathsep
            extra_paths = [str(bin_dir)]
            if lib_dir.exists():
                extra_paths.append(str(lib_dir))
            env["YOSYSHQ_ROOT"] = str(base)
            env["PATH"] = sep.join(extra_paths) + sep + env.get("PATH", "")
            return env

    raise RuntimeError(
        "Could not find iverilog/vvp/sby in PATH. Add OSS CAD Suite to PATH or "
        "set OSS_CAD_SUITE to your installation directory."
    )


def tool_path(cmd: str, env: dict) -> str:
    resolved = shutil.which(cmd, path=env.get("PATH"))
    if not resolved:
        raise RuntimeError(f"Tool not found in PATH: {cmd}")
    return resolved


def run_sim(name: str, defines: list[str], expect_pass: bool, env: dict) -> tuple[str, bool, str]:
    build_dir = ROOT / "sim_build"
    build_dir.mkdir(exist_ok=True)
    safe_name = name.replace(":", "_")
    vvp_path = build_dir / f"{safe_name}.vvp"

    compile_cmd = [
        tool_path("iverilog", env),
        "-g2012",
        "-Wall",
        *[f"-D{d}" for d in defines],
        "-o",
        str(vvp_path),
        str(ROOT / "rtl" / "axi4lite_to_apb.sv"),
        str(ROOT / "rtl" / "apb_regfile_timer.sv"),
        str(ROOT / "tb" / "tb_axi4lite_apb.sv"),
    ]
    comp = subprocess.run(compile_cmd, cwd=ROOT, env=env, capture_output=True, text=True)
    if comp.returncode != 0:
        return name, False, f"compile failed:\n{comp.stderr}"

    sim = subprocess.run([tool_path("vvp", env), str(vvp_path)], cwd=ROOT, env=env, capture_output=True, text=True)
    passed = sim.returncode == 0 and "RESULT: PASS" in sim.stdout
    ok = (passed == expect_pass)
    detail = "PASS" if passed else "FAIL (caught)"
    return name, ok, detail


def run_formal(env: dict) -> list[tuple[str, bool, str]]:
    formal_dir = ROOT / "formal"
    work_dir = formal_dir / "bridge"
    if work_dir.exists():
        shutil.rmtree(work_dir)

    cmd = [tool_path("sby", env), "-f", "bridge.sby"]
    res = subprocess.run(cmd, cwd=formal_dir, env=env, capture_output=True, text=True)
    if res.returncode not in (0, 2):
        # sby returns 0 if all tasks pass, or non-zero when BMC bug tasks fail as intended;
        # inspect individual task status files rather than relying solely on aggregate code.
        pass

    expected = {
        "prove_clean": "PASS",
        "cover_clean": "PASS",
        "bug_penable": "FAIL",
        "bug_bvalid": "FAIL",
        "bug_pstrb": "FAIL",
    }

    results = []
    for task, exp_status in expected.items():
        status_file = formal_dir / f"bridge_{task}" / "status"
        if not status_file.exists():
            results.append((f"sby:{task}", False, "missing status file"))
            continue
        actual = status_file.read_text().strip().split()[0]
        ok = (actual == exp_status)
        extra = actual if exp_status == "PASS" else f"{actual} (counterexample dumped)"
        results.append((f"sby:{task}", ok, extra))

    return results


def main() -> int:
    env = find_oss_cad_env()

    sim_cases = [
        ("sim:clean", [], True),
        ("sim:bug_penable", ["BUG_PENABLE_EARLY"], False),
        ("sim:bug_bvalid", ["BUG_BVALID_DROP"], False),
        ("sim:bug_pstrb", ["BUG_READ_PSTRB_LEAK"], False),
    ]

    all_results = []
    for name, defs, exp in sim_cases:
        all_results.append(run_sim(name, defs, exp, env))

    all_results.extend(run_formal(env))

    print("\n--- Regression Summary ---")
    print(f"{'Check':<22} | {'Expected':<14} | {'Status'}")
    print("-" * 60)
    failures = 0
    for name, ok, detail in all_results:
        exp_label = "PASS" if ("clean" in name) else "CAUGHT FAIL"
        mark = "OK" if ok else "MISMATCH"
        if not ok:
            failures += 1
        print(f"{name:<22} | {exp_label:<14} | {detail} [{mark}]")

    print("-" * 60)
    if failures == 0:
        print("All 9 simulation and formal checks matched expectations.")
        return 0
    print(f"{failures} check(s) did not match expectations.")
    return 1


if __name__ == "__main__":
    sys.exit(main())
