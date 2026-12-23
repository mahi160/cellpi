import { mkdtempSync, rmSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parsePairingPayload } from "@fluorine/protocol";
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

test("keeps broker identity when a restarted broker rotates its pairing key", async () => {
  const home = mkdtempSync(join(tmpdir(), "fluorine-"));
  const paths = resolvePaths(home);
  const options = { paths, platform: "linux" as const, run: async () => "{}" };
  try {
    const initial = await createPairing(options).handlePair("initial", () => {});
    const restarted = await createPairing(options).handlePair("restarted", () => {});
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
