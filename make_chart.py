"""Draw the question 1 chart for the README: hourly net for four zones."""
from pathlib import Path

import duckdb
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parent
ZONES = [(132, "JFK Airport", "#257de0"), (161, "Midtown Center", "#f47230"),
         (138, "LaGuardia Airport", "#00b894"), (236, "Upper East Side North", "#f2a600")]
INK, MUTED, GRID, BASE = "#191919", "#666666", "#e7e7e7", "#c2c2c2"


def main():
    con = duckdb.connect(str(ROOT / "taxi.duckdb"), read_only=True)
    plt.rcParams["font.family"] = ["Segoe UI", "DejaVu Sans"]
    fig, ax = plt.subplots(figsize=(10, 5.4), dpi=160)
    for zone_id, name, color in ZONES:
        rows = con.execute("SELECT hr, net FROM zone_hour WHERE zone_id = ? ORDER BY hr", [zone_id]).fetchall()
        hours, net = zip(*rows)
        ax.plot(hours, net, color=color, lw=2, solid_capstyle="round", solid_joinstyle="round", zorder=3)
        ax.plot(hours[-1], net[-1], "o", color=color, ms=8, mec="white", mew=1.5, zorder=4, clip_on=False)
        ax.annotate(name, (hours[-1], net[-1]), xytext=(10, 0), textcoords="offset points", va="center", color=INK, fontsize=10)
    ax.axhline(0, color=BASE, lw=1, zorder=2)
    ax.grid(axis="y", color=GRID, lw=0.8)
    ax.set_axisbelow(True)
    ax.set_xlim(0, 23)
    ax.set_xticks(range(0, 24, 3), ["12am", "3am", "6am", "9am", "12pm", "3pm", "6pm", "9pm"])
    ax.set_yticks(range(-300, 201, 100), ["−300", "−200", "−100", "0", "+100", "+200"])
    ax.tick_params(colors=MUTED, length=0, labelsize=9.5)
    for side in ax.spines.values():
        side.set_visible(False)
    fig.subplots_adjust(left=0.07, right=0.80, top=0.83, bottom=0.08)
    fig.text(0.02, 0.945, "Airports run short most of the day; Midtown flips from surplus to shortage",
             color=INK, fontsize=14, fontweight="bold")
    fig.text(0.02, 0.895, "Yellow taxi drop-offs minus pickups per hour, average day, October 2026. Below zero, more cars leave than arrive.",
             color=MUTED, fontsize=10)
    (ROOT / "output").mkdir(exist_ok=True)
    fig.savefig(ROOT / "output" / "q1_net_by_hour.png", facecolor="white")


if __name__ == "__main__":
    main()
