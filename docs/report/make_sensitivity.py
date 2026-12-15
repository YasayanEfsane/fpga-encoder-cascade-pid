"""Parameter-sensitivity figure and table for the report.

Reads the logs that sim/run_sensitivity.ps1 writes (sim/sens/<case>.csv, the
per-sample log, and sim/sens/<case>.txt, the testbench's notes), prints one
summary row per case and draws fig_sensitivity.png in the style of
make_figures.py (whose helpers it imports):

  python docs/report/make_sensitivity.py --dir sim/sens --out docs/report/figures/tr --lang tr

--bare and --lang behave as in make_figures.py. Needs numpy and matplotlib.
"""
import argparse
import json
import re
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_figures as mf  # noqa: E402
plt = mf.plt

# case -> (legend label, changed parameter), in sim/run_sensitivity.ps1's order
CASES = {
    'nominal': ('nominal', '—'),
    'J50': ('J × 0.5', 'J_PCT=50'),
    'J200': ('J × 2', 'J_PCT=200'),
    'J400': ('J × 4', 'J_PCT=400'),
    'B1000': ('B × 10', 'B_PCT=1000'),
    'KM80': ('Kt = Ke × 0.8', 'KM_PCT=80'),
    'R150': ('R × 1.5', 'R_PCT=150'),
    'V80': ('V_sup × 0.8', 'VSUP_PCT=80'),
    # retuned for half the inertia: in the table only, not in the figure
    'J50K50': ('J × 0.5, Kp_acc and Ki_acc × 0.5', 'J_PCT=50 KPACC_PCT=50 KIACC_PCT=50'),
    'J50KP50': ('J × 0.5, Kp_acc × 0.5', 'J_PCT=50 KPACC_PCT=50'),
}
# the plotted cases take the dataviz reference categorical slots 1-8, in order
PLOTTED = ['nominal', 'J50', 'J200', 'J400', 'B1000', 'KM80', 'R150', 'V80']
COLOR = dict(zip(PLOTTED, ['#257de0', '#f47230', '#00b894', '#f2a600',
                           '#ee7fac', '#008a17', '#6a4ce2', '#ec4647']))
GROUPS = [['nominal', 'J50', 'J200', 'J400'], ['nominal', 'B1000', 'KM80', 'R150', 'V80']]

TR2 = {
    'nominal': 'nominal',
    'J × 0.5': 'J × 0,5', 'J × 2': 'J × 2', 'J × 4': 'J × 4', 'B × 10': 'B × 10',
    'Kt = Ke × 0.8': 'Kt = Ke × 0,8', 'R × 1.5': 'R × 1,5', 'V_sup × 0.8': 'V_sup × 0,8',
    '(a) position step: inertia': '(a) konum basamağı: eylemsizlik',
    '(b) position step: other parameters': '(b) konum basamağı: diğer parametreler',
    '(c) velocity step: inertia': '(c) hız basamağı: eylemsizlik',
    '(d) velocity step: other parameters': '(d) hız basamağı: diğer parametreler',
    'position [counts]': 'konum [sayım]',
    'velocity [rev/s]': 'hız [dev/s]',
    'time after the step [ms]': 'basamaktan sonraki zaman [ms]',
    'time after the velocity step [ms]': 'hız basamağından sonraki zaman [ms]',
}


def T(s):
    return TR2.get(s, mf.T(s)) if mf.LANG == 'tr' else s


def notes(path):
    """The testbench's report notes as numbers."""
    txt = Path(path).read_text(encoding='utf-8', errors='replace')
    g = lambda pat: re.search(pat, txt)  # noqa: E731
    m = {}
    if (x := g(r'settled .* after (\d+) us, overshoot (-?\d+) counts')):
        m['settle_ms'], m['overshoot'] = int(x[1]) / 1000, int(x[2])
    if (x := g(r'vel_ramp: vel - vel_ref min/max/mean = (-?\d+)/(-?\d+)/(-?\d+), worst \|acc - 512\| = (\d+), '
               r'mean acc = (-?\d+)')):
        m['ramp_min'], m['ramp_max'], m['ramp_mean'], m['ramp_acc_worst'], m['ramp_acc_mean'] = map(int, x.groups())
    if (x := g(r'vel_track: worst \|vel - 512\| over 200..300 ms = (\d+)')):
        m['track_worst'] = int(x[1])
    if (x := g(r'z_track: (\d+) index resets; worst \|vel - 512\| = (\d+), max \|duty\| = (\d+), max \|acc\| = (\d+)')):
        m['z_resets'], m['z_vel'], m['z_duty'], m['z_acc'] = map(int, x.groups())
    if (x := g(r'minimum edge gap (\d+) ns')):
        m['min_gap_ns'] = int(x[1])
    m['failed'] = [re.sub(r'^.*\(report error\): ', '', line) for line in txt.splitlines() if '(report error)' in line]
    m['passed'] = 'all checks passed' in txt
    return m


def metrics(L):
    """Numbers from the per-sample log."""
    sl, t = L.phase('pos_step')
    vt_sl, vt = L.phase('vel_track')
    w = (vt >= 200) & (vt < 300)
    vel = L.vel[vt_sl][w]
    return dict(v_peak=float((L.vel[sl] * mf.VEL).max()),
                duty_ss=float(L.duty[vt_sl][w].mean() * mf.DUTY),
                vel_pp=float(vel.max() - vel.min()))


def fig_sensitivity(logs, out):
    fig, ax = plt.subplots(2, 2, figsize=(7.2, 6.4), sharey='row',
                           gridspec_kw=dict(hspace=0.46, wspace=0.08, height_ratios=[1.25, 1.0]))
    for col, group in enumerate(GROUPS):
        # position step, with a zoom on the approach and the settling
        a = ax[0, col]
        z = a.inset_axes([0.42, 0.10, 0.55, 0.52])
        z.fill_between([40, 200], 3996, 4004, color=mf.BAND, lw=0, zorder=0)
        for k in group:
            L = logs[k]
            sl, t = L.phase('pos_step')
            kw = dict(color=COLOR[k], drawstyle='steps-post', lw=1.3, zorder=2)
            a.plot(np.r_[-6.0, t], np.r_[0, L.pos[sl]], label=T(CASES[k][0]), **kw)
            z.plot(t, L.pos[sl], **kw)
        a.set_xlim(-6, 200)
        a.set_ylim(-150, 4400)
        a.set_yticks([0, 1000, 2000, 3000, 4000])
        z.set_xlim(40, 140)
        z.set_ylim(3930, 4040)
        z.set_yticks([3950, 4000])
        mf.frame_inset(z)
        a.indicate_inset_zoom(z, edgecolor=mf.INK2, alpha=0.5, lw=0.6)
        a.set_title(T(['(a) position step: inertia', '(b) position step: other parameters'][col]),
                    loc='left', fontsize=8.5, color=mf.INK, pad=22)
        a.legend(loc='lower left', bbox_to_anchor=(0, 1.0), ncol=len(group), borderaxespad=0.1,
                 columnspacing=0.9, handlelength=1.2, fontsize=7.2)
        a.set_xlabel(T('time after the step [ms]'))
        # velocity step: the steady state around 5 rev/s, test band from 200 ms on
        b = ax[1, col]
        b.fill_between([200, 300], 5 - 26 * mf.VEL, 5 + 26 * mf.VEL, color=mf.BAND, lw=0, zorder=0)
        for k in group:
            L = logs[k]
            sl, t = L.phase('vel_track')
            b.plot(t, L.vel[sl] * mf.VEL, color=COLOR[k], drawstyle='steps-post', lw=0.9, zorder=2)
        b.set_xlim(0, 300)
        b.set_ylim(3.5, 6.5)
        b.set_title(T(['(c) velocity step: inertia', '(d) velocity step: other parameters'][col]),
                    loc='left', fontsize=8.5, color=mf.INK, pad=4)
        b.set_xlabel(T('time after the velocity step [ms]'))
    ax[0, 0].set_ylabel(T('position [counts]'))
    ax[1, 0].set_ylabel(T('velocity [rev/s]'))
    mf.header(fig, 'Sensitivity to the motor parameters (gains tuned for the nominal motor)',
              'One motor_model parameter changed per run (sim/run_sensitivity.ps1). Top: the 0 → 4000 count '
              'position step; bottom: the 5 rev/s velocity step near its final value, with the test band '
              '±26 LSB shaded from 200 ms on.', extra=0.10)
    mf.save(fig, out, 'fig_sensitivity.png')


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--dir', type=Path, required=True, help='folder with <case>.csv and <case>.txt')
    p.add_argument('--out', type=Path, required=True, help='output folder for fig_sensitivity.png')
    p.add_argument('--lang', choices=('en', 'tr'), default='en')
    p.add_argument('--bare', action='store_true')
    p.add_argument('--json', type=Path, help='also write the summary rows here')
    args = p.parse_args()
    mf.LANG, mf.BARE = args.lang, args.bare or args.lang == 'tr'
    mf.setup_style()
    args.out.mkdir(parents=True, exist_ok=True)
    logs, rows = {}, []
    for k in CASES:
        csv, txt = args.dir / f'{k}.csv', args.dir / f'{k}.txt'
        if not csv.exists() or not txt.exists():
            sys.exit(f'{csv} or {txt} missing: run sim/run_sensitivity.ps1 first')
        logs[k] = mf.Log(csv)
        row = dict(case=k, change=CASES[k][1], **notes(txt), **metrics(logs[k]))
        rows.append(row)
        print(f"{k:8} settle {row.get('settle_ms', float('nan')):6.1f} ms  over {row.get('overshoot', 0):3d}  "
              f"vpeak {row['v_peak']:5.1f} rev/s  ramp {row['ramp_min']}/{row['ramp_max']}/{row['ramp_mean']}  "
              f"track {row['track_worst']:3d}  pp {row['vel_pp']:4.0f}  duty_ss {row['duty_ss']:5.2f} %  "
              f"z {row['z_vel']}/{row['z_duty']}/{row['z_acc']}  {'PASS' if row['passed'] else 'FAIL'} "
              f"{len(row['failed'])}")
    if args.json:
        args.json.write_text(json.dumps(rows, indent=1, ensure_ascii=False), encoding='utf-8')
    fig_sensitivity(logs, args.out)


if __name__ == '__main__':
    main()
