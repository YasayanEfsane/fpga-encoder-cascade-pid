"""Report figures for the quadrature-encoder cascaded-PID servo.

Reads the closed-loop log that tb_servo_closed_loop writes when its LOG_FILE
generic is set (one row per 100 us control sample) and Vivado's hierarchical
utilization report, and writes PNG figures. Normally run through
docs/report/make_figures.ps1; directly:

  python docs/report/make_figures.py --csv sim/closed_loop.csv \
      --util vivado/build/utilization_hier.rpt --out docs/report/figures

--bare leaves out each figure's built-in title and summary (for documents that
caption the figures themselves); --lang tr writes Turkish labels with decimal
commas (and implies --bare). Needs numpy and matplotlib.
"""
import argparse
import re
import sys
import textwrap
from pathlib import Path

import numpy as np
import matplotlib

matplotlib.use('Agg')
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import Circle, FancyArrowPatch, FancyBboxPatch  # noqa: E402
from matplotlib.ticker import ScalarFormatter  # noqa: E402

# Output options, set from the command line in main().
LANG = 'en'     # 'en' or 'tr'
BARE = False    # leave out the built-in titles

# Turkish labels. Keys are the English strings as written below; {} marks a
# number filled in with N().
TR = {
    'pos_step\nmode 11': 'pos_step\nmod 11',
    'vel_ramp\nmode 10': 'vel_ramp\nmod 10',
    'vel_track\nmode 10': 'vel_track\nmod 10',
    'z_track\nmode 10, Z resets on': 'z_track\nmod 10, Z sıfırlama açık',
    'decoded position\ndbg_pos [counts]': 'çözülen konum\ndbg_pos [sayım]',
    'estimate  dbg_vel': 'kestirim  dbg_vel',
    'estimate  dbg_acc': 'kestirim  dbg_acc',
    'reference  vel_ref (mode 10)': 'referans  vel_ref (mod 10)',
    'reference  vel_ref': 'referans  vel_ref',
    'reference  pos_ref': 'referans  pos_ref',
    'reference  vel_ref = a·t': 'referans  vel_ref = a·t',
    'reference  acc_ref = a': 'referans  acc_ref = a',
    'velocity [rev/s]': 'hız [dev/s]',
    'velocity\ndbg_vel [rev/s]': 'hız\ndbg_vel [dev/s]',
    'acceleration [rev/s²]': 'ivme [dev/s²]',
    'acceleration\ndbg_acc [rev/s²]': 'ivme\ndbg_acc [dev/s²]',
    'position [counts]': 'konum [sayım]',
    'duty [% of full scale]': 'görev oranı [tam ölçeğin %\'si]',
    '±DUTY_MAX (95 %)': '±DUTY_MAX (%95)',
    'one count (encoder resolution)': 'bir sayım (enkoder çözünürlüğü)',
    'dbg_pos − true\nangle [counts]': 'dbg_pos − gerçek\naçı [sayım]',
    'simulated time [ms]': 'benzetim zamanı [ms]',
    'true shaft angle (motor model)': 'gerçek mil açısı (motor modeli)',
    'true shaft angle, modulo 4000': 'gerçek mil açısı, mod 4000',
    'decoded position  dbg_pos': 'çözülen konum  dbg_pos',
    '±4 count band': '±4 sayım bandı',
    'inside ±4 from {} ms on': "{} ms'den sonra ±4 içinde",
    'peak +{} counts ({} %)': 'tepe +{} sayım (%{})',
    'peak {} rev/s': 'tepe {} dev/s',
    'time after the step [ms]': 'basamaktan sonraki zaman [ms]',
    'settling: not checked': 'oturma: denetlenmez',
    'check band: a ± 400 LSB (±{} rev/s²)': 'denetim bandı: a ± 400 LSB (±{} dev/s²)',
    'mean over the checked window: {} rev/s² ({} LSB)': 'denetlenen pencerede ortalama: {} dev/s² ({} LSB)',
    'time from the start of the ramp [ms]': 'rampa başlangıcından itibaren zaman [ms]',
    'check window: ±26 LSB (±5 %)': 'denetim penceresi: ±26 LSB (±%5)',
    'worst error {} LSB = {} rev/s ({} %):\none velocity quantum (1/16 count/sample)':
        'en büyük hata {} LSB = {} dev/s (%{}):\nbir hız kuantumu (1/16 sayım/örnek)',
    'first 40 ms': 'ilk 40 ms',
    'time after the velocity step [ms]': 'hız basamağından sonraki zaman [ms]',
    'Z index:\ndbg_pos → 0': 'Z indeksi:\ndbg_pos → 0',
    'Z index': 'Z indeksi',
    'until the first index pulse,\ndbg_pos still holds the count\nsince power-up (3 rev = 12 000)':
        'ilk indeks darbesine kadar\ndbg_pos açılıştan beri\nsayılanı tutar (3 dev = 12 000)',
    'test band ±26 LSB (±5 %)': 'test bandı ±26 LSB (±%5)',
    'test bound ±1024 LSB': 'test sınırı ±1024 LSB',
    'time after Z resets are enabled [ms]': 'Z sıfırlaması açıldıktan sonraki zaman [ms]',
    'pid_core\n(the three PIDs, shared)': 'pid_core\n(üç PID, ortak)',
    'cascade_controller\n(sequencer, registers)': 'cascade_controller\n(sıralayıcı, yazmaçlar)',
    'top level\n(input filter, sample_tick)': 'üst seviye\n(giriş filtresi, sample_tick)',
    'LUTs': 'LUT',
    'flip-flops': 'flip-flop',
    'servo_top: FPGA logic, one 100 MHz clock': 'servo_top: FPGA mantığı, tek 100 MHz saat',
    'Artix-7 xc7a35t: 1813 LUTs, 1532 FFs, 4 DSP48E1; timing met at 100 MHz':
        "Artix-7 xc7a35t: 1813 LUT, 1532 FF, 4 DSP48E1; 100 MHz'de zamanlama sağlanır",
    'DC motor\n+ encoder': 'DC motor\n+ enkoder',
    '12 V DC motor\nR 2 Ω, L 1 mH\nKt = Ke = 0.05\n\nencoder: 1000 PPR\n(4000 counts/rev)\n'
    'Z once per rev\n\nmotor_model.vhd\n(simulation only)':
        '12 V DC motor\nR 2 Ω, L 1 mH\nKt = Ke = 0,05\n\nenkoder: 1000 PPR\n(4000 sayım/dev)\n'
        'turda bir Z\n\nmotor_model.vhd\n(yalnız benzetim)',
    '2-FF synchronizer\n8-clock glitch filter': '2-FF senkronlayıcı\n8 saatlik parazit filtresi',
    '×4 decoding\npos (Z-referenced)\npos_raw, error flag': '×4 çözme\npos (Z referanslı)\npos_raw, hata bayrağı',
    'pos, vel, acc\nvel: 16-sample diff.\nacc: 1/16 IIR filter': 'pos, vel, acc\nvel: 16 örnek farkı\nacc: 1/16 IIR filtre',
    '20 kHz, center-aligned\nPWM + DIR\nduty latched per period':
        '20 kHz, merkez hizalı\nPWM + DIR\ngörev oranı periyot başında',
    'position → velocity → acceleration PID\none shared pid_core: 32×32 multiplier\n'
    '(4 DSP48E1), 33 clocks for all three loops':
        'konum → hız → ivme PID\ntek ortak pid_core: 32×32 çarpıcı\n(4 DSP48E1), üç döngü 33 saat',
    'mode\npos_ref, vel_ref,\nacc_ref\n9 gains (Q16.16)': 'mode\npos_ref, vel_ref,\nacc_ref\n9 kazanç (Q16.16)',
    'Kp 1.5\nclamp ±VEL_MAX': 'Kp 1,5\nsınır ±VEL_MAX',
    'Kp 5.0\nclamp ±ACC_MAX': 'Kp 5,0\nsınır ±ACC_MAX',
    'Kp 0.2, Ki 0.01\nclamp ±DUTY_MAX': 'Kp 0,2, Ki 0,01\nsınır ±DUTY_MAX',
    'vel_ref (feed-forward)': 'vel_ref (ileri besleme)',
    'acc_ref (feed-forward)': 'acc_ref (ileri besleme)',
    'driven by pwm_gen\nthrough an ideal\nH-bridge': 'pwm_gen ile ideal\nH-köprüsü\nüzerinden sürülür',
    'encoder → quad_decoder': 'enkoder → quad_decoder',
}


def T(s):
    """The label in the output language."""
    return TR.get(s, s) if LANG == 'tr' else s


def N(x, nd=0):
    """A number with nd decimals, with a decimal comma in Turkish."""
    s = f'{x:.{nd}f}'
    return s.replace('.', ',') if LANG == 'tr' else s


class CommaFormatter(ScalarFormatter):
    """Tick labels with a decimal comma (Turkish)."""

    def __call__(self, x, pos=None):
        return super().__call__(x, pos).replace('.', ',')

# Scenario (servo_top defaults, as used by tb_servo_closed_loop).
CPR, FS, PWM_TOP, DUTY_MAX = 4000, 10_000, 2500, 2375
VEL = FS / (256 * CPR)         # Q24.8 counts/sample      -> rev/s
ACC = FS ** 2 / (65536 * CPR)  # Q16.16 counts/sample^2   -> rev/s^2
DUTY = 100 / PWM_TOP           # PWM counts               -> % of full scale
DEVICE = dict(lut=20800, ff=41600)   # xc7a35t

# Palette: dataviz reference categorical slots 1-3 (light mode), checked with
# validate_palette.js. Color follows the entity in every figure.
C_EST = '#257de0'   # slot 1, blue:   what the FPGA measures or outputs
C_REF = '#f47230'   # slot 2, orange: reference input
C_TRUE = '#00b894'  # slot 3, aqua:   motor-model ground truth
INK, INK2 = '#191919', '#666666'
GRID, AXIS = '#e7e7e7', '#c2c2c2'
BAND = '#e9e9e9'    # tolerance bands and check windows (neutral, not a series)
PHASE = '#f4f4f4'   # alternate test-phase background
BOX = '#f5f6f8'     # diagram blocks


def setup_style():
    plt.rcParams.update({
        'font.family': ['Segoe UI', 'DejaVu Sans'],
        'font.size': 9,
        'axes.labelsize': 8.5, 'axes.labelcolor': INK2,
        'axes.edgecolor': AXIS, 'axes.linewidth': 0.8,
        'axes.spines.top': False, 'axes.spines.right': False,
        'axes.grid': True, 'grid.color': GRID, 'grid.linewidth': 0.6, 'grid.linestyle': '-',
        'axes.axisbelow': True,
        'xtick.color': INK2, 'ytick.color': INK2, 'xtick.labelsize': 8, 'ytick.labelsize': 8,
        'xtick.major.size': 0, 'ytick.major.size': 0, 'xtick.major.pad': 4, 'ytick.major.pad': 4,
        'text.color': INK,
        'lines.linewidth': 1.5, 'lines.solid_capstyle': 'round', 'lines.solid_joinstyle': 'round',
        'legend.frameon': False, 'legend.fontsize': 8, 'legend.handlelength': 1.6,
        'legend.borderaxespad': 0.2,
        'figure.facecolor': 'white', 'savefig.facecolor': 'white',
        'savefig.dpi': 200, 'savefig.bbox': 'tight', 'savefig.pad_inches': 0.08,
    })


# --------------------------------------------------------------------------- data
class Log:
    """The CSV log, in raw fixed-point units, split into the test phases."""

    def __init__(self, path):
        a = np.loadtxt(path, delimiter=',', skiprows=1)
        if a.ndim != 2 or a.shape[1] != 11:
            sys.exit(f'{path}: expected 11 columns, got {a.shape}')
        (self.t_us, mode, zen, self.pos_ref, self.vel_ref, self.acc_ref,
         self.pos, self.vel, self.acc, self.duty, self.theta) = a.T
        self.mode, self.zen = mode.astype(int), zen.astype(int)
        self.n = len(self.t_us)
        # Mode runs: 11 (pos_step), 00, 10 (vel_ramp), 00, 10 (vel_track, then z_track).
        chg = np.flatnonzero(np.diff(self.mode)) + 1
        starts, ends = np.r_[0, chg], np.r_[chg, self.n]
        runs = [(self.mode[s], s, e) for s, e in zip(starts, ends)]
        if [r[0] for r in runs] != [3, 0, 2, 0, 2]:
            sys.exit(f'unexpected mode sequence {[r[0] for r in runs]}')
        if not self.zen.any():
            sys.exit(f'{path}: no rows with z_reset_en = 1 (the z_track phase is missing)')
        z0 = int(np.flatnonzero(self.zen)[0])
        self.seg = {
            'pos_step': runs[0][1:], 'ramp_off': runs[1][1:], 'vel_ramp': runs[2][1:],
            'vel_off': runs[3][1:], 'vel_track': (runs[4][1], z0), 'z_track': (z0, runs[4][2]),
        }

    def phase(self, key, pre=0, post=0):
        """Index slice of a phase (with extra samples before/after) and its time
        axis in ms from the phase's first sample."""
        s, e = self.seg[key]
        s0, e0 = max(0, s - pre), min(self.n, e + post)
        return slice(s0, e0), (self.t_us[s0:e0] - self.t_us[s]) / 1000.0

    def ref(self, sl, x, modes):
        """A reference blanked outside the modes in which it is a setpoint."""
        r = x[sl].astype(float)
        r[~np.isin(self.mode[sl], modes)] = np.nan
        return r

    def decode_error(self):
        """dbg_pos minus the true shaft angle, in counts (modulo one revolution,
        because dbg_pos is index-referenced once Z resets are enabled)."""
        return np.mod(self.pos - self.theta + CPR / 2, CPR) - CPR / 2


# --------------------------------------------------------------------- helpers
def save(fig, out, name):
    if LANG == 'tr':
        axes = list(fig.axes)
        axes += [c for a in fig.axes for c in a.child_axes]     # insets
        for a in axes:
            for axis in (a.xaxis, a.yaxis):
                if type(axis.get_major_formatter()) is ScalarFormatter:
                    axis.set_major_formatter(CommaFormatter())
    path = out / name
    fig.savefig(path)
    plt.close(fig)
    print(f'  wrote {path}')


def header(fig, text, sub, extra=0.0):
    """Left-aligned title and wrapped subtitle; reserves room above the axes
    (plus `extra` inches, e.g. for a legend row)."""
    w, h = fig.get_size_inches()
    if BARE:
        fig.subplots_adjust(top=1 - (0.08 + extra) / h)
        return
    sub = re.sub(r'(\d) (%|ms|µs|LSB|rev/s|counts?|kHz|MHz)', '\\1\u00a0\\2', sub)   # keep number + unit
    lines = textwrap.wrap(sub, width=int(w * 18.5))
    fig.text(0.012, 1 - 0.04 / h, text, ha='left', va='top', fontsize=10.5, color=INK, weight='semibold')
    fig.text(0.012, 1 - 0.30 / h, '\n'.join(lines), ha='left', va='top', fontsize=8, color=INK2,
             linespacing=1.35)
    fig.subplots_adjust(top=1 - (0.30 + 0.15 * len(lines) + 0.12 + extra) / h)


def legend_top(ax, ncol=3):
    ax.legend(loc='lower left', bbox_to_anchor=(0, 1.0), ncol=ncol, borderaxespad=0.15, columnspacing=1.4)


def label(ax, xy, text, off=(0, 0), ha='left', va='center', size=7.5, color=INK, coords='data', leader=False):
    kw = dict(arrowprops=dict(arrowstyle='-', color=INK2, lw=0.7, shrinkA=1, shrinkB=2)) if leader else {}
    ax.annotate(text, xy, xycoords=coords, xytext=off, textcoords='offset points', ha=ha, va=va,
                fontsize=size, color=color, **kw)


def duty_panel(ax, t, duty, limits=True):
    ax.plot(t, duty * DUTY, color=C_EST, drawstyle='steps-post', lw=1.3)
    ax.set_ylabel(T('duty [% of full scale]'))
    if not limits:
        return
    for y in (DUTY_MAX * DUTY, -DUTY_MAX * DUTY):
        ax.axhline(y, color=AXIS, lw=0.9, zorder=1)
    label(ax, (1.0, DUTY_MAX * DUTY), T('±DUTY_MAX (95 %)'), (-2, 3), ha='right', va='bottom', color=INK2,
          coords=('axes fraction', 'data'))
    ax.set_ylim(-110, 110)
    ax.set_yticks([-100, -50, 0, 50, 100])


def frame_inset(z):
    z.tick_params(labelsize=7)
    for s in z.spines.values():
        s.set_color(AXIS)
        s.set_visible(True)


# --------------------------------------------------------------------- figures
def fig_overview(L, out):
    t = L.t_us / 1000.0
    err = L.decode_error()
    fig, ax = plt.subplots(4, 1, sharex=True, figsize=(7.2, 7.6),
                           gridspec_kw=dict(height_ratios=[1.6, 1.3, 1.3, 0.9], hspace=0.16))
    phases = [('pos_step', 'pos_step\nmode 11'), ('vel_ramp', 'vel_ramp\nmode 10'),
              ('vel_track', 'vel_track\nmode 10'), ('z_track', 'z_track\nmode 10, Z resets on')]
    for k, (key, text) in enumerate(phases):
        s, e = L.seg[key]
        if k % 2 == 0:
            for a in ax:
                a.axvspan(t[s], t[e - 1], color=PHASE, lw=0, zorder=0)
        label(ax[0], ((t[s] + t[e - 1]) / 2, 1.0), T(text), (0, 3), ha='center', va='bottom', color=INK2,
              coords=('data', 'axes fraction'))
    ax[0].plot(t, L.pos, color=C_EST, lw=1.3)
    ax[0].set_ylabel(T('decoded position\ndbg_pos [counts]'))
    ax[1].plot(t, L.vel * VEL, color=C_EST, lw=1.3, label=T('estimate  dbg_vel'))
    ax[1].plot(t, L.ref(slice(None), L.vel_ref, [2]) * VEL, color=C_REF, lw=1.3,
               label=T('reference  vel_ref (mode 10)'))
    ax[1].set_ylabel(T('velocity [rev/s]'))
    ax[1].legend(loc='upper right', ncol=1)
    duty_panel(ax[2], t, L.duty)
    lo, hi = min(-1.25, err.min() - 0.15), max(0.45, err.max() + 0.15)
    ax[3].axhspan(-1, 0, color=BAND, lw=0, zorder=0)
    ax[3].plot(t, err, color=C_EST, lw=0, marker='.', ms=1.4)
    ax[3].set_ylim(lo, hi)
    ax[3].set_yticks([-1, 0])
    label(ax[3], (1.0, -1), T('one count (encoder resolution)'), (-2, 3), ha='right', va='bottom', color=INK2,
          coords=('axes fraction', 'data'))
    ax[3].set_ylabel(T('dbg_pos − true\nangle [counts]'))
    ax[3].set_xlabel(T('simulated time [ms]'))
    ax[3].set_xlim(t[0], t[-1])
    header(fig, 'Closed-loop test, whole run: servo_top driving the DC motor model',
           'tb_servo_closed_loop at 100 MHz with a 10 kHz control rate, one point per control sample. '
           'The bottom panel compares the decoded position with the motor model\'s true shaft angle: '
           f'the error stays within one count over all {L.n} samples (worst {np.abs(err).max():.2f}).',
           extra=0.36)
    save(fig, out, 'fig_closed_loop_overview.png')
    return dict(err=np.abs(err).max())


def fig_pos_step(L, out):
    sl, t = L.phase('pos_step')
    pos, ref, th = L.pos[sl], L.pos_ref[sl], L.theta[sl]
    over = pos.max() - 4000
    i_peak = int(np.argmax(pos))
    bad = np.flatnonzero(np.abs(pos - 4000) > 4)
    t_set = t[bad[-1] + 1]
    tp = np.r_[-6.0, t]          # a short stretch at rest makes the step visible
    fig, ax = plt.subplots(3, 1, sharex=True, figsize=(7.2, 6.8),
                           gridspec_kw=dict(height_ratios=[2.3, 1.2, 1.2], hspace=0.14))
    a = ax[0]
    a.plot(tp, np.r_[0, ref], color=C_REF, drawstyle='steps-post', label=T('reference  pos_ref'))
    a.plot(tp, np.r_[0, th], color=C_TRUE, lw=3.4, alpha=0.8, label=T('true shaft angle (motor model)'))
    a.plot(tp, np.r_[0, pos], color=C_EST, lw=1.3, drawstyle='steps-post', label=T('decoded position  dbg_pos'))
    a.set_ylabel(T('position [counts]'))
    a.set_ylim(-150, 4600)
    a.set_yticks([0, 1000, 2000, 3000, 4000])
    legend_top(a)
    # zoom on the approach and the settling
    z = a.inset_axes([0.44, 0.08, 0.54, 0.56])
    m = t >= 55
    z.fill_between([55, t[-1]], 3996, 4004, color=BAND, lw=0, zorder=0)
    z.axhline(4000, color=C_REF, lw=1.3)
    z.plot(t[m], th[m], color=C_TRUE, lw=2.8, alpha=0.8)
    z.plot(t[m], pos[m], color=C_EST, drawstyle='steps-post', lw=1.2)
    z.set_xlim(55, t[-1])
    z.set_ylim(3984, 4027)
    z.set_yticks([3990, 4000, 4010, 4020])
    frame_inset(z)
    z.text(t[-1] - 2, 3985.3, T('±4 count band'), ha='right', va='bottom', fontsize=7, color=INK2)
    z.axvline(t_set, color=INK2, lw=0.8)
    label(z, (t_set, 3985.3), T('inside ±4 from {} ms on').format(N(t_set, 1)), (3, 0), va='bottom', size=7)
    label(z, (t[i_peak], pos[i_peak]), T('peak +{} counts ({} %)').format(N(over), N(over / 40, 2)), (10, 5),
          size=7, leader=True)
    a.indicate_inset_zoom(z, edgecolor=INK2, alpha=0.5, lw=0.6)

    vel = L.vel[sl] * VEL
    ax[1].plot(tp, np.r_[0, vel], color=C_EST, drawstyle='steps-post', lw=1.3)
    ax[1].set_ylabel(T('velocity\ndbg_vel [rev/s]'))
    i_v = int(np.argmax(vel))
    label(ax[1], (t[i_v], vel[i_v]), T('peak {} rev/s').format(N(vel[i_v], 1)), (40, -6), leader=True)
    duty_panel(ax[2], tp, np.r_[0, L.duty[sl]])
    ax[2].set_xlabel(T('time after the step [ms]'))
    ax[2].set_xlim(-6, t[-1])
    header(fig, 'Position step response: 0 → 4000 counts (one revolution), mode 11',
           'Gains Kp_pos 1.5, Kp_vel 5.0, Kp_acc 0.2, Ki_acc 0.01. The duty runs at or near DUTY_MAX while the '
           'motor accelerates; once the applied voltage falls below the back-EMF, the motor brakes as it closes '
           'in. The inset zooms on the overshoot and the settling. The decoded position follows the true shaft '
           'angle to within one count.', extra=0.26)
    save(fig, out, 'fig_pos_step.png')
    return dict(settle_ms=t_set, overshoot=over, v_peak=vel[i_v])


def fig_vel_ramp(L, out):
    pre = 20
    sl, t = L.phase('vel_ramp', pre=pre)
    n = len(t) - pre
    vref, vel = L.ref(sl, L.vel_ref, [2]) * VEL, L.vel[sl] * VEL
    aref, acc = L.ref(sl, L.acc_ref, [2]) * ACC, L.acc[sl] * ACC
    settle = 6.0                 # RAMP_SETTLE = 60 samples, not checked
    chk = t >= settle - 1e-9
    err = (L.vel[sl] - L.vel_ref[sl])[chk]          # Q24.8 LSB, as the testbench computes it
    mean_acc = L.acc[sl][chk].mean()
    fig, ax = plt.subplots(2, 1, sharex=True, figsize=(7.2, 5.6),
                           gridspec_kw=dict(height_ratios=[1.3, 1.1], hspace=0.16))
    for a in ax:
        a.axvspan(0, settle, color=PHASE, lw=0, zorder=0)
    label(ax[0], (settle / 2, 0.97), T('settling: not checked'), ha='center', va='top', color=INK2,
          coords=('data', 'axes fraction'))
    ax[0].plot(t, vref, color=C_REF, drawstyle='steps-post', label=T('reference  vel_ref = a·t'))
    ax[0].plot(t, vel, color=C_EST, drawstyle='steps-post', label=T('estimate  dbg_vel'))
    ax[0].set_ylabel(T('velocity [rev/s]'))
    legend_top(ax[0], ncol=2)
    lo, hi = (512 - 400) * ACC, (512 + 400) * ACC
    ax[1].fill_between([settle, t[-1]], lo, hi, color=BAND, lw=0, zorder=0)
    ax[1].plot(t, aref, color=C_REF, drawstyle='steps-post', label=T('reference  acc_ref = a'))
    ax[1].plot(t, acc, color=C_EST, drawstyle='steps-post', label=T('estimate  dbg_acc'))
    label(ax[1], (t[-1], hi), T('check band: a ± 400 LSB (±{} rev/s²)').format(N(400 * ACC)), (-3, -3),
          ha='right', va='top', color=INK2)
    label(ax[1], (settle, -40), T('mean over the checked window: {} rev/s² ({} LSB)').format(
        N(mean_acc * ACC), N(mean_acc)), (4, 0))
    ax[1].set_ylim(-80, 400)
    ax[1].set_ylabel(T('acceleration [rev/s²]'))
    ax[1].set_xlabel(T('time from the start of the ramp [ms]'))
    ax[1].set_xlim(t[0], t[-1])
    ax[1].legend(loc='upper left', ncol=2)
    header(fig, f'Velocity ramp with acceleration feed-forward: a = {512 * ACC:.0f} rev/s² for {n / 10:.0f} ms, '
           'mode 10',
           'vel_ref rises by 2 LSB per sample and acc_ref = a feeds forward into the acceleration loop. '
           f'Over the checked window the velocity lags the ramp by {-err.max():.0f} to {-err.min():.0f} LSB '
           f'(mean {-err.mean():.0f} LSB = {-err.mean() * VEL:.2f} rev/s); the estimate moves in steps of one '
           'velocity quantum, 16 LSB = 0.16 rev/s.', extra=0.26)
    save(fig, out, 'fig_vel_ramp.png')
    return dict(err_min=err.min(), err_max=err.max(), err_mean=err.mean(), mean_acc=mean_acc,
                worst_acc=np.abs(L.acc[sl][chk] - 512).max())


def fig_vel_step(L, out):
    pre = 50
    sl, t = L.phase('vel_track', pre=pre)
    vel, vref = L.vel[sl] * VEL, L.ref(sl, L.vel_ref, [2]) * VEL
    w = (t >= 200) & (t < 300)
    worst = np.abs(L.vel[sl][w] - 512).max()
    fig, ax = plt.subplots(2, 1, sharex=True, figsize=(7.2, 5.2),
                           gridspec_kw=dict(height_ratios=[1.5, 1.0], hspace=0.16))
    a = ax[0]
    a.fill_between([200, 300], 5 - 26 * VEL, 5 + 26 * VEL, color=BAND, lw=0, zorder=0)
    a.plot(t, vref, color=C_REF, drawstyle='steps-post', label=T('reference  vel_ref'))
    a.plot(t, vel, color=C_EST, drawstyle='steps-post', label=T('estimate  dbg_vel'))
    label(a, (250, 5 + 26 * VEL), T('check window: ±26 LSB (±5 %)'), (0, 4), ha='center', va='bottom',
          color=INK2)
    label(a, (250, 5 - 26 * VEL), T('worst error {} LSB = {} rev/s ({} %):\none velocity quantum (1/16 count/sample)')
          .format(N(worst), N(worst * VEL, 2), N(worst / 5.12, 1)), (0, -5), ha='center', va='top')
    a.set_ylabel(T('velocity [rev/s]'))
    a.set_ylim(-0.4, 6.4)
    legend_top(a, ncol=2)
    z = a.inset_axes([0.20, 0.16, 0.30, 0.44])
    m = t <= 40
    z.plot(t[m], vref[m], color=C_REF, drawstyle='steps-post', lw=1.3)
    z.plot(t[m], vel[m], color=C_EST, drawstyle='steps-post', lw=1.3)
    z.set_xlim(-2, 40)
    z.set_ylim(-0.3, 5.6)
    frame_inset(z)
    z.set_title(T('first 40 ms'), fontsize=7.5, color=INK2, pad=2, loc='left')
    duty_panel(ax[1], t, L.duty[sl], limits=False)
    ax[1].set_ylim(-5, 40)
    ax[1].set_yticks([0, 10, 20, 30, 40])
    ax[1].set_xlabel(T('time after the velocity step [ms]'))
    ax[1].set_xlim(t[0], t[-1])
    header(fig, 'Velocity step: 0 → 512 LSB (2 counts/sample = 5 rev/s), mode 10',
           'Started from rest after 50 ms in mode 00. The acceleration loop\'s integrator settles at the duty '
           'that balances the back-EMF (about 13 %); the shaded window is where the test checks the error.',
           extra=0.26)
    save(fig, out, 'fig_vel_step.png')
    return dict(worst=worst)


def fig_z_track(L, out):
    sl, t = L.phase('z_track')
    pos, th = L.pos[sl], L.theta[sl]
    resets = np.flatnonzero(np.diff(pos) < -CPR / 2) + 1
    if len(resets) == 0:
        sys.exit('z_track: no index reset found in the log')
    fig, ax = plt.subplots(3, 1, sharex=True, figsize=(7.2, 6.6),
                           gridspec_kw=dict(height_ratios=[1.6, 1.1, 1.1], hspace=0.16))
    for a in ax:
        for i in resets:
            a.axvline(t[i], color=INK2, lw=0.8, zorder=1)
    for k, i in enumerate(resets):
        label(ax[0], (t[i], 0.97), T('Z index:\ndbg_pos → 0') if k == 0 else T('Z index'), (3, 0), va='top',
              color=INK2, coords=('data', 'axes fraction'))
    ax[0].plot(t, np.mod(th, CPR), color=C_TRUE, lw=3.4, alpha=0.8, label=T('true shaft angle, modulo 4000'))
    ax[0].plot(t, pos, color=C_EST, lw=1.3, drawstyle='steps-post', label=T('decoded position  dbg_pos'))
    i0 = resets[0] // 2
    label(ax[0], (t[i0], pos[i0]), T('until the first index pulse,\ndbg_pos still holds the count\n'
                                     'since power-up (3 rev = 12 000)'), (75, -38), va='center', leader=True)
    ax[0].set_ylabel(T('position [counts]'))
    legend_top(ax[0], ncol=2)
    ax[1].fill_between([t[0], t[-1]], 5 - 26 * VEL, 5 + 26 * VEL, color=BAND, lw=0, zorder=0)
    ax[1].plot(t, L.vel[sl] * VEL, color=C_EST, drawstyle='steps-post', lw=1.5, label=T('estimate  dbg_vel'))
    ax[1].plot(t, L.ref(sl, L.vel_ref, [2]) * VEL, color=C_REF, drawstyle='steps-post', lw=1.0,
               label=T('reference  vel_ref'))
    ax[1].set_ylim(4.4, 5.6)
    ax[1].set_ylabel(T('velocity [rev/s]'))
    ax[1].legend(loc='lower left', ncol=2)
    label(ax[1], (1.0, 5 + 26 * VEL), T('test band ±26 LSB (±5 %)'), (-2, 3), ha='right', va='bottom',
          color=INK2, coords=('axes fraction', 'data'))
    acc = L.acc[sl] * ACC
    ax[2].fill_between([t[0], t[-1]], -1024 * ACC, 1024 * ACC, color=BAND, lw=0, zorder=0)
    ax[2].plot(t, acc, color=C_EST, drawstyle='steps-post', lw=1.3)
    label(ax[2], (1.0, 1024 * ACC), T('test bound ±1024 LSB'), (-2, -3), ha='right', va='top', color=INK2,
          coords=('axes fraction', 'data'))
    ax[2].set_ylim(-1150 * ACC, 1150 * ACC)
    ax[2].set_ylabel(T('acceleration\ndbg_acc [rev/s²]'))
    ax[2].set_xlabel(T('time after Z resets are enabled [ms]'))
    ax[2].set_xlim(t[0], t[-1])
    header(fig, 'Index (Z) reset at 5 rev/s: the position restarts, velocity and acceleration do not notice',
           'z_reset_en = 1 in mode 10. dbg_pos (and the position loop) use the Z-referenced count; velocity '
           'and acceleration are estimated from the free-running count pos_raw, so an index reset never '
           'reaches them. Vertical lines: index pulses.', extra=0.26)
    save(fig, out, 'fig_z_track.png')
    return dict(resets=len(resets))


def parse_util(path):
    rows = []
    for line in Path(path).read_text(encoding='utf-8', errors='replace').splitlines():
        if not line.startswith('|'):
            continue
        cells = line.strip().strip('|').split('|')
        if len(cells) != 10:
            continue
        try:
            nums = [int(c) for c in cells[2:]]
        except ValueError:
            continue
        inst = cells[0].rstrip()
        rows.append(dict(inst=inst.strip(), module=cells[1].strip(),
                         depth=(len(inst) - len(inst.lstrip()) - 1) // 2,
                         lut=nums[0], srl=nums[3], ff=nums[4], dsp=nums[7]))
    return rows


def fig_utilization(util_path, out):
    rows = parse_util(util_path)
    top = next(r for r in rows if r['depth'] == 0)
    get = {r['inst']: r for r in rows}
    items = [
        (T('pid_core\n(the three PIDs, shared)'), get['core']),
        ('motion_estimator', get['est']),
        ('quad_decoder', get['dec']),
        (T('cascade_controller\n(sequencer, registers)'), get['(ctrl)']),
        ('pwm_gen', get['pwmg']),
    ]
    subs = ('ctrl', 'est', 'dec', 'pwmg')
    items.append((T('top level\n(input filter, sample_tick)'),
                  dict(lut=top['lut'] - sum(get[k]['lut'] for k in subs),
                       ff=top['ff'] - sum(get[k]['ff'] for k in subs))))
    names = [n for n, _ in items][::-1]
    fig, ax = plt.subplots(1, 2, sharey=True, figsize=(7.2, 3.9), gridspec_kw=dict(wspace=0.1))
    for a, key, lab in ((ax[0], 'lut', 'LUTs'), (ax[1], 'ff', 'flip-flops')):
        vals = [r[key] for _, r in items][::-1]
        y = np.arange(len(vals))
        a.barh(y, vals, height=0.62, color=C_EST, zorder=2)
        for yi, v in zip(y, vals):
            label(a, (v, yi), f'{v}', (4, 0), size=8)
        a.set_xlim(0, max(vals) * 1.18)
        a.set_xlabel(T(lab))
        a.grid(axis='y', visible=False)
    ax[0].set_yticks(np.arange(len(names)))
    ax[0].set_yticklabels(names, fontsize=8, color=INK)
    def of(k):
        return f'{100 * top[k] / DEVICE[k]:.1f} % of {DEVICE[k]:,}'.replace(',', ' ')
    header(fig, 'Utilization by module after routing (xc7a35tcpg236-1, out of context)',
           f'Total {top["lut"]} LUTs ({of("lut")}), {top["ff"]} flip-flops ({of("ff")}), '
           f'{top["dsp"]} DSP48E1 (all in pid_core), no block RAM.')
    save(fig, out, 'fig_utilization.png')


# --------------------------------------------------------------------- diagrams
def block(ax, x, y, w, h, name, body='', fc=BOX, ec=AXIS, name_size=8.8, body_size=7.4):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle='round,pad=0,rounding_size=0.14',
                                fc=fc, ec=ec, lw=0.9, zorder=2))
    cx = x + w / 2
    if not body:
        ax.text(cx, y + h / 2, name, ha='center', va='center', fontsize=name_size, color=INK,
                weight='semibold', zorder=3)
        return
    n = name.count('\n') + 1
    ax.text(cx, y + h - 0.18, name, ha='center', va='top', fontsize=name_size, color=INK,
            weight='semibold', linespacing=1.15, zorder=3)
    ax.text(cx, y + h - 0.28 - 0.34 * n, body, ha='center', va='top', fontsize=body_size, color=INK2,
            linespacing=1.3, zorder=3)


def wire(ax, pts, text=None, at=None, ha='center', va='bottom'):
    """Polyline from pts[0] to pts[-1] with an arrowhead on the last segment."""
    for p, q in zip(pts[:-2], pts[1:-1]):
        ax.plot([p[0], q[0]], [p[1], q[1]], color=INK2, lw=1.0, solid_capstyle='butt', zorder=1)
    ax.add_patch(FancyArrowPatch(pts[-2], pts[-1], arrowstyle='-|>', mutation_scale=8, color=INK2, lw=1.0,
                                 shrinkA=0, shrinkB=0, zorder=1))
    if text:
        ax.text(*at, text, ha=ha, va=va, fontsize=7.4, color=INK, linespacing=1.25, zorder=3)


def canvas(w_units, h_units, inches_w):
    fig, ax = plt.subplots(figsize=(inches_w, inches_w * h_units / w_units))
    fig.subplots_adjust(0, 0, 1, 1)
    ax.set_xlim(0, w_units)
    ax.set_ylim(0, h_units)
    ax.set_aspect('equal')
    ax.axis('off')
    return fig, ax


def fig_block_diagram(out):
    fig, ax = canvas(16.4, 8.6, 8.2)
    ax.add_patch(FancyBboxPatch((3.8, 0.3), 9.4, 7.95, boxstyle='round,pad=0,rounding_size=0.2',
                                fc='white', ec=INK2, lw=1.0, zorder=0))
    ax.text(4.1, 7.98, T('servo_top: FPGA logic, one 100 MHz clock'), ha='left', va='top', fontsize=9,
            color=INK, weight='semibold')
    ax.text(4.1, 7.5, T('Artix-7 xc7a35t: 1813 LUTs, 1532 FFs, 4 DSP48E1; timing met at 100 MHz'), ha='left',
            va='top', fontsize=7.4, color=INK2)
    block(ax, 0.2, 0.9, 2.55, 6.0, T('DC motor\n+ encoder'),
          T('12 V DC motor\nR 2 Ω, L 1 mH\nKt = Ke = 0.05\n\nencoder: 1000 PPR\n(4000 counts/rev)\n'
            'Z once per rev\n\nmotor_model.vhd\n(simulation only)'), fc='white')
    yt, ht = 4.85, 1.7        # top row
    yb, hb = 0.75, 1.7        # bottom row
    block(ax, 4.2, yt, 2.6, ht, 'enc_input_filter', T('2-FF synchronizer\n8-clock glitch filter'))
    block(ax, 7.25, yt, 2.6, ht, 'quad_decoder', T('×4 decoding\npos (Z-referenced)\npos_raw, error flag'))
    block(ax, 10.3, yt, 2.6, ht, 'motion_estimator',
          T('pos, vel, acc\nvel: 16-sample diff.\nacc: 1/16 IIR filter'))
    block(ax, 7.25, 3.3, 2.6, 0.9, 'sample_tick  10 kHz')
    block(ax, 4.2, yb, 2.8, hb, 'pwm_gen', T('20 kHz, center-aligned\nPWM + DIR\nduty latched per period'))
    block(ax, 7.6, yb, 5.3, hb, 'cascade_controller',
          T('position → velocity → acceleration PID\none shared pid_core: 32×32 multiplier\n'
            '(4 DSP48E1), 33 clocks for all three loops'))
    my, by = yt + ht / 2, yb + hb / 2
    wire(ax, [(2.75, my), (4.2, my)], 'A, B, Z', (3.27, my + 0.08))
    wire(ax, [(6.8, my), (7.25, my)])
    wire(ax, [(9.85, my), (10.3, my)])
    wire(ax, [(9.85, 3.75), (10.75, 3.75), (10.75, yt)], 'tick', (9.95, 3.83), ha='left')
    wire(ax, [(12.3, yt), (12.3, yb + hb)], 'valid:\npos, vel, acc', (12.18, 2.95), ha='right', va='center')
    wire(ax, [(7.6, by), (7.0, by)], 'duty', (7.3, by + 0.08))
    wire(ax, [(4.2, by), (2.75, by)], 'PWM, DIR', (3.27, by + 0.08))
    wire(ax, [(14.05, by), (12.9, by)])
    ax.text(14.15, by, T('mode\npos_ref, vel_ref,\nacc_ref\n9 gains (Q16.16)'), ha='left', va='center',
            fontsize=7.4, color=INK, linespacing=1.3)
    wire(ax, [(12.9, my), (14.05, my)])
    ax.text(14.15, my, 'dbg_pos, dbg_vel,\ndbg_acc, dbg_duty,\nenc_error', ha='left', va='center',
            fontsize=7.4, color=INK, linespacing=1.3)
    save(fig, out, 'fig_block_diagram.png')


def sum_node(ax, x, y, r, signs=('+', '−'), where=('w', 's')):
    ax.add_patch(Circle((x, y), r, fc='white', ec=INK2, lw=1.0, zorder=3))
    off = {'w': (-r - 0.08, 0.2), 's': (-0.25, -r - 0.1), 'n': (-0.25, r + 0.08)}
    for s, p in zip(signs, where):
        dx, dy = off[p]
        ax.text(x + dx, y + dy, s, ha='center', va='center', fontsize=8, color=INK, zorder=4)


def fig_cascade_diagram(out):
    fig, ax = canvas(16.4, 6.3 if BARE else 7.6, 8.2)
    y, r, h, w = 3.9, 0.25, 1.5, 2.3
    if not BARE:
        ax.text(0.1, 7.5, 'Cascade: one pass of all three loops per 100 µs sample (mode 11)', ha='left',
                va='top', fontsize=9, color=INK, weight='semibold')
        ax.text(0.1, 7.05, 'Each PID adds its feed-forward input before the output clamp; D acts on the '
                'measurement.\nmode 10: vel_sp = vel_ref (position loop off) · mode 01: acc_sp = acc_ref · '
                'mode 00: duty = 0', ha='left', va='top', fontsize=7.4, color=INK2, linespacing=1.4)
    ax.text(0.1, y + 0.1, 'pos_ref', ha='left', va='bottom', fontsize=7.4, color=INK)
    wire(ax, [(0.1, y), (1.5 - r, y)])
    xs = (1.5, 6.0, 10.5)                       # summing junctions
    names = ('PID pos', 'PID vel', 'PID acc')
    bodies = ('Kp 1.5\nclamp ±VEL_MAX', 'Kp 5.0\nclamp ±ACC_MAX', 'Kp 0.2, Ki 0.01\nclamp ±DUTY_MAX')
    outs = ('vel_sp', 'acc_sp', 'duty')
    ffs = ('vel_ref (feed-forward)', 'acc_ref (feed-forward)', None)
    for k, (x, name, body, o, ff) in enumerate(zip(xs, names, bodies, outs, ffs)):
        sum_node(ax, x, y, r)
        bx = x + 0.65
        wire(ax, [(x + r, y), (bx, y)])
        block(ax, bx, y - h / 2, w, h, name, T(body))
        if ff:
            wire(ax, [(bx + w / 2, 5.75), (bx + w / 2, y + h / 2)], T(ff), (bx + w / 2, 5.8))
        x_next = xs[k + 1] - r if k < 2 else 14.2
        wire(ax, [(bx + w, y), (x_next, y)], o, ((bx + w + x_next) / 2, y + 0.08))
    block(ax, 14.2, y - h / 2, 2.1, h, 'DC motor', T('driven by pwm_gen\nthrough an ideal\nH-bridge'),
          name_size=8.8, body_size=7.2)
    eb = (11.9, 0.35, 4.4, 1.3)
    block(ax, *eb, T('encoder → quad_decoder'), '→ motion_estimator, 10 kHz')
    wire(ax, [(15.25, y - h / 2), (15.25, eb[1] + eb[3])], 'A, B, Z', (15.35, 2.4), ha='left', va='center')
    for yy, x, lab in ((1.35, xs[2], 'acc'), (1.0, xs[1], 'vel'), (0.65, xs[0], 'pos')):
        wire(ax, [(eb[0], yy), (x, yy), (x, y - r)], lab, (x + 0.12, 2.4), ha='left', va='center')
    save(fig, out, 'fig_cascade_diagram.png')


# --------------------------------------------------------------------- main
def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--csv', type=Path, required=True, help='closed-loop log (tb_servo_closed_loop LOG_FILE)')
    p.add_argument('--util', type=Path, help='Vivado report_utilization -hierarchical output')
    p.add_argument('--out', type=Path, required=True, help='output folder for the PNG files')
    p.add_argument('--lang', choices=('en', 'tr'), default='en', help='label language (tr implies --bare)')
    p.add_argument('--bare', action='store_true', help='no built-in titles (for captioned documents)')
    args = p.parse_args()
    global LANG, BARE
    LANG, BARE = args.lang, args.bare or args.lang == 'tr'
    setup_style()
    args.out.mkdir(parents=True, exist_ok=True)
    L = Log(args.csv)
    print(f'{args.csv}: {L.n} samples, {L.t_us[-1] / 1e3:.1f} ms simulated')
    m = fig_overview(L, args.out)
    print(f'  decoder: worst |dbg_pos - true angle| = {m["err"]:.3f} counts')
    m = fig_pos_step(L, args.out)
    print(f'  pos_step: inside +-4 from {m["settle_ms"]:.1f} ms, overshoot {m["overshoot"]:.0f} counts, '
          f'peak velocity {m["v_peak"]:.1f} rev/s')
    m = fig_vel_ramp(L, args.out)
    print(f'  vel_ramp: vel - vel_ref min/max/mean = {m["err_min"]:.0f}/{m["err_max"]:.0f}/{m["err_mean"]:.1f}, '
          f'mean acc {m["mean_acc"]:.0f}, worst |acc - 512| {m["worst_acc"]:.0f}')
    m = fig_vel_step(L, args.out)
    print(f'  vel_track: worst |vel - 512| over 200..300 ms = {m["worst"]:.0f} LSB')
    m = fig_z_track(L, args.out)
    print(f'  z_track: {m["resets"]} index resets')
    if args.util and args.util.exists():
        fig_utilization(args.util, args.out)
    else:
        print('  skipped fig_utilization.png (no utilization report; run vivado/run_vivado.ps1 first)')
    fig_block_diagram(args.out)
    fig_cascade_diagram(args.out)


if __name__ == '__main__':
    main()
