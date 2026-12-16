import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  NativeBleRaceTransport,
  base64ToBytes,
  bytesToBase64,
  installNativeBle,
} from "./nativeBle";

type Sent = Record<string, unknown>;
let sent: Sent[];

function emit(ev: Record<string, unknown>): void {
  (window as unknown as { airrepsNative: { onEvent(e: unknown): void } }).airrepsNative.onEvent(ev);
}

beforeEach(() => {
  sent = [];
  (globalThis as unknown as { window: unknown }).window = globalThis;
  (globalThis as unknown as { webkit: unknown }).webkit = {
    messageHandlers: {
      ble: {
        postMessage: (msg: Sent) => {
          sent.push(msg);
          if (msg.op === "connect") {
            queueMicrotask(() => emit({ type: "connected", deviceId: msg.deviceId, name: "Pods", maxWriteLength: 240 }));
          }
        },
      },
    },
  };
  installNativeBle();
});

afterEach(() => {
  delete (globalThis as unknown as { webkit?: unknown }).webkit;
  vi.useRealTimers();
});

describe("base64 helpers", () => {
  it("round-trips binary bytes", () => {
    const bytes = new Uint8Array([0, 1, 127, 128, 255]);
    expect(base64ToBytes(bytesToBase64(bytes))).toEqual(bytes);
  });
});

describe("NativeBleRaceTransport", () => {
  it("connects, forwards notifications, and chunks writes to the negotiated length", async () => {
    const t = await NativeBleRaceTransport.connect("dev-1");
    expect(t.connected).toBe(true);

    const got: number[][] = [];
    t.onData((c) => got.push([...c]));
    emit({ type: "data", deviceId: "dev-1", data: bytesToBase64(new Uint8Array([1, 2, 3])) });
    expect(got).toEqual([[1, 2, 3]]);

    const frame = new Uint8Array(500).map((_, i) => i & 0xff);
    await t.write(frame);
    const writes = sent.filter((m) => m.op === "write");
    expect(writes.map((m) => base64ToBytes(m.data as string).length)).toEqual([240, 240, 20]);
    expect(base64ToBytes(writes[2].data as string)).toEqual(frame.subarray(480));
  });

  it("ignores events for other devices", async () => {
    const t = await NativeBleRaceTransport.connect("dev-2");
    const got: number[][] = [];
    t.onData((c) => got.push([...c]));
    emit({ type: "data", deviceId: "someone-else", data: bytesToBase64(new Uint8Array([9])) });
    expect(got).toEqual([]);
  });

  it("reports disconnects and rejects later writes", async () => {
    const t = await NativeBleRaceTransport.connect("dev-3");
    const onDisc = vi.fn();
    t.onDisconnect(onDisc);
    emit({ type: "disconnected", deviceId: "dev-3", reason: "link lost" });
    expect(onDisc).toHaveBeenCalledOnce();
    expect(t.connected).toBe(false);
    await expect(t.write(new Uint8Array([1]))).rejects.toThrow("closed");
  });

  it("times out when the native side never reports connected", async () => {
    (globalThis as unknown as { webkit: { messageHandlers: { ble: { postMessage: () => void } } } }).webkit.messageHandlers.ble.postMessage = () => {};
    vi.useFakeTimers();
    const p = NativeBleRaceTransport.connect("dev-4", 1000);
    const assertion = expect(p).rejects.toThrow("timed out");
    await vi.advanceTimersByTimeAsync(1000);
    await assertion;
  });
});
