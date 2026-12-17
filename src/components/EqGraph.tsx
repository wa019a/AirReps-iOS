import { useEffect, useId, useMemo, useRef, useState, type PointerEvent as RPointerEvent } from "react";
import { computeFrequencyResponse, type EqBand } from "../lib/peq";
import { clamp, cx, formatHz } from "../util";

const F_MIN = 20;
const F_MAX = 20000;
const DB = 12;
const LOG_MIN = Math.log10(F_MIN);
const LOG_SPAN = Math.log10(F_MAX) - LOG_MIN;

const GRID_F = [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000];
const GRID_DB = [12, 6, 0, -6, -12];

function logFreqs(n: number): number[] {
  return Array.from({ length: n }, (_, i) => Math.pow(10, LOG_MIN + (LOG_SPAN * i) / (n - 1)));
}

function useWidth<T extends HTMLElement>() {
  const ref = useRef<T>(null);
  const [w, setW] = useState(0);
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const ro = new ResizeObserver(([e]) => setW(e.contentRect.width));
    ro.observe(el);
    setW(el.getBoundingClientRect().width);
    return () => ro.disconnect();
  }, []);
  return [ref, w] as const;
}

/** Interactive log-frequency response graph with draggable band nodes. */
export function EqGraph({
  bands,
  selected,
  onSelect,
  onBandChange,
  height = 300,
}: {
  bands: EqBand[];
  selected: number;
  onSelect: (i: number) => void;
  onBandChange: (i: number, patch: Partial<EqBand>) => void;
  height?: number;
}) {
  const gid = useId();
  const [wrapRef, width] = useWidth<HTMLDivElement>();
  const dragging = useRef<number | null>(null);
  const svgRef = useRef<SVGSVGElement>(null);

  const padL = 38;
  const padR = 14;
  const padT = 14;
  const padB = 26;
  const W = Math.max(width, 280);
  const plotW = W - padL - padR;
  const plotH = height - padT - padB;

  const xOf = (f: number) => padL + ((Math.log10(f) - LOG_MIN) / LOG_SPAN) * plotW;
  const yOf = (db: number) => padT + ((DB - clamp(db, -15, 15)) / (2 * DB)) * plotH;

  const freqs = useMemo(() => logFreqs(Math.max(120, Math.round(plotW / 4))), [plotW]);
  const total = useMemo(() => computeFrequencyResponse(bands, freqs), [bands, freqs]);
  const solo = useMemo(() => {
    const b = bands[selected];
    return b && b.enabled ? computeFrequencyResponse([b], freqs) : null;
  }, [bands, selected, freqs]);

  const path = (vals: number[]) =>
    vals.map((v, i) => `${i ? "L" : "M"}${xOf(freqs[i]).toFixed(1)},${yOf(v).toFixed(1)}`).join("");
  const curve = path(total);
  const zeroY = yOf(0);
  const area = `${curve}L${xOf(F_MAX).toFixed(1)},${zeroY}L${xOf(F_MIN).toFixed(1)},${zeroY}Z`;
  const soloPath = solo ? path(solo) : null;
  const soloArea = soloPath
    ? `${soloPath}L${xOf(F_MAX).toFixed(1)},${zeroY}L${xOf(F_MIN).toFixed(1)},${zeroY}Z`
    : null;

  const fromPointer = (e: RPointerEvent) => {
    const rect = svgRef.current!.getBoundingClientRect();
    const x = e.clientX - rect.left;
    const y = e.clientY - rect.top;
    const f = Math.pow(10, LOG_MIN + ((x - padL) / plotW) * LOG_SPAN);
    const db = DB - ((y - padT) / plotH) * 2 * DB;
    return { f: clamp(f, F_MIN, F_MAX), db: clamp(db, -DB, DB) };
  };

  const onMove = (e: RPointerEvent) => {
    const i = dragging.current;
    if (i === null) return;
    const { f, db } = fromPointer(e);
    const freq = f >= 1000 ? Math.round(f / 10) * 10 : f >= 100 ? Math.round(f) : Math.round(f * 2) / 2;
    onBandChange(i, { gain: Math.round(db * 2) / 2, freq: e.shiftKey ? bands[i].freq : freq });
  };

  return (
    <div ref={wrapRef} className="relative w-full select-none" style={{ height }}>
      {width > 0 && (
        <svg
          ref={svgRef}
          width={W}
          height={height}
          className="block touch-none"
          onPointerMove={onMove}
          onPointerUp={() => (dragging.current = null)}
          onPointerCancel={() => (dragging.current = null)}
          role="img"
          aria-label="Equalizer frequency response"
        >
          <defs>
            <linearGradient id={`${gid}-stroke`} x1="0" x2="1" y1="0" y2="0">
              <stop offset="0" stopColor="#18879b" />
              <stop offset="1" stopColor="#f74833" />
            </linearGradient>
            <linearGradient id={`${gid}-fill`} x1="0" x2="1" y1="0" y2="0">
              <stop offset="0" stopColor="#18879b" stopOpacity="0.16" />
              <stop offset="1" stopColor="#f74833" stopOpacity="0.16" />
            </linearGradient>
          </defs>

          {/* grid */}
          {GRID_DB.map((d) => (
            <g key={d}>
              <line
                x1={padL}
                x2={W - padR}
                y1={yOf(d)}
                y2={yOf(d)}
                stroke={d === 0 ? "rgba(255,255,255,0.16)" : "rgba(255,255,255,0.05)"}
                strokeDasharray={d === 0 ? undefined : "2 4"}
              />
              <text
                x={padL - 8}
                y={yOf(d) + 3.5}
                textAnchor="end"
                className="fill-ink-3 font-mono text-[10px]"
              >
                {d > 0 ? `+${d}` : d}
              </text>
            </g>
          ))}
          {GRID_F.map((f) => (
            <g key={f}>
              <line
                x1={xOf(f)}
                x2={xOf(f)}
                y1={padT}
                y2={padT + plotH}
                stroke="rgba(255,255,255,0.045)"
              />
              <text
                x={xOf(f)}
                y={height - 8}
                textAnchor={f === F_MIN ? "start" : f === F_MAX ? "end" : "middle"}
                className="fill-ink-3 font-mono text-[10px]"
              >
                {formatHz(f)}
              </text>
            </g>
          ))}

          {/* selected band contribution */}
          {soloArea && <path d={soloArea} fill="rgba(255,255,255,0.045)" />}
          {soloPath && (
            <path d={soloPath} fill="none" stroke="rgba(255,255,255,0.28)" strokeWidth={1} strokeDasharray="3 3" />
          )}

          {/* combined response */}
          <path d={area} fill={`url(#${gid}-fill)`} />
          <path
            d={curve}
            fill="none"
            stroke={`url(#${gid}-stroke)`}
            strokeWidth={2.5}
            strokeLinejoin="round"
            strokeLinecap="round"
          />

          {/* band nodes */}
          {bands.map((b, i) => {
            const cx_ = xOf(b.freq);
            const cy = yOf(b.gain);
            const sel = i === selected;
            return (
              <g
                key={i}
                className={cx("cursor-grab", !b.enabled && "opacity-35")}
                onPointerDown={(e) => {
                  e.preventDefault();
                  (e.currentTarget.ownerSVGElement ?? svgRef.current)?.setPointerCapture(e.pointerId);
                  dragging.current = i;
                  onSelect(i);
                }}
              >
                <circle cx={cx_} cy={cy} r={16} fill="transparent" />
                {sel && <circle cx={cx_} cy={cy} r={12} fill="rgba(248,74,50,0.16)" />}
                <circle
                  cx={cx_}
                  cy={cy}
                  r={sel ? 7.5 : 6}
                  fill={sel ? "#f74833" : "#1c1c1c"}
                  stroke={sel ? "#fff" : "rgba(255,255,255,0.6)"}
                  strokeWidth={1.5}
                />
                {sel && (
                  <text
                    x={cx_}
                    y={cy < padT + 24 ? cy + 24 : cy - 15}
                    textAnchor="middle"
                    className="fill-ink font-mono text-[10.5px]"
                  >
                    {formatHz(b.freq)} · {b.gain > 0 ? "+" : ""}
                    {b.gain.toFixed(1)}
                  </text>
                )}
              </g>
            );
          })}
        </svg>
      )}
    </div>
  );
}

/** Small static response thumbnail (preset cards, import preview). */
export function MiniCurve({
  bands,
  width = 112,
  height = 34,
  className,
}: {
  bands: EqBand[];
  width?: number;
  height?: number;
  className?: string;
}) {
  const gid = useId();
  const freqs = useMemo(() => logFreqs(48), []);
  const vals = useMemo(() => computeFrequencyResponse(bands, freqs), [bands, freqs]);
  const x = (i: number) => (i / (freqs.length - 1)) * width;
  const y = (v: number) => height / 2 - (clamp(v, -12, 12) / 12) * (height / 2 - 3);
  const d = vals.map((v, i) => `${i ? "L" : "M"}${x(i).toFixed(1)},${y(v).toFixed(1)}`).join("");
  return (
    <svg width={width} height={height} className={className} aria-hidden>
      <defs>
        <linearGradient id={gid} x1="0" x2="1">
          <stop offset="0" stopColor="#18879b" />
          <stop offset="1" stopColor="#f74833" />
        </linearGradient>
      </defs>
      <line x1={0} x2={width} y1={height / 2} y2={height / 2} stroke="rgba(255,255,255,0.1)" />
      <path d={d} fill="none" stroke={`url(#${gid})`} strokeWidth={1.75} strokeLinecap="round" />
    </svg>
  );
}

/** Custom vertical fader (-12..+12 dB) with keyboard support. */
export function VerticalFader({
  value,
  onChange,
  disabled,
  label,
  height = 150,
}: {
  value: number;
  onChange: (v: number) => void;
  disabled?: boolean;
  label: string;
  height?: number;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const drag = useRef(false);
  const toVal = (clientY: number) => {
    const r = ref.current!.getBoundingClientRect();
    const t = clamp((clientY - r.top) / r.height, 0, 1);
    return Math.round((DB - t * 2 * DB) * 2) / 2;
  };
  const pct = (DB - value) / (2 * DB);
  const zero = 0.5;
  const top = Math.min(pct, zero);
  const h = Math.abs(pct - zero);
  return (
    <div
      ref={ref}
      role="slider"
      tabIndex={disabled ? -1 : 0}
      aria-label={label}
      aria-valuemin={-DB}
      aria-valuemax={DB}
      aria-valuenow={value}
      aria-valuetext={`${value > 0 ? "+" : ""}${value.toFixed(1)} dB`}
      aria-orientation="vertical"
      aria-disabled={disabled || undefined}
      className={cx(
        "group relative mx-auto w-9 touch-none rounded-lg outline-none",
        disabled ? "opacity-35" : "cursor-ns-resize"
      )}
      style={{ height }}
      onPointerDown={(e) => {
        if (disabled) return;
        e.currentTarget.setPointerCapture(e.pointerId);
        drag.current = true;
        onChange(toVal(e.clientY));
      }}
      onPointerMove={(e) => drag.current && onChange(toVal(e.clientY))}
      onPointerUp={() => (drag.current = false)}
      onPointerCancel={() => (drag.current = false)}
      onDoubleClick={() => !disabled && onChange(0)}
      onKeyDown={(e) => {
        if (disabled) return;
        const step = e.shiftKey ? 2 : 0.5;
        let next: number | null = null;
        if (e.key === "ArrowUp" || e.key === "ArrowRight") next = value + step;
        else if (e.key === "ArrowDown" || e.key === "ArrowLeft") next = value - step;
        else if (e.key === "PageUp") next = value + 3;
        else if (e.key === "PageDown") next = value - 3;
        else if (e.key === "Home") next = DB;
        else if (e.key === "End") next = -DB;
        else if (e.key === "0") next = 0;
        if (next !== null) {
          e.preventDefault();
          onChange(clamp(next, -DB, DB));
        }
      }}
    >
      <div className="absolute inset-y-0 left-1/2 w-[4px] -translate-x-1/2 rounded-full bg-white/[0.07]" />
      <div className="absolute left-1/2 h-px w-4 -translate-x-1/2 bg-white/25" style={{ top: "50%" }} />
      <div
        className="absolute left-1/2 w-[4px] -translate-x-1/2 rounded-full"
        style={{
          top: `${top * 100}%`,
          height: `${h * 100}%`,
          background: value >= 0 ? "#f74833" : "#18879b",
        }}
      />
      <div
        className="absolute left-1/2 h-[12px] w-[26px] -translate-x-1/2 -translate-y-1/2 rounded-[5px] bg-[#f3f2ef] shadow-[0_2px_6px_rgba(0,0,0,0.55)] transition-shadow group-focus-visible:shadow-[0_0_0_3px_rgba(24,135,155,0.6)]"
        style={{ top: `${pct * 100}%` }}
      >
        <div className="mx-auto mt-[5px] h-px w-3 bg-black/25" />
      </div>
    </div>
  );
}
