/*
 * Native UI host bridge. React stays the backend: it owns the session, RACE protocol and
 * BLE transport. A SwiftUI frontend drives it through window.__airrepsNative and receives
 * snapshots through webkit.messageHandlers.nativeUI.
 */
import { useEffect, useRef, useState } from "react";
import { describeSession } from "../deviceView";
import {
  HUILIAN_EQ_PRESET_NAMES,
  type HuilianNoiseMode,
  type HuilianSettings,
  type HuilianSpatialMode,
} from "../lib/huilian";
import { HR_EQ_PRESETS, type HrAncMode, type HrSettings } from "../lib/hr";
import {
  CURATED_PRESETS,
  createDefaultBands,
  decodeEqImport,
  encodeEqShareCode,
  type EqBand,
} from "../lib/peq";
import type { FindMeTarget, YfyDevice, YfySettings } from "../lib/yfy";
import { dumpFlashRegion, getDumpPresetsForDevice } from "../lib/dumper";
import { SUPPORTED_MODELS } from "../lib/models";
import { toHex } from "../lib/race";
import {
  captureYfySettingsBackup,
  parseSettingsBackup,
  restoreYfySettingsBackup,
  serializeSettingsBackup,
} from "../lib/settingsBackup";
import { asHl, asHr, asYfy, useSession, type Session } from "../session";

/** Shared ANC vocabulary across chipsets; Huilian's "wind" is normalised to "off". */
export type NativeAncMode = "off" | "anc" | "transparency" | "adaptive";

export type NativeControlValue = boolean | number | string;

export interface NativeControl {
  value: NativeControlValue;
  supported: boolean;
}

export interface NativeEqPreset {
  id: number;
  label: string;
}

export interface NativeEqBand {
  freq: number;
  gain: number;
  q: number;
  type: string;
  enabled: boolean;
}

/** The parametric EQ editor state (YFY only), mirrored from the web's localStorage store. */
export interface NativeEqEditor {
  name: string;
  bands: NativeEqBand[];
  presets: Array<{ id: string; name: string; description: string; gains: number[] }>;
}

const EQ_STORE_KEY = "airreps.eq.v1";

function bytesToBase64(bytes: Uint8Array): string {
  let binary = "";
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunkSize));
  }
  return btoa(binary);
}

function loadEqStore(): { name: string; bands: EqBand[] } {
  if (typeof localStorage !== "undefined") {
    try {
      const raw = localStorage.getItem(EQ_STORE_KEY);
      if (raw) {
        const parsed = JSON.parse(raw) as { name?: string; bands?: EqBand[] };
        if (Array.isArray(parsed.bands) && parsed.bands.length === 10) {
          return { name: parsed.name ?? "Custom", bands: parsed.bands };
        }
      }
    } catch {
      // Corrupt store: fall through to defaults.
    }
  }
  return { name: "Custom", bands: createDefaultBands() };
}

function persistEqStore(store: { name: string; bands: EqBand[] }): void {
  if (typeof localStorage === "undefined") return;
  localStorage.setItem(EQ_STORE_KEY, JSON.stringify(store));
}

/** Apply one YFY control and return the resulting settings snapshot. */
async function applyYfyControl(
  yfy: YfyDevice,
  settings: YfySettings,
  key: string,
  value: { boolValue?: boolean; numValue?: number; strValue?: string },
): Promise<YfySettings> {
  const { boolValue: b, numValue: n, strValue: str } = value;
  switch (key) {
    case "popupEnabled": {
      const result = await yfy.setPopup(b!);
      return result.settings;
    }
    case "caseChime":
      return yfy.setCaseChime(b!);
    case "inEarDetection":
      return yfy.setInEarDetection(b!);
    case "heySiri":
      return yfy.setHeySiri(b!);
    case "gameMode":
      return yfy.setGameMode(b!);
    case "windNoiseReduction":
      return yfy.setWindNoiseReduction(b!);
    case "windSensitivity":
      return yfy.setWindSensitivity(n!);
    case "conversationAwareness":
      return yfy.setConversationAwareness(b!);
    case "touchWhileWorn":
      return yfy.setTouchWhileWorn(b!);
    case "adaptiveAnc":
      return yfy.setAdaptiveAnc(b!);
    case "vividTransparency":
      return yfy.setVividTransparency(b!);
    case "headTracking":
      return yfy.setHeadTracking(str as YfySettings["headTracking"]);
    case "headGestures":
      return yfy.setHeadGestures(b!, settings.headGesturesRaw);
    case "pressSensitivityL":
      return yfy.setPressSensitivity("L", n!);
    case "pressSensitivityR":
      return yfy.setPressSensitivity("R", n!);
    case "inEarSensitivityL":
      return yfy.setInEarSensitivity("L", n!);
    case "inEarSensitivityR":
      return yfy.setInEarSensitivity("R", n!);
    case "pressSpeed":
      return yfy.setPressTiming(n!, settings.holdDuration);
    case "holdDuration":
      return yfy.setPressTiming(settings.pressSpeed, n!);
    case "endCall":
      return yfy.setEndCall(n as YfySettings["endCall"]);
    case "ancFilter":
      return yfy.setAncFilter(n as 1 | 2 | 3);
    default:
      throw new Error(`"${key}" is not supported on this chipset.`);
  }
}

export interface NativeSnapshot {
  ready: true;
  connecting: string | null;
  connected: boolean;
  kind: string | null;
  chipset: string | null;
  chipLabel: string | null;
  modelName: string | null;
  firmware: string | null;
  sdk: string | null;
  mac: string | null;
  anc: {
    mode: NativeAncMode | null;
    supported: boolean;
    adaptiveSupported: boolean;
  } | null;
  /** YFY only: which ANC filter (setting 9) label set applies. */
  ancSceneKind: "air" | "deep" | null;
  controls: Record<string, NativeControl> | null;
  eq: { presets: NativeEqPreset[]; current: number | null } | null;
  eqEditor: NativeEqEditor | null;
  identity: {
    btName: string | null;
    nameMismatch: boolean;
    serial: string | null;
    serialLeft: string | null;
    serialRight: string | null;
  } | null;
  dumpPresets: Array<{
    id: string;
    label: string;
    description: string;
    startAddr: number;
    length: number;
  }> | null;
  battery: {
    left: number | null;
    right: number | null;
    case: number | null;
    hasLR: boolean;
    primary: number | null;
    partner: number | null;
  } | null;
  batteryCharging: {
    left: boolean | null;
    right: boolean | null;
    case: boolean | null;
  } | null;
  batteryUpdatedAt: number;
  connectError: string | null;
  connectFailure: string | null;
  logs: Array<{ ts: number; dir: string; cmd: number; hex: string }>;
  toasts: Array<{ id: number; tone: string; title: string; body?: string }>;
  pending: Record<string, boolean>;
  fotaLock: boolean;
  tab: string;
}

export interface NativeApi {
  version: number;
  /** Generic dispatcher used by the native side: call(name, [args...]). */
  call(name: string, args?: unknown[]): Promise<unknown>;
  getSnapshot(): NativeSnapshot;
  connect(kind: "filtered" | "all" | "demo"): Promise<void>;
  disconnect(): Promise<void>;
  refreshBattery(): Promise<void>;
  findBuds(enable: boolean, target?: FindMeTarget, blink?: boolean): Promise<void>;
  setAncMode(mode: NativeAncMode): Promise<void>;
  setEqPreset(id: number): Promise<void>;
  setControl(key: string, value: NativeControlValue): Promise<void>;
  setEqBands(gains: number[]): Promise<void>;
  setEqPreview(gains: number[]): Promise<void>;
  saveEqSlot(slot: number): Promise<void>;
  exportEqShareCode(): Promise<string>;
  importEqShareCode(code: string): Promise<{ name: string }>;
  setBluetoothName(name: string): Promise<void>;
  setSerial(which: "case" | "left" | "right", value: string): Promise<void>;
  readNvkey(key: number): Promise<string | null>;
  writeNvkey(key: number, hex: string, relay: boolean): Promise<{ ok: boolean; partner: string }>;
  dumpFlash(startAddr: number, length: number): Promise<string>;
  abortDump(): void;
  getModels(): Promise<Array<{ id: string; name: string; category: string; chipset: string; chipLabel: string; status: string }>>;
  exportSettingsBackup(): Promise<string>;
  restoreSettingsBackup(json: string): Promise<{ restored: number; unchanged: number; skipped: number }>;
  clearLogs(): void;
  dismissToast(id: number): void;
}

declare global {
  interface Window {
    __airrepsNative?: NativeApi;
  }
}

function infoOf(s: Session | null): Record<string, unknown> {
  if (!s || !("info" in s)) return {};
  return s.info as unknown as Record<string, unknown>;
}

function ancOf(s: Session | null): NativeSnapshot["anc"] {
  if (!s) return null;
  if (s.chipset === "yfy") {
    return { mode: s.settings.ancMode, supported: true, adaptiveSupported: true };
  }
  if (s.chipset === "huilian") {
    const mode = s.settings.noiseMode === "wind" ? "off" : s.settings.noiseMode;
    return {
      mode,
      supported: s.info.supportsAnc,
      adaptiveSupported: s.info.supportsAdaptive,
    };
  }
  if (s.chipset === "hr") {
    return { mode: s.settings.ancMode, supported: s.info.supportsAnc, adaptiveSupported: true };
  }
  return null;
}

/** Current value + writability of every control the native UI shows, keyed by WebMCP control names. */
function controlsOf(s: Session | null): NativeSnapshot["controls"] {
  if (!s) return null;
  const bool_ = (value: boolean, supported = true): NativeControl => ({ value, supported });
  const num = (value: number, supported = true): NativeControl => ({ value, supported });
  const str = (value: string, supported = true): NativeControl => ({ value, supported });

  if (s.chipset === "yfy") {
    const y = s.settings;
    return {
      popupEnabled: bool_(y.popupEnabled),
      caseChime: bool_(y.caseChime, y.caseChimeSupported),
      inEarDetection: bool_(y.inEarDetection, y.inEarDetectionSupported),
      heySiri: bool_(y.heySiri, y.heySiriSupported),
      gameMode: bool_(y.gameMode, y.gameModeSupported),
      windNoiseReduction: bool_(y.windNoiseReduction, y.windNoiseSupported),
      windSensitivity: num(y.windSensitivity, y.windSensitivitySupported),
      conversationAwareness: bool_(y.conversationAwareness, y.conversationAwarenessSupported),
      touchWhileWorn: bool_(y.touchWhileWorn, y.touchWhileWornSupported),
      adaptiveAnc: bool_(y.adaptiveAnc, y.adaptiveAncSupported),
      vividTransparency: bool_(y.vividTransparency, y.vividTransparencySupported),
      headTracking: str(y.headTracking, y.headTrackingSupported),
      headGestures: bool_(y.headGestures, y.headGesturesSupported),
      pressSensitivityL: num(y.pressSensitivityL, y.pressSensitivitySupported),
      pressSensitivityR: num(y.pressSensitivityR, y.pressSensitivitySupported),
      inEarSensitivityL: num(y.inEarSensitivityL, y.inEarSensitivitySupported),
      inEarSensitivityR: num(y.inEarSensitivityR, y.inEarSensitivitySupported),
      pressSpeed: num(y.pressSpeed, y.pressTimingSupported),
      holdDuration: num(y.holdDuration, y.pressTimingSupported),
      endCall: num(y.endCall, y.endCallSupported),
      ancFilter: num(y.ancFilter),
    };
  }
  if (s.chipset === "huilian") {
    const i = s.info;
    return {
      popupEnabled: bool_(s.settings.popupEnabled),
      inEarDetection: bool_(s.settings.inEarDetection),
      heySiri: bool_(s.settings.voiceWake),
      gameMode: bool_(s.settings.gameMode),
      conversationAwareness: bool_(s.settings.conversationAwareness),
      headTracking: str(s.settings.spatialMode, i.supportsSpatial),
    };
  }
  if (s.chipset === "hr") {
    const i = s.info;
    return {
      popupEnabled: bool_(s.settings.popupEnabled),
      inEarDetection: bool_(s.settings.inEarDetection),
      heySiri: bool_(s.settings.voiceWake),
      gameMode: bool_(s.settings.gameMode),
      conversationAwareness: bool_(
        s.settings.conversationAwareness,
        i.supportsConversationAwareness,
      ),
      headGestures: bool_(s.settings.headGestures, i.supportsHeadGestures),
      pressSensitivityL: num(s.settings.pressSensitivityLeft),
      pressSensitivityR: num(s.settings.pressSensitivityRight),
    };
  }
  return null;
}

function identityOf(s: Session | null): NativeSnapshot["identity"] {
  if (!s) return null;
  const info = infoOf(s);
  const text = (key: string): string | null => {
    const value = info[key];
    return typeof value === "string" && value.length > 0 ? value : null;
  };
  return {
    btName: text("bluetoothName"),
    nameMismatch: info.nameMismatch === true,
    serial: text("serial"),
    serialLeft: text("serialLeft"),
    serialRight: text("serialRight"),
  };
}

function eqOf(s: Session | null): NativeSnapshot["eq"] {
  if (!s) return null;
  if (s.chipset === "yfy") {
    const count = s.settings.eqPresetCount ?? 0;
    const presets = Array.from({ length: count }, (_, i) => ({
      id: i,
      label: i === 0 ? "Default" : `Preset ${i}`,
    }));
    return { presets, current: s.settings.eqPresetIndex };
  }
  if (s.chipset === "huilian") {
    const presets = Object.entries(HUILIAN_EQ_PRESET_NAMES)
      .filter(([id, label]) => Number(id) !== 170 && label !== "Reserved")
      .map(([id, label]) => ({ id: Number(id), label }));
    return { presets, current: null };
  }
  if (s.chipset === "hr") {
    const presets = HR_EQ_PRESETS.map((p) => ({ id: p.id, label: p.label }));
    return { presets, current: s.settings.eqPreset <= 5 ? s.settings.eqPreset : null };
  }
  return null;
}

function snapshot(
  api: ReturnType<typeof useSession>,
  eqEditor: { name: string; bands: EqBand[] },
): NativeSnapshot {
  const {
    session,
    connecting,
    connectError,
    connectFailure,
    logs,
    toasts,
    pending,
    fotaLock,
    tab,
  } = api;
  const view = session ? describeSession(session) : null;
  const info = infoOf(session);
  return {
    ready: true,
    connecting,
    connected: session !== null,
    kind: session?.kind ?? null,
    chipset: session?.chipset ?? null,
    chipLabel: view?.chipLabel ?? null,
    modelName: view?.modelName ?? null,
    firmware: view?.firmware ?? null,
    sdk: view?.sdk ?? null,
    mac: view?.mac ?? null,
    anc: ancOf(session),
    ancSceneKind:
      session?.chipset === "yfy"
        ? session.yfy.capabilities?.isAb157xAncScene
          ? "air"
          : "deep"
        : null,
    controls: controlsOf(session),
    eq: eqOf(session),
    eqEditor:
      session?.chipset === "yfy"
        ? {
            name: eqEditor.name,
            bands: eqEditor.bands,
            presets: CURATED_PRESETS.map((preset) => ({
              id: preset.id,
              name: preset.name,
              description: preset.description,
              gains: preset.gains,
            })),
          }
        : null,
    identity: identityOf(session),
    dumpPresets:
      session?.chipset === "yfy"
        ? getDumpPresetsForDevice(
            [
              session.info.sdkVersion ?? "",
              session.info.fotaModule ?? "",
              session.info.fotaCompany ?? "",
              ...session.info.buildInfo,
            ].join(" "),
            session.info.firmwareVersion,
          )
        : null,
    battery: view?.battery ?? null,
    batteryCharging: (info.batteryCharging as NativeSnapshot["batteryCharging"]) ?? null,
    batteryUpdatedAt: typeof info.batteryUpdatedAt === "number" ? info.batteryUpdatedAt : 0,
    connectError,
    connectFailure: connectFailure?.reason ?? null,
    logs: logs.slice(-100).map((l) => ({ ts: l.ts, dir: l.dir, cmd: l.cmd, hex: l.hex })),
    toasts,
    pending,
    fotaLock,
    tab,
  };
}

/** Send a message to Swift. No-op in a normal browser (unit tests, dev server). */
function postToNative(type: string, payload?: unknown): void {  const host = (
    window as unknown as {
      webkit?: { messageHandlers?: Record<string, { postMessage(v: unknown): void }> };
    }
  ).webkit?.messageHandlers?.nativeUI;
  if (!host) return;
  try {
    host.postMessage(payload === undefined ? { type } : { type, payload });
  } catch {
    // A torn-down WKWebView can reject posts; snapshots are best-effort.
  }
}

/** Abort handle for the running flash dump, if any. */
let dumpAbort: AbortController | null = null;

export function NativeHostBridge() {
  const sessionApi = useSession();
  const apiRef = useRef(sessionApi);
  apiRef.current = sessionApi;
  const [eqEditor, setEqEditor] = useState(loadEqStore);
  const eqEditorRef = useRef(eqEditor);
  eqEditorRef.current = eqEditor;

  const updateEqStore = (store: { name: string; bands: EqBand[] }) => {
    persistEqStore(store);
    setEqEditor(store);
  };

  useEffect(() => {
    const api: NativeApi = {
      version: 1,
      call: (name, args = []) => {
        const target = window.__airrepsNative as unknown as
          | Record<string, (...values: unknown[]) => unknown>
          | undefined;
        const fn = target?.[name];
        if (!target || typeof fn !== "function") {
          return Promise.reject(new Error(`Unknown native command: ${name}`));
        }
        return Promise.resolve(fn.apply(target, args));
      },
      getSnapshot: () => snapshot(apiRef.current, eqEditorRef.current),
      connect: (kind) => {
        const s = apiRef.current;
        if (kind === "demo") return s.connect("demo");
        return s.connect("webbluetooth", { bleScan: kind === "all" ? "all" : "filtered" });
      },
      disconnect: () => apiRef.current.disconnect(),
      refreshBattery: () => apiRef.current.refreshBattery(),
      findBuds: (enable, target = "both", blink = false) =>
        apiRef.current
          .act("findme", (s) => asYfy(s).yfy.triggerFindMe(enable, target, blink))
          .then(() => undefined),
      setAncMode: (mode) => {
        const s = apiRef.current;
        return s
          .act("ancMode", async (session) => {
            if (session.chipset === "yfy") {
              const next = await asYfy(session).yfy.setAncMode(mode);
              s.setSettings(next);
            } else if (session.chipset === "huilian") {
              const hlMode = (mode === "off" ? "wind" : mode) as HuilianNoiseMode;
              await asHl(session).hl.setNoiseMode(hlMode);
              s.patchHlSettings({ noiseMode: hlMode });
            } else if (session.chipset === "hr") {
              const confirmed = await asHr(session).hr.setAncModeChecked(mode as HrAncMode);
              s.patchHrSettings({ ancMode: confirmed });
            } else {
              throw new Error("Noise control is not supported on this chipset.");
            }
          })
          .then(() => undefined);
      },
      setEqPreset: (id) => {
        const s = apiRef.current;
        return s
          .act("eqPreset", async (session) => {
            if (session.chipset === "yfy") {
              const next = await asYfy(session).yfy.setEqPreset(id);
              s.setSettings(next);
            } else if (session.chipset === "huilian") {
              await asHl(session).hl.selectEqPreset(id);
            } else if (session.chipset === "hr") {
              await asHr(session).hr.setEqPreset(id);
              s.patchHrSettings({ eqPreset: id });
            } else {
              throw new Error("EQ presets are not supported on this chipset.");
            }
          })
          .then(() => undefined);
      },
      setControl: (key, value) => {
        const s = apiRef.current;
        const boolValue = typeof value === "boolean" ? value : undefined;
        const numValue = typeof value === "number" ? value : undefined;
        const strValue = typeof value === "string" ? value : undefined;
        return s
          .act("control", async (session) => {
            if (session.chipset === "yfy") {
              const yfy = asYfy(session).yfy;
              const next = await applyYfyControl(yfy, session.settings, key, {
                boolValue,
                numValue,
                strValue,
              });
              s.setSettings(next);
            } else if (session.chipset === "huilian") {
              const hl = asHl(session).hl;
              const patch: Partial<HuilianSettings> = {};
              if (key === "popupEnabled" && boolValue !== undefined) {
                await hl.setPopup(boolValue);
                patch.popupEnabled = boolValue;
              } else if (key === "inEarDetection" && boolValue !== undefined) {
                await hl.setInEar(boolValue);
                patch.inEarDetection = boolValue;
              } else if (key === "heySiri" && boolValue !== undefined) {
                await hl.setVoiceWake(boolValue);
                patch.voiceWake = boolValue;
              } else if (key === "gameMode" && boolValue !== undefined) {
                await hl.setGameMode(boolValue);
                patch.gameMode = boolValue;
              } else if (key === "conversationAwareness" && boolValue !== undefined) {
                await hl.setConversationAwareness(boolValue);
                patch.conversationAwareness = boolValue;
              } else if (key === "headTracking" && strValue !== undefined) {
                await hl.setSpatialMode(strValue as HuilianSpatialMode);
                patch.spatialMode = strValue as HuilianSpatialMode;
              } else {
                throw new Error(`"${key}" is not supported on this chipset.`);
              }
              s.patchHlSettings(patch);
            } else if (session.chipset === "hr") {
              const hr = asHr(session).hr;
              const patch: Partial<HrSettings> = {};
              if (key === "popupEnabled" && boolValue !== undefined) {
                await hr.setPopup(boolValue);
                patch.popupEnabled = boolValue;
              } else if (key === "inEarDetection" && boolValue !== undefined) {
                await hr.setInEarDetection(boolValue);
                patch.inEarDetection = boolValue;
              } else if (key === "heySiri" && boolValue !== undefined) {
                await hr.setVoiceWake(boolValue);
                patch.voiceWake = boolValue;
              } else if (key === "gameMode" && boolValue !== undefined) {
                await hr.setGameMode(boolValue);
                patch.gameMode = boolValue;
              } else if (key === "conversationAwareness" && boolValue !== undefined) {
                await hr.setConversationAwareness(boolValue);
                patch.conversationAwareness = boolValue;
              } else if (key === "headGestures" && boolValue !== undefined) {
                await hr.setHeadGestures(boolValue);
                patch.headGestures = boolValue;
              } else if (
                (key === "pressSensitivityL" || key === "pressSensitivityR") &&
                numValue !== undefined
              ) {
                const left = key === "pressSensitivityL" ? numValue : session.settings.pressSensitivityLeft;
                const right = key === "pressSensitivityR" ? numValue : session.settings.pressSensitivityRight;
                await hr.setPressSensitivity(left, right);
                patch.pressSensitivityLeft = left;
                patch.pressSensitivityRight = right;
              } else {
                throw new Error(`"${key}" is not supported on this chipset.`);
              }
              s.patchHrSettings(patch);
            } else {
              throw new Error(`"${key}" is not supported on this chipset.`);
            }
          })
          .then(() => undefined);
      },
      clearLogs: () => apiRef.current.clearLogs(),
      dismissToast: (id) => apiRef.current.dismissToast(id),
      setEqBands: (gains) => {
        const store = eqEditorRef.current;
        const bands = store.bands.map((band, index) => ({
          ...band,
          gain: Math.max(-12, Math.min(12, gains[index] ?? band.gain)),
        }));
        const next = { ...store, bands };
        updateEqStore(next);
        const session = apiRef.current.session;
        if (session?.chipset !== "yfy") return Promise.resolve();
        return apiRef.current
          .act("eqLive", (s) => asYfy(s).peq.applyRealtime(bands), { quiet: true })
          .then(() => undefined);
      },
      setEqPreview: (gains) => {
        // Like setEqBands, but the stored curve keeps: the hearing test's flat curve and the Personal Tuning
        // layer play through this, so the user's saved EQ is never overwritten by a temporary one. The clamp is
        // the buds' own gain limit (AirohaPEQ.gainRange in RaceKit), not a curve-shaping choice.
        const s = apiRef.current;
        const store = eqEditorRef.current;
        if (s.session?.chipset !== "yfy") return Promise.resolve();
        const bands = store.bands.map((band, index) => ({
          ...band,
          gain: Math.max(-12, Math.min(12, gains[index] ?? band.gain)),
        }));
        return s
          .act("eqLive", (session) => asYfy(session).peq.applyRealtime(bands), { quiet: true })
          .then(() => undefined);
      },
      saveEqSlot: (slot) => {
        const s = apiRef.current;
        return s
          .act(
            "eqSlot",
            (session) => {
              if (session.chipset !== "yfy") {
                throw new Error("Custom EQ slots need a TigerBuilder / Airoha (YFY) connection.");
              }
              return asYfy(session).peq.saveCustomSlotDetailed(slot, eqEditorRef.current.bands);
            },
            { errorTitle: `Saving slot ${slot} failed` },
          )
          .then(() => undefined);
      },
      exportEqShareCode: () =>
        Promise.resolve(encodeEqShareCode(eqEditorRef.current.bands, eqEditorRef.current.name)),
      importEqShareCode: (code) => {
        const decoded = decodeEqImport(code);
        const full = createDefaultBands().map((def, index) =>
          decoded.bands[index] ?? {
            ...def,
            gain: 0,
            enabled: decoded.format === "autoeq" ? false : def.enabled,
          },
        );
        updateEqStore({ name: decoded.name, bands: full });
        return Promise.resolve({ name: decoded.name });
      },
      setBluetoothName: (name) => {
        const s = apiRef.current;
        const trimmed = name.trim();
        const utf8Bytes = new TextEncoder().encode(trimmed).length;
        if (!trimmed || utf8Bytes > 32) {
          return Promise.reject(new Error("Name must be 1–32 UTF-8 bytes."));
        }
        return s
          .act("btName", async (session) => {
            if (session.chipset === "yfy") {
              await asYfy(session).yfy.setBluetoothName(trimmed);
              s.patchInfo({ bluetoothName: trimmed, nameMismatch: false });
            } else if (session.chipset === "huilian") {
              await asHl(session).hl.setBluetoothName(trimmed);
              s.patchHlInfo({ bluetoothName: trimmed });
            } else if (session.chipset === "hr") {
              const readBack = await asHr(session).hr.setBluetoothName(trimmed);
              s.patchHrInfo({ bluetoothName: readBack || trimmed });
            } else {
              throw new Error("Bluetooth name writes are not supported on this chipset.");
            }
          })
          .then(() => undefined);
      },
      readNvkey: (key) => {
        const s = apiRef.current;
        return s
          .act(
            "nvRead",
            (session) => {
              if (session.chipset !== "yfy") {
                throw new Error("The NVKEY inspector needs a TigerBuilder / Airoha (YFY) connection.");
              }
              return asYfy(session).yfy.readCustomNvkey(key);
            },
            { errorTitle: `Read 0x${key.toString(16).padStart(4, "0").toUpperCase()} failed` },
          )
          .then((bytes) => (bytes ? toHex(bytes as Uint8Array) : null));
      },
      writeNvkey: (key, hex, relay) => {
        const s = apiRef.current;
        const clean = hex.replace(/^0x/i, "").replace(/[^0-9a-f]/gi, "");
        if (clean.length % 2 !== 0) {
          return Promise.reject(new Error("Hex value must have an even number of digits."));
        }
        const bytes = new Uint8Array(clean.length / 2);
        for (let i = 0; i < bytes.length; i += 1) {
          bytes[i] = parseInt(clean.slice(i * 2, i * 2 + 2), 16);
        }
        return s
          .act(
            "nvWrite",
            (session) => {
              if (session.chipset !== "yfy") {
                throw new Error("NVKEY writes need a TigerBuilder / Airoha (YFY) connection.");
              }
              return asYfy(session).yfy.writeCustomNvkey(key, bytes, relay);
            },
            { errorTitle: `Write 0x${key.toString(16).padStart(4, "0").toUpperCase()} failed` },
          )
          .then((result) => {
            const res = result as { ok: boolean; partner?: string } | undefined;
            return { ok: res?.ok ?? false, partner: res?.partner ?? "no-partner" };
          });
      },
      dumpFlash: (startAddr, length) => {
        const s = apiRef.current;
        const controller = new AbortController();
        dumpAbort = controller;
        return s
          .act(
            "dump",
            (session) => {
              if (session.chipset !== "yfy") {
                throw new Error("The flash dumper needs a TigerBuilder / Airoha (YFY) connection.");
              }
              return dumpFlashRegion(asYfy(session).race, startAddr, length, {
                signal: controller.signal,
                onProgress: (progress) => postToNative("dumpProgress", progress),
              });
            },
            { errorTitle: "Flash dump failed" },
          )
          .then((bytes) => {
            if (dumpAbort === controller) dumpAbort = null;
            return bytesToBase64(bytes as Uint8Array);
          })
          .catch((error) => {
            if (dumpAbort === controller) dumpAbort = null;
            throw error;
          });
      },
      abortDump: () => {
        dumpAbort?.abort();
        dumpAbort = null;
      },
      getModels: () =>
        Promise.resolve(
          SUPPORTED_MODELS.map((model) => ({
            id: model.id,
            name: model.name,
            category: model.category,
            chipset: model.chipset,
            chipLabel: model.chipLabel,
            status: model.status,
          })),
        ),
      exportSettingsBackup: () => {
        const s = apiRef.current;
        return s
          .act("backup", (session) => {
            if (session.chipset !== "yfy") {
              throw new Error("Settings backup needs a TigerBuilder / Airoha (YFY) connection.");
            }
            const yfy = asYfy(session);
            return captureYfySettingsBackup(yfy.yfy, yfy.race, yfy.peq, yfy.info);
          })
          .then((snapshot) => serializeSettingsBackup(snapshot as Parameters<typeof serializeSettingsBackup>[0]));
      },
      restoreSettingsBackup: (json) => {
        const s = apiRef.current;
        return s
          .act("restore", (session) => {
            if (session.chipset !== "yfy") {
              throw new Error("Settings restore needs a TigerBuilder / Airoha (YFY) connection.");
            }
            const snapshot = parseSettingsBackup(json);
            const yfy = asYfy(session);
            return restoreYfySettingsBackup(snapshot, yfy.yfy, yfy.race, yfy.peq);
          })
          .then((result) => {
            const r = result as { restored: string[]; unchanged: string[]; skipped: string[] } | undefined;
            return {
              restored: r?.restored.length ?? 0,
              unchanged: r?.unchanged.length ?? 0,
              skipped: r?.skipped.length ?? 0,
            };
          });
      },
      setSerial: (which, value) => {
        const s = apiRef.current;
        const clean = value.trim();
        if (!clean) return Promise.reject(new Error("Serial cannot be empty."));
        return s
          .act("serial", async (session) => {
            if (session.chipset === "yfy") {
              if (which !== "case") {
                throw new Error("TigerBuilder serials are written once and sync to both buds.");
              }
              const result = await asYfy(session).yfy.setSerial(clean);
              s.patchInfo({ serial: result.serial });
            } else if (session.chipset === "hr") {
              const hr = asHr(session).hr;
              if (which === "case") {
                const readBack = await hr.setSerial(clean);
                s.patchHrInfo({ serial: readBack });
              } else if (which === "left") {
                const readBack = await hr.setSerialLeft(clean);
                s.patchHrInfo({ serialLeft: readBack });
              } else {
                const readBack = await hr.setSerialRight(clean);
                s.patchHrInfo({ serialRight: readBack });
              }
            } else {
              throw new Error("Serial writes are not supported on this chipset.");
            }
          })
          .then(() => undefined);
      },
    };
    window.__airrepsNative = api;
    postToNative("ready", { version: api.version });
    return () => {
      if (window.__airrepsNative === api) delete window.__airrepsNative;
    };
  }, []);

  const { session, connecting, connectError, connectFailure, logs, toasts, pending, fotaLock, tab } =
    sessionApi;
  const snap = snapshot(sessionApi, eqEditor);
  useEffect(() => {
    postToNative("snapshot", snap);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [session, connecting, connectError, connectFailure, logs, toasts, pending, fotaLock, tab, eqEditor]);

  return null;
}
