/*
 * navigator.bluetooth polyfill for the AirReps iOS shell (WKWebView).
 *
 * Studio's existing Web Bluetooth transport runs unchanged on top of this: the
 * polyfill implements the subset of the Web Bluetooth API Studio uses, and forwards
 * each call to native CoreBluetooth code through
 *   window.webkit.messageHandlers.ble.postMessage({ id, op, ...args })
 * Native answers with window.webbleNative.resolve(id, value) / reject(id, message, name)
 * and pushes events with window.webbleNative.event(evt).
 *
 * Written for this project against the W3C Web Bluetooth spec; no code is copied from
 * other projects.
 */
(function () {
  "use strict";

  function canonicalUuid(uuid) {
    if (typeof uuid === "number") uuid = "0x" + uuid.toString(16);
    const s = String(uuid).trim().toLowerCase();
    const short = /^(?:0x)?([0-9a-f]{4})$/.exec(s);
    if (short) return "0000" + short[1] + "-0000-1000-8000-00805f9b34fb";
    const full = /^(?:0x)?([0-9a-f]{8})$/.exec(s);
    if (full) return full[1] + "-0000-1000-8000-00805f9b34fb";
    return s;
  }

  function toBytes(value) {
    if (ArrayBuffer.isView(value)) {
      return new Uint8Array(value.buffer, value.byteOffset, value.byteLength);
    }
    return new Uint8Array(value);
  }

  function bytesToBase64(bytes) {
    let s = "";
    for (let i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
    return btoa(s);
  }

  function base64ToDataView(b64) {
    const s = atob(b64);
    const out = new Uint8Array(s.length);
    for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i);
    return new DataView(out.buffer);
  }

  function domError(name, message) {
    return new DOMException(message, name);
  }

  function install(host, win) {
    const pending = new Map();
    let seq = 0;
    const devices = new Map();

    function call(op, args) {
      return new Promise((resolve, reject) => {
        const id = ++seq;
        pending.set(id, { resolve, reject });
        try {
          host.postMessage(Object.assign({ id: id, op: op }, args));
        } catch (e) {
          pending.delete(id);
          reject(e);
        }
      });
    }

    function deviceFor(id, name) {
      let dev = devices.get(id);
      if (!dev) {
        dev = new BluetoothDevice(id, name || "");
        devices.set(id, dev);
      } else if (name) {
        dev.name = name;
      }
      return dev;
    }

    class BluetoothDevice extends EventTarget {
      constructor(id, name) {
        super();
        this.id = id;
        this.name = name;
        this.gatt = new BluetoothRemoteGATTServer(this);
      }
    }

    class BluetoothRemoteGATTServer {
      constructor(device) {
        this.device = device;
        this.connected = false;
        this._services = null;
      }

      connect() {
        return call("gattConnect", { deviceId: this.device.id }).then((res) => {
          this._services = new Map();
          for (const svc of res.services) {
            this._services.set(canonicalUuid(svc.uuid), new BluetoothRemoteGATTService(this.device, canonicalUuid(svc.uuid), svc.characteristics));
          }
          this.connected = true;
          return this;
        });
      }

      disconnect() {
        this.connected = false;
        call("gattDisconnect", { deviceId: this.device.id }).catch(() => {});
      }

      getPrimaryService(uuid) {
        const key = canonicalUuid(uuid);
        if (!this.connected || !this._services) {
          return Promise.reject(domError("NetworkError", "GATT server is not connected."));
        }
        const svc = this._services.get(key);
        if (!svc) {
          return Promise.reject(domError("NotFoundError", "No Services matching UUID " + key + " found in device."));
        }
        return Promise.resolve(svc);
      }
    }

    class BluetoothRemoteGATTService {
      constructor(device, uuid, characteristics) {
        this.device = device;
        this.uuid = uuid;
        this.isPrimary = true;
        this._chars = new Map();
        for (const c of characteristics) {
          const cuuid = canonicalUuid(c.uuid);
          this._chars.set(cuuid, new BluetoothRemoteGATTCharacteristic(this, cuuid, c.properties || {}));
        }
      }

      getCharacteristic(uuid) {
        const key = canonicalUuid(uuid);
        const ch = this._chars.get(key);
        if (!ch) {
          return Promise.reject(domError("NotFoundError", "No Characteristics matching UUID " + key + " found in service."));
        }
        return Promise.resolve(ch);
      }
    }

    class BluetoothRemoteGATTCharacteristic extends EventTarget {
      constructor(service, uuid, properties) {
        super();
        this.service = service;
        this.uuid = uuid;
        this.properties = {
          broadcast: !!properties.broadcast,
          read: !!properties.read,
          write: !!properties.write,
          writeWithoutResponse: !!properties.writeWithoutResponse,
          notify: !!properties.notify,
          indicate: !!properties.indicate,
          authenticatedSignedWrites: !!properties.authenticatedSignedWrites,
          reliableWrite: !!properties.reliableWrite,
          writableAuxiliaries: !!properties.writableAuxiliaries,
        };
        this.value = null;
        this.oncharacteristicvaluechanged = null;
      }

      _args(extra) {
        return Object.assign({
          deviceId: this.service.device.id,
          serviceUuid: this.service.uuid,
          charUuid: this.uuid,
        }, extra || {});
      }

      readValue() {
        return call("readValue", this._args()).then((res) => {
          this.value = base64ToDataView(res.data);
          return this.value;
        });
      }

      writeValue(value) {
        return this.writeValueWithResponse(value);
      }

      writeValueWithResponse(value) {
        return call("writeValue", this._args({ data: bytesToBase64(toBytes(value)), withResponse: true })).then(() => undefined);
      }

      writeValueWithoutResponse(value) {
        return call("writeValue", this._args({ data: bytesToBase64(toBytes(value)), withResponse: false })).then(() => undefined);
      }

      startNotifications() {
        return call("startNotifications", this._args()).then(() => this);
      }

      stopNotifications() {
        return call("stopNotifications", this._args()).then(() => this);
      }

      _deliver(b64) {
        this.value = base64ToDataView(b64);
        const ev = new Event("characteristicvaluechanged");
        if (typeof this.oncharacteristicvaluechanged === "function") {
          this.oncharacteristicvaluechanged(ev);
        }
        this.dispatchEvent(ev);
      }
    }

    const bluetooth = new (class Bluetooth extends EventTarget {
      requestDevice(options) {
        options = options || {};
        if (!options.acceptAllDevices && !(options.filters && options.filters.length)) {
          return Promise.reject(new TypeError("Either filters or acceptAllDevices must be specified."));
        }
        const filters = (options.filters || []).map((f) => ({
          name: f.name,
          namePrefix: f.namePrefix,
          services: (f.services || []).map(canonicalUuid),
        }));
        const optional = (options.optionalServices || []).map(canonicalUuid);
        return call("requestDevice", {
          filters: filters,
          acceptAllDevices: !!options.acceptAllDevices,
          optionalServices: optional,
        }).then((res) => deviceFor(res.id, res.name));
      }

      getAvailability() {
        return Promise.resolve(true);
      }
    })();

    Object.defineProperty(win.navigator, "bluetooth", { value: bluetooth, configurable: true });

    // WKWebView serves the bundle from a local origin that some engines do not report as a
    // secure context. Studio refuses to use Web Bluetooth without one, so report it here.
    if (!win.isSecureContext) {
      try {
        Object.defineProperty(win, "isSecureContext", { value: true, configurable: true });
      } catch (e) {
        // Leave the flag alone if the engine forbids redefining it.
      }
    }

    win.webbleNative = {
      resolve(id, value) {
        const p = pending.get(id);
        if (!p) return;
        pending.delete(id);
        p.resolve(value);
      },
      reject(id, message, name) {
        const p = pending.get(id);
        if (!p) return;
        pending.delete(id);
        p.reject(domError(name || "NotSupportedError", message));
      },
      event(ev) {
        if (!ev || !ev.type) return;
        if (ev.type === "gattserverdisconnected") {
          const dev = devices.get(ev.deviceId);
          if (dev) {
            dev.gatt.connected = false;
            dev.dispatchEvent(new Event("gattserverdisconnected"));
          }
        } else if (ev.type === "characteristicvaluechanged") {
          const dev = devices.get(ev.deviceId);
          const svc = dev && dev.gatt._services && dev.gatt._services.get(canonicalUuid(ev.serviceUuid));
          const ch = svc && svc._chars.get(canonicalUuid(ev.charUuid));
          if (ch) ch._deliver(ev.data);
        }
      },
    };
    return bluetooth;
  }

  globalThis.__installWebBle = install;
  const w = globalThis;
  if (w.webkit && w.webkit.messageHandlers && w.webkit.messageHandlers.ble) {
    install(w.webkit.messageHandlers.ble, w);
  }
})();
