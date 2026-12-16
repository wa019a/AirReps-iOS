/**
 * Battery trend from live RACE readings over BLE. Pure data layer — no device traffic,
 * no storage: the hero keeps one sample per changed reading for the current session.
 */

export interface BatterySample {
  at: number;
  left: number | null;
  right: number | null;
  case: number | null;
  charging: { left: boolean | null; right: boolean | null; case: boolean | null };
}

export interface BatteryTrend {
  /** Percentage points per hour; negative while discharging. */
  perHour: number;
  /** Minutes until empty at the current rate, or null when charging / too flat. */
  minutesToEmpty: number | null;
  samples: number;
  spanMs: number;
}

export interface BatteryTrends {
  left: BatteryTrend | null;
  right: BatteryTrend | null;
  case: BatteryTrend | null;
}

const MAX_SAMPLES = 120;
const MIN_SPAN_MS = 60_000;
const MIN_RATE_PER_HOUR = 3;

type Key = keyof Pick<BatterySample, "left" | "right" | "case">;

const KEYS: Key[] = ["left", "right", "case"];

function sameLevels(a: BatterySample, b: BatterySample): boolean {
  return (
    a.left === b.left && a.right === b.right && a.case === b.case &&
    a.charging.left === b.charging.left &&
    a.charging.right === b.charging.right &&
    a.charging.case === b.charging.case
  );
}

/** Append a reading, ignoring duplicate levels inside the same second. Bounded in memory. */
export function recordBatterySample(
  history: readonly BatterySample[],
  sample: BatterySample,
): BatterySample[] {
  const last = history[history.length - 1];
  if (last && sample.at - last.at < 1000 && sameLevels(last, sample)) {
    return history as BatterySample[];
  }
  const next = [...history, sample];
  return next.length > MAX_SAMPLES ? next.slice(next.length - MAX_SAMPLES) : next;
}

/** Least-squares slope over the samples for one ring. */
function trendFor(
  history: readonly BatterySample[],
  key: Key,
  now: number,
): BatteryTrend | null {
  const points: Array<{ at: number; value: number }> = [];
  for (const s of history) {
    const value = s[key];
    if (value === null || s.charging[key] === true) continue;
    if (now - s.at > 6 * 60 * 60_000) continue;
    points.push({ at: s.at, value });
  }
  if (points.length < 2) return null;
  const spanMs = points[points.length - 1].at - points[0].at;
  if (spanMs < MIN_SPAN_MS) return null;

  const n = points.length;
  const meanAt = points.reduce((sum, p) => sum + p.at, 0) / n;
  const meanValue = points.reduce((sum, p) => sum + p.value, 0) / n;
  let covariance = 0;
  let variance = 0;
  for (const p of points) {
    const dt = p.at - meanAt;
    covariance += dt * (p.value - meanValue);
    variance += dt * dt;
  }
  if (variance === 0) return null;
  const perMs = covariance / variance;
  const perHour = perMs * 3_600_000;
  if (Math.abs(perHour) < MIN_RATE_PER_HOUR) return null;
  const last = points[points.length - 1];
  return {
    perHour: Math.round(perHour),
    minutesToEmpty:
      perMs < 0 && last.value > 0
        ? Math.round(-last.value / perMs / 60_000)
        : null,
    samples: n,
    spanMs,
  };
}

export function batteryTrends(
  history: readonly BatterySample[],
  now = Date.now(),
): BatteryTrends {
  const result = {} as BatteryTrends;
  for (const key of KEYS) result[key] = trendFor(history, key, now);
  return result;
}

/** The most urgent discharge estimate, for a single compact badge. */
export function mostUrgentTrend(trends: BatteryTrends): BatteryTrend | null {
  const usable = KEYS.map((key) => trends[key]).filter(
    (t): t is BatteryTrend => t !== null && t.minutesToEmpty !== null,
  );
  if (usable.length === 0) return null;
  return usable.reduce((worst, t) =>
    (t.minutesToEmpty ?? Infinity) < (worst.minutesToEmpty ?? Infinity) ? t : worst,
  );
}

export function formatRemaining(minutes: number): string {
  if (minutes < 60) return `${Math.max(1, minutes)} min`;
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  return rest === 0 ? `${hours} h` : `${hours} h ${rest} min`;
}
