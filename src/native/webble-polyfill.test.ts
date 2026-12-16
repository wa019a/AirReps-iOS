import { beforeEach, describe, expect, it } from "vitest";
import "./webble-polyfill.js";

type Install = (host: { postMessage(m: Record<string, unknown>): void }, win: object) => unknown;
const install = (globalThis as unknown as { __installWebBle: Install }).__installWebBle;

const b64 = (bytes: number[]) => btoa(String.fromCharCode(...bytes));

let sent: Record<string, unknown>[];
let win: Record<string, unknown> & { navigator: object };
let reply: (m: Record<string, unknown>) => void;

beforeEach(() => {
  sent = [];
  reply = () => {};
  win = { navigator: {}, isSecureContext: true } as never;
  install(
    {
      postMessage(m) {
        sent.push(m);
        reply(m);
      },
    },
    win,
  );
});

const native = () => (win as unknown as { webbleNative: Record<string, (...a: unknown[]) => void> }).webbleNative;
const bt = () => (win.navigator as unknown as { bluetooth: BluetoothLike }).bluetooth;
interface BluetoothLike {
  requestDevice(o: unknown): Promise<any>;
  getAvailability(): Promise<boolean>;
}

async function connectedDevice() {
  reply = (m) => {
    if (m.op === "requestDevice") native().resolve(m.id, { id: "dev-1", name: "Pods" });
    if (m.op === "gattConnect") {
      native().resolve(m.id, {
        services: [
          {
            uuid: "5052494d-2dab-0341-6972-6f6861424c45",
            characteristics: [
              { uuid: "43484152-2dab-3241-6972-6f6861424c45", properties: { write: true, writeWithoutResponse: true } },
              { uuid: "43484152-2dab-3141-6972-6f6861424c45", properties: { notify: true } },
            ],
          },
        ],
      });
    }
  };
  const device = await bt().requestDevice({
    filters: [{ services: ["5052494d-2dab-0341-6972-6f6861424c45"] }],
    optionalServices: ["0xfff0"],
  });
  const server = await device.gatt.connect();
  const service = await server.getPrimaryService("5052494D-2DAB-0341-6972-6F6861424C45");
  const tx = await service.getCharacteristic("43484152-2DAB-3241-6972-6F6861424C45");
  const rx = await service.getCharacteristic("43484152-2DAB-3141-6972-6F6861424C45");
  return { device, server, tx, rx };
}

describe("webble polyfill", () => {
  it("exposes navigator.bluetooth with requestDevice and getAvailability", async () => {
    expect(await bt().getAvailability()).toBe(true);
    expect(typeof bt().requestDevice).toBe("function");
  });

  it("forwards requestDevice with canonical UUIDs and returns the device", async () => {
    reply = (m) => native().resolve(m.id, { id: "dev-1", name: "Pods" });
    const device = await bt().requestDevice({ filters: [{ namePrefix: "AirPods" }], optionalServices: ["0xfff0"] });
    expect(device.id).toBe("dev-1");
    expect(device.name).toBe("Pods");
    expect(sent[0]).toMatchObject({
      op: "requestDevice",
      optionalServices: ["0000fff0-0000-1000-8000-00805f9b34fb"],
    });
  });

  it("rejects requestDevice without filters or acceptAllDevices", async () => {
    await expect(bt().requestDevice({})).rejects.toThrow(TypeError);
  });

  it("connects, resolves services and characteristics, and reports properties", async () => {
    const { server, tx, rx } = await connectedDevice();
    expect(server.connected).toBe(true);
    expect(tx.properties.write).toBe(true);
    expect(rx.properties.notify).toBe(true);
  });

  it("rejects getPrimaryService for a service the device does not have", async () => {
    const { server } = await connectedDevice();
    await expect(server.getPrimaryService("0000fff0-0000-1000-8000-00805f9b34fb")).rejects.toMatchObject({
      name: "NotFoundError",
    });
  });

  it("writes bytes with response and without response", async () => {
    const { tx } = await connectedDevice();
    reply = (m) => native().resolve(m.id, {});
    await tx.writeValueWithResponse(new Uint8Array([1, 2, 3]));
    await tx.writeValueWithoutResponse(new Uint8Array([4]).buffer);
    const writes = sent.filter((m) => m.op === "writeValue");
    expect(writes[0]).toMatchObject({ data: b64([1, 2, 3]), withResponse: true, charUuid: "43484152-2dab-3241-6972-6f6861424c45" });
    expect(writes[1]).toMatchObject({ data: b64([4]), withResponse: false });
  });

  it("delivers notifications as characteristicvaluechanged with a DataView value", async () => {
    const { rx } = await connectedDevice();
    const seen: number[][] = [];
    rx.addEventListener("characteristicvaluechanged", (ev: Event) => {
      const v = (ev.target as unknown as { value: DataView }).value;
      seen.push([...new Uint8Array(v.buffer, v.byteOffset, v.byteLength)]);
    });
    native().event({
      type: "characteristicvaluechanged",
      deviceId: "dev-1",
      serviceUuid: "5052494d-2dab-0341-6972-6f6861424c45",
      charUuid: "43484152-2dab-3141-6972-6f6861424c45",
      data: b64([9, 8]),
    });
    expect(seen).toEqual([[9, 8]]);
  });

  it("fires gattserverdisconnected and marks the server disconnected", async () => {
    const { device, server } = await connectedDevice();
    let fired = 0;
    device.addEventListener("gattserverdisconnected", () => fired++);
    native().event({ type: "gattserverdisconnected", deviceId: "dev-1" });
    expect(fired).toBe(1);
    expect(server.connected).toBe(false);
  });

  it("turns a native rejection into a DOMException with the given name", async () => {
    reply = (m) => native().reject(m.id, "User cancelled", "NotFoundError");
    await expect(bt().requestDevice({ acceptAllDevices: true })).rejects.toMatchObject({ name: "NotFoundError" });
  });
});
