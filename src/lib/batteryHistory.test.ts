import { describe, expect, it } from "vitest";
import {
  batteryTrends,
  formatRemaining,
  mostUrgentTrend,
  recordBatterySample,
  type BatterySample,
} from "./batteryHistory";

const charging = { left: false, right: false, case: false };

function sample(at: number, left: number | null, right: number | null = null): BatterySample {
  return { at, left, right, case: null, charging: { ...charging } };
}

describe("recordBatterySample", () => {
  it("ignores an unchanged reading inside the same second", () => {
    const first = sample(10_000, 80, 70);
    const history = recordBatterySample([], first);
    expect(recordBatterySample(history, sample(10_500, 80, 70))).toBe(history);
  });

  it("keeps distinct readings and drops the oldest beyond the cap", () => {
    let history: BatterySample[] = [];
    for (let i = 0; i < 130; i++) {
      history = recordBatterySample(history, sample(i * 60_000, 100 - i % 100));
    }
    expect(history).toHaveLength(120);
    expect(history[0].at).toBe(10 * 60_000);
  });
});

describe("batteryTrends", () => {
  it("needs at least a minute of samples", () => {
    expect(batteryTrends([sample(0, 90), sample(30_000, 80)], 60_000).left).toBeNull();
  });

  it("estimates time to empty from a steady discharge", () => {
    const history = [
      sample(0, 100, 90),
      sample(30 * 60_000, 90, 80),
      sample(60 * 60_000, 80, 70),
    ];
    const trends = batteryTrends(history, 60 * 60_000);
    expect(trends.left?.perHour).toBe(-20);
    expect(trends.left?.minutesToEmpty).toBe(240);
    expect(trends.right?.minutesToEmpty).toBe(210);
  });

  it("does not estimate while charging", () => {
    const s = sample(0, 50);
    s.charging.left = true;
    const history = [s, sample(60 * 60_000, 90)];
    expect(batteryTrends(history, 60 * 60_000).left).toBeNull();
  });

  it("ignores a nearly flat level", () => {
    const history = [sample(0, 80), sample(60 * 60_000, 79)];
    expect(batteryTrends(history, 60 * 60_000).left).toBeNull();
  });

  it("picks the most urgent ring", () => {
    const trends = batteryTrends(
      [sample(0, 100, 40), sample(60 * 60_000, 80, 20)],
      60 * 60_000,
    );
    expect(mostUrgentTrend(trends)?.minutesToEmpty).toBe(60);
  });
});

describe("formatRemaining", () => {
  it("formats minutes and hours", () => {
    expect(formatRemaining(45)).toBe("45 min");
    expect(formatRemaining(130)).toBe("2 h 10 min");
    expect(formatRemaining(120)).toBe("2 h");
  });
});
