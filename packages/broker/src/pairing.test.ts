import { mkdtempSync, rmSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { newKey, parsePairingPayload } from "@cellpi/protocol";
import { expect, test } from "vite-plus/test";
import { createPairing } from "./pairing.ts";
import { resolvePaths } from "./paths.ts";

test.each([
  { dns: "server.tailnet.test.", hosts: ["server.tailnet.test", "100.101.102.103"] },
  { dns: undefined, hosts: ["100.101.102.103"] },
])("discovers Linux endpoints with MagicDNS $dns", async ({ dns, hosts }) => {
  const commands: string[][] = [];
  const pairing = createPairing({
    platform: "linux",
    run: async (command, args) => {
      commands.push([command, ...args]);
      if (dns === undefined) throw Object.assign(new Error(), { code: "ENOENT" });
      return JSON.stringify({ Self: { DNSName: dns } });
    },
    interfaces: () => ({
      tailscale0: [
        {
          address: "100.101.102.103",
          netmask: "255.255.255.255",
          family: "IPv4",
          mac: "00:00:00:00:00:00",
          internal: false,
          cidr: "100.101.102.103/32",
        },
      ],
    }),
  });
  expect(await pairing.discoverHosts()).toEqual(hosts);
  expect(commands).toEqual([["tailscale", "status", "--json"]]);
});

test("keeps broker identity when a restarted broker makes a new code", async () => {
  const home = mkdtempSync(join(tmpdir(), "cellpi-"));
  const paths = resolvePaths(home);
  const options = { paths, platform: "linux" as const, run: async () => "{}" };
  try {
    const initial = await createPairing(options).handlePair("initial");
    const restarted = await createPairing(options).handlePair("restarted");
    expect(parsePairingPayload(initial.payload)).toEqual(initial.payload);
    expect(initial.payload).toEqual(
      expect.objectContaining({ id: expect.any(String), name: expect.any(String) }),
    );
    expect(restarted.payload.id).toBe(initial.payload.id);
    expect(restarted.payload.k).not.toBe(initial.payload.k);
    expect(statSync(join(paths.configDir, "host-id")).mode & 0o777).toBe(0o600);
  } finally {
    rmSync(home, { recursive: true, force: true });
  }
});

test("a code expires, names stay unique and revoking all clears the code", () => {
  const home = mkdtempSync(join(tmpdir(), "cellpi-"));
  let time = Date.parse("2030-01-01T00:00:00Z");
  const pairing = createPairing({ paths: resolvePaths(home), now: () => time });
  const device = () => Buffer.from(newKey()).toString("base64");
  try {
    const stale = pairing.newCode();
    time += 10 * 60_000;
    expect(pairing.candidates()).toEqual([]);
    expect(pairing.enrol(stale, device(), "Pixel")).toBeNull();

    expect(pairing.enrol(pairing.newCode(), device(), "Pixel 8")?.name).toBe("Pixel-8");
    expect(pairing.enrol(pairing.newCode(), device(), "Pixel 8")?.name).toBe("Pixel-8-2");
    expect(pairing.enrol(pairing.newCode(), device(), "all")?.name).toBe("all-2");

    pairing.newCode();
    expect(pairing.revoke("all").names).toHaveLength(3);
    expect(pairing.candidates()).toEqual([]);
  } finally {
    rmSync(home, { recursive: true, force: true });
  }
});
