/**
 * Read-only RACE capability probe. Runs over the same BLE GATT transport as the rest of
 * Studio, but sends only queries — no settings writes and no firmware operations. The
 * result tells a UI which features to show instead of guessing from the model catalog.
 */

import { readRoleBatteries } from "./battery";
import { readEnvironmentDetection } from "./dspControls";
import { RACE_CMD, RaceClient } from "./race";
import { buildCheckDeviceFrame, parseYfyCheckDevice } from "./yfy";

export type CapabilityKey =
  | "buildInfo"
  | "sdkVersion"
  | "yfyDeviceCheck"
  | "perBudBattery"
  | "environmentDetection"
  | "identityNvkey";

export interface CapabilityResult {
  supported: boolean;
  detail: string | null;
}

export type CapabilityReport = Record<CapabilityKey, CapabilityResult>;

export type CapabilityGetter = () => Promise<CapabilityResult>;

function detail(text: string | null | undefined): string | null {
  return text ? String(text).slice(0, 160) : null;
}

function failed(e: unknown): CapabilityResult {
  return { supported: false, detail: detail(e instanceof Error ? e.message : String(e)) };
}

/** Run every probe independently, so one silent command cannot block the others. */
export async function probeCapabilities(
  getters: Readonly<Record<CapabilityKey, CapabilityGetter>>,
): Promise<CapabilityReport> {
  const keys = Object.keys(getters) as CapabilityKey[];
  const entries = await Promise.all(
    keys.map(async (key): Promise<[CapabilityKey, CapabilityResult]> => {
      try {
        const value = await getters[key]();
        return [key, { supported: value.supported, detail: detail(value.detail) }];
      } catch (e) {
        return [key, failed(e)];
      }
    }),
  );
  return Object.fromEntries(entries) as CapabilityReport;
}

/** Getters backed by real RACE queries. Safe to run on a connected link. */
export function raceCapabilityGetters(
  race: RaceClient,
  timeoutMs = 1500,
): Record<CapabilityKey, CapabilityGetter> {
  return {
    buildInfo: async () => {
      const info = await race.getBuildInfo();
      return { supported: info.length > 0, detail: detail(info.slice(0, 2).join(" | ")) };
    },
    sdkVersion: async () => {
      const version = await race.getSdkVersion();
      return { supported: version !== null, detail: detail(version) };
    },
    yfyDeviceCheck: async () => {
      const frame = await race.request(
        buildCheckDeviceFrame(),
        (f) => f.cmd === RACE_CMD.YFY_VENDOR && f.payload[0] === 0x09,
        timeoutMs,
      );
      const info = parseYfyCheckDevice(frame.payload);
      return {
        supported: info !== null,
        detail: info ? `project ${info.projectId} · chip ${info.chipModel}` : null,
      };
    },
    perBudBattery: async () => {
      const battery = await readRoleBatteries(race);
      return {
        supported: battery.batterySource !== "unavailable",
        detail: `agent ${battery.batteryAgent ?? "?"}% · partner ${battery.batteryPartner ?? "?"}%`,
      };
    },
    environmentDetection: async () => {
      const env = await readEnvironmentDetection(race, timeoutMs);
      return {
        supported: env.supported,
        detail: env.supported ? `level ${env.level}` : null,
      };
    },
    identityNvkey: async () => {
      const value = await race.readNvkey(0xfb01, timeoutMs);
      return {
        supported: value !== null && value.length > 0,
        detail: value ? `${value.length} bytes` : null,
      };
    },
  };
}

/** Convenience: probe with the stock getters. */
export async function probeRace(
  race: RaceClient,
  timeoutMs = 1500,
): Promise<CapabilityReport> {
  return probeCapabilities(raceCapabilityGetters(race, timeoutMs));
}

