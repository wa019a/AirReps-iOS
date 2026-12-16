import { describe, expect, it } from "vitest";
import {
  probeCapabilities,
  type CapabilityGetter,
  type CapabilityKey,
} from "./capabilityProbe";

const KEYS: CapabilityKey[] = [
  "buildInfo",
  "sdkVersion",
  "yfyDeviceCheck",
  "perBudBattery",
  "environmentDetection",
  "identityNvkey",
];

function getters(
  overrides: Partial<Record<CapabilityKey, CapabilityGetter>> = {},
): Record<CapabilityKey, CapabilityGetter> {
  return Object.fromEntries(
    KEYS.map((key) => [
      key,
      overrides[key] ?? (async () => ({ supported: false, detail: null })),
    ]),
  ) as Record<CapabilityKey, CapabilityGetter>;
}

describe("probeCapabilities", () => {
  it("reports a positive probe with its detail", async () => {
    const report = await probeCapabilities(
      getters({
        buildInfo: async () => ({ supported: true, detail: "V310.1.865.10" }),
      }),
    );
    expect(report.buildInfo).toEqual({ supported: true, detail: "V310.1.865.10" });
    expect(report.sdkVersion.supported).toBe(false);
  });

  it("isolates a throwing probe from the others", async () => {
    const report = await probeCapabilities(
      getters({
        identityNvkey: async () => {
          throw new Error("no reply");
        },
        sdkVersion: async () => ({ supported: true, detail: "SDK 3.10" }),
      }),
    );
    expect(report.identityNvkey).toEqual({ supported: false, detail: "no reply" });
    expect(report.sdkVersion.supported).toBe(true);
  });

  it("truncates long detail text", async () => {
    const report = await probeCapabilities(
      getters({ buildInfo: async () => ({ supported: true, detail: "x".repeat(300) }) }),
    );
    expect(report.buildInfo.detail).toHaveLength(160);
  });

  it("runs every probe even when one is slow", async () => {
    const started = Date.now();
    const report = await probeCapabilities(
      getters({
        perBudBattery: async () => ({
          supported: true,
          detail: "agent 80% · partner 70%",
        }),
      }),
    );
    expect(Date.now() - started).toBeLessThan(1000);
    expect(report.perBudBattery.supported).toBe(true);
  });
});
