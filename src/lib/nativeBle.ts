import type { ByteTransport } from "./race";

/**
 * JS side of the iOS shell's CoreBluetooth bridge (ios/AirRepsStudio/BleBridge.swift).
 * Present only when the page runs inside the native app's WKWebView.
 */

interface NativeBleEvent {
  type: "deviceFound" | "connected" | "disconnected" | "data" | "error";
  deviceId?: string;
  name?: string;
  rssi?: number;
  maxWriteLength?: number;
  data?: string;
  message?: string;
  reason?: string;
}

interface NativeBridgeHost {
  messageHandlers?: { ble?: { postMessage(msg: unknown): void } };
}

type Listener = (ev: NativeBleEvent) => void;

const listeners = new Set<Listener>();
let installed = false;

/** True when running inside the iOS shell (WKWebView with the `ble` handler). */
export function isNativeBleAvailable(): boolean {
  const w = globalThis as unknown as { webkit?: NativeBridgeHost };
  return typeof w.webkit?.messageHandlers?.ble?.postMessage === "function";
}

function post(msg: Record<string, unknown>): void {
  const w = globalThis as unknown as { webkit?: NativeBridgeHost };
  const handler = w.webkit?.messageHandlers?.ble;
  if (!handler) throw new Error("Native BLE bridge is not available");
  handler.postMessage(msg);
}

/** Installs `window.airrepsNative.onEvent`, the entry point the native side calls. */
export function installNativeBle(): void {
  if (installed || typeof window === "undefined") return;
  installed = true;
  (window as unknown as { airrepsNative: { onEvent(ev: NativeBleEvent): void } }).airrepsNative = {
    onEvent(ev: NativeBleEvent) {
      for (const l of listeners) l(ev);
    },
  };
}

function subscribe(listener: Listener): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

export interface NativeBleDevice {
  id: string;
  name: string;
  rssi: number;
}

/** Scans for nearby BLE devices for `timeoutMs` and resolves with what was found. */
export function scanNativeBle(timeoutMs = 6000): Promise<NativeBleDevice[]> {
  installNativeBle();
  const found = new Map<string, NativeBleDevice>();
  return new Promise((resolve, reject) => {
    const unsub = subscribe((ev) => {
      if (ev.type === "deviceFound" && ev.deviceId) {
        found.set(ev.deviceId, {
          id: ev.deviceId,
          name: ev.name ?? "",
          rssi: ev.rssi ?? 0,
        });
      } else if (ev.type === "error") {
        unsub();
        reject(new Error(ev.message ?? "BLE scan failed"));
      }
    });
    try {
      post({ op: "scan" });
    } catch (e) {
      unsub();
      reject(e);
      return;
    }
    setTimeout(() => {
      unsub();
      resolve([...found.values()]);
    }, timeoutMs);
  });
}

export class NativeBleRaceTransport implements ByteTransport {
  // Reported as "webbluetooth" so the UI treats it like the browser BLE path.
  readonly kind = "webbluetooth" as const;
  readonly name: string;
  private _connected = true;
  private deviceId: string;
  private maxWriteLength: number;
  private writeChain: Promise<void> = Promise.resolve();
  private dataListeners = new Set<(chunk: Uint8Array) => void>();
  private discListeners = new Set<() => void>();
  private unsub: () => void;

  private constructor(deviceId: string, name: string, maxWriteLength: number) {
    this.deviceId = deviceId;
    this.name = name;
    this.maxWriteLength = Math.max(20, maxWriteLength);
    this.unsub = subscribe((ev) => this.onEvent(ev));
  }

  /** Connects to a device from `scanNativeBle` and resolves once RACE notifications are live. */
  static connect(deviceId: string, timeoutMs = 20000): Promise<NativeBleRaceTransport> {
    installNativeBle();
    return new Promise((resolve, reject) => {
      let transport: NativeBleRaceTransport | null = null;
      const timer = setTimeout(() => {
        unsub();
        reject(new Error(`BLE connect timed out after ${timeoutMs / 1000}s`));
      }, timeoutMs);
      const unsub = subscribe((ev) => {
        if (ev.deviceId && ev.deviceId !== deviceId) return;
        if (ev.type === "connected") {
          clearTimeout(timer);
          unsub();
          transport = new NativeBleRaceTransport(
            deviceId,
            ev.name || "Bluetooth LE (RACE)",
            ev.maxWriteLength ?? 20,
          );
          resolve(transport);
        } else if (ev.type === "error") {
          clearTimeout(timer);
          unsub();
          reject(new Error(ev.message ?? "BLE connect failed"));
        }
      });
      try {
        post({ op: "connect", deviceId });
      } catch (e) {
        clearTimeout(timer);
        unsub();
        reject(e);
      }
    });
  }

  get connected(): boolean {
    return this._connected;
  }

  private onEvent(ev: NativeBleEvent): void {
    if (ev.deviceId && ev.deviceId !== this.deviceId) return;
    if (ev.type === "data" && ev.data) {
      const chunk = base64ToBytes(ev.data);
      for (const cb of this.dataListeners) cb(chunk);
    } else if (ev.type === "disconnected") {
      this.handleDisconnect();
    }
  }

  private handleDisconnect(): void {
    if (!this._connected) return;
    this._connected = false;
    this.unsub();
    for (const cb of this.discListeners) cb();
  }

  onData(cb: (chunk: Uint8Array) => void): () => void {
    this.dataListeners.add(cb);
    return () => this.dataListeners.delete(cb);
  }

  onDisconnect(cb: () => void): () => void {
    this.discListeners.add(cb);
    return () => this.discListeners.delete(cb);
  }

  write(data: Uint8Array): Promise<void> {
    if (!this._connected) {
      return Promise.reject(new Error("BLE connection is closed"));
    }
    const copy = data.slice();
    // Serialize writes so frames reach the earbuds in the order they were sent.
    const task = this.writeChain.then(() => {
      if (!this._connected) throw new Error("BLE connection is closed");
      for (let off = 0; off < copy.length; off += this.maxWriteLength) {
        const chunk = copy.subarray(off, off + this.maxWriteLength);
        post({ op: "write", data: bytesToBase64(chunk) });
      }
    });
    this.writeChain = task.catch(() => {});
    return task;
  }

  async close(): Promise<void> {
    if (this._connected) {
      try {
        post({ op: "disconnect" });
      } catch {
        // bridge gone; nothing else to release
      }
    }
    this.handleDisconnect();
  }
}

export function bytesToBase64(bytes: Uint8Array): string {
  let s = "";
  for (let i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
  return btoa(s);
}

export function base64ToBytes(b64: string): Uint8Array {
  const s = atob(b64);
  const out = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i);
  return out;
}
