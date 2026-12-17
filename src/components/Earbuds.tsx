import type { CSSProperties } from "react";
import { Zap } from "lucide-react";
import { cx } from "../util";

/**
 * Product imagery: real renders (PNG) for cases, crisp Apple-style vector glyphs
 * (SVG, tinted via CSS mask) for small inline icons and battery rings.
 */

export const BUD_IMAGES = {
  pro3: "./buds/airpods-pro-3.png",
  pro2: "./buds/airpods-pro-2.png",
  airpods4: "./buds/airpods-4.png",
  proGlyph: "./buds/airpods-pro.svg",
  maxGlyph: "./buds/airpods-max.svg",
  airpodsGlyph: "./buds/airpods.svg",
} as const;

/** Tint any monochrome SVG with `currentColor` (so black Apple glyphs read on dark UI). */
export function Glyph({
  src,
  width,
  height,
  className,
  style,
  label,
}: {
  src: string;
  width: number;
  height: number;
  className?: string;
  style?: CSSProperties;
  label?: string;
}) {
  const mask = `url("${src}") center / contain no-repeat`;
  return (
    <span
      role={label ? "img" : undefined}
      aria-label={label}
      aria-hidden={label ? undefined : true}
      className={cx("inline-block flex-none bg-current", className)}
      style={{ width, height, WebkitMask: mask, mask, ...style }}
    />
  );
}

/** One bud from the Apple-style AirPods Pro glyph pair (`airpods-pro.svg`). */
export function BudGlyph({
  side,
  size = 22,
  className,
}: {
  side: "L" | "R";
  size?: number;
  className?: string;
}) {
  const mask = `url("${BUD_IMAGES.proGlyph}") ${side === "L" ? "0%" : "100%"} 50% / 200% 100% no-repeat`;
  return (
    <span
      aria-hidden
      className={cx("inline-block flex-none bg-current", className)}
      style={{ width: size * (20 / 29), height: size, WebkitMask: mask, mask }}
    />
  );
}

/** SF-style charging case glyph (lid seam + status light). */
export function CaseGlyph({ size = 22, className }: { size?: number; className?: string }) {
  return (
    <svg
      viewBox="0 0 28 22"
      width={size * (28 / 22)}
      height={size}
      className={cx("flex-none", className)}
      aria-hidden
    >
      <rect x="1.5" y="1.5" width="25" height="19" rx="6.5" fill="none" stroke="currentColor" strokeWidth="2.2" />
      <path d="M2 8.2h24" stroke="currentColor" strokeWidth="1.6" />
      <circle cx="14" cy="13.4" r="1.4" fill="currentColor" />
    </svg>
  );
}

function isVector(src: string): boolean {
  return src.toLowerCase().endsWith(".svg");
}

/**
 * Real product render on a dark surface: soft spotlight behind, contact shadow below,
 * crisp drop shadow on the object. SVG sources fall back to a large light glyph.
 */
export function ProductRender({
  src,
  alt,
  size = 160,
  glow = true,
  className,
}: {
  src: string;
  alt: string;
  size?: number;
  glow?: boolean;
  className?: string;
}) {
  return (
    <div
      className={cx("relative isolate grid flex-none place-items-center", className)}
      style={{ width: size, height: size }}
    >
      {glow && (
        <>
          <span
            aria-hidden
            className="absolute inset-0 -z-10 rounded-full"
            style={{
              background:
                "radial-gradient(closest-side, rgb(255 255 255 / 0.15), rgb(24 135 155 / 0.10) 48%, rgb(248 74 50 / 0.05) 68%, transparent 100%)",
            }}
          />
          <span
            aria-hidden
            className="absolute -z-10 rounded-[50%]"
            style={{
              left: "18%",
              right: "18%",
              bottom: "13%",
              height: "9%",
              background: "radial-gradient(closest-side, rgb(0 0 0 / 0.65), transparent)",
              filter: "blur(3px)",
            }}
          />
        </>
      )}
      {isVector(src) ? (
        <Glyph src={src} label={alt} width={size * 0.62} height={size * 0.62} className="text-[#e9e9ec]" />
      ) : (
        <img
          src={src}
          alt={alt}
          width={size}
          height={size}
          draggable={false}
          className="size-full object-contain select-none"
          style={{
            filter: glow
              ? "drop-shadow(0 10px 18px rgb(0 0 0 / 0.5)) drop-shadow(0 1px 1px rgb(0 0 0 / 0.35))"
              : "drop-shadow(0 4px 8px rgb(0 0 0 / 0.45))",
          }}
        />
      )}
    </div>
  );
}

/** Battery level at or below which a part counts as low (also the ring's red tone). */
export const LOW_BATTERY_PERCENT = 20;

/** "just now", "4 min ago", "2 h ago" — or null when there is no reading timestamp. */
export function formatBatteryAge(updatedAt: number, now = Date.now()): string | null {
  if (!updatedAt) return null;
  const seconds = Math.max(0, Math.round((now - updatedAt) / 1000));
  if (seconds < 45) return "just now";
  const minutes = Math.max(1, Math.round(seconds / 60));
  if (minutes < 60) return `${minutes} min ago`;
  const hours = Math.floor(minutes / 60);
  return hours < 48 ? `${hours} h ago` : `${Math.floor(hours / 24)} d ago`;
}

/** iOS Batteries-widget style ring with a device glyph in the middle. */
export function BatteryRing({
  label,
  value,
  kind,
  size = 64,
  charging = null,
  stale = false,
}: {
  label: string;
  value: number | null;
  kind: "L" | "R" | "case" | "max";
  size?: number;
  /** true = charging, false = discharging, null = not reported. */
  charging?: boolean | null;
  /** Dim the arc when the reading may be out of date. */
  stale?: boolean;
}) {
  const stroke = 4.5;
  const r = (size - stroke) / 2;
  const c = 2 * Math.PI * r;
  const v = value ?? 0;
  const isCharging = value !== null && charging === true;
  const tone =
    value === null
      ? "#4a4a48"
      : isCharging
        ? "#5fcf8f"
        : v <= LOW_BATTERY_PERCENT
          ? "#f2555a"
          : v <= 35
            ? "#f0b44c"
            : "#5fcf8f";
  const bolt = Math.round(Math.max(16, size * 0.27));
  const title = `${label}: ${value === null ? "unknown" : `${v}%`}${isCharging ? ", charging" : ""}`;
  return (
    <div className="flex flex-col items-center gap-2" title={title}>
      <div className="relative grid place-items-center" style={{ width: size, height: size }}>
        <svg width={size} height={size} className="absolute inset-0 -rotate-90" aria-hidden>
          <circle cx={size / 2} cy={size / 2} r={r} fill="rgb(255 255 255 / 0.03)" stroke="rgb(255 255 255 / 0.08)" strokeWidth={stroke} />
          {value !== null && (
            <circle
              cx={size / 2}
              cy={size / 2}
              r={r}
              fill="none"
              stroke={tone}
              strokeWidth={stroke}
              strokeLinecap="round"
              strokeDasharray={`${(c * v) / 100} ${c}`}
              style={{
                opacity: stale ? 0.45 : 1,
                transition: "stroke-dasharray 700ms cubic-bezier(0.3,0.7,0.4,1), stroke 300ms, opacity 300ms",
              }}
            />
          )}
        </svg>
        <span className={cx("relative grid place-items-center", value === null ? "text-ink-3/60" : "text-ink")}>
          {kind === "case" ? (
            <CaseGlyph size={size * 0.3} />
          ) : kind === "max" ? (
            <Glyph src={BUD_IMAGES.maxGlyph} width={size * 0.44} height={size * 0.44} />
          ) : (
            <BudGlyph side={kind} size={size * 0.42} />
          )}
        </span>
        {isCharging && (
          <span
            aria-hidden
            className="absolute -top-0.5 -right-0.5 grid place-items-center rounded-full bg-ok text-canvas ring-[3px] ring-surface"
            style={{ width: bolt, height: bolt }}
          >
            <Zap size={Math.round(bolt * 0.62)} strokeWidth={2.4} fill="currentColor" />
          </span>
        )}
      </div>
      <div className="text-center leading-none">
        <div className={cx("font-mono text-[15px] font-medium tabular-nums", isCharging && "text-[#8fe3b2]")}>
          {value === null ? "—" : v}
          {value !== null && <span className="text-[10.5px] text-ink-3">%</span>}
          <span className="sr-only">{value === null ? " unknown" : isCharging ? " charging" : ""}</span>
        </div>
        <div className="eyebrow mt-1.5 !text-[10px]">{label}</div>
      </div>
    </div>
  );
}

/** Large hero render used on the onboarding screen. */
export function HeroBuds({ src = BUD_IMAGES.pro3, size = 300 }: { src?: string; size?: number }) {
  return (
    <div className="relative grid place-items-center" style={{ width: size, height: size }}>
      <div
        aria-hidden
        className="absolute inset-[8%] rounded-full opacity-55 blur-3xl"
        style={{ background: "linear-gradient(135deg, #18879b, #f74833)" }}
      />
      <div aria-hidden className="absolute inset-[14%] rounded-full border border-white/10" />
      <div aria-hidden className="absolute inset-[2%] rounded-full border border-white/[0.04]" />
      <ProductRender src={src} alt="AirPods Pro 3 charging case" size={size * 0.86} />
    </div>
  );
}
