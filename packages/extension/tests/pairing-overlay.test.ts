import { stripTerminalSequences } from "@earendil-works/pi-tui";
import { expect, test } from "vite-plus/test";
import { pairingOverlay, pairingTextOverlay } from "../src/pairing-overlay.ts";

const width = 40;
const qr = ["█".repeat(width), "▄▀".repeat(width / 2)];
const full = [...qr, "Hosts: example.local", "Scan within 10 minutes · any key closes"];

test("shows a code whose wrapped lines join back into the payload", () => {
  const payload = { v: 2, k: "A".repeat(43) + "=", p: 47821, h: ["cellpi.local", "10.0.0.2"] };
  const lines = pairingTextOverlay(payload, () => {}).render(30);
  const shown = lines.map(stripTerminalSequences).join("").replace(/\s/g, "");
  expect(shown.startsWith(JSON.stringify(payload))).toBe(true);
});

test("shows the complete code only when it fits and restores it on resize", () => {
  const terminal = { rows: full.length };
  let dismissals = 0;
  const overlay = pairingOverlay(`${qr.join("\n")}\n`, ["example.local"], terminal, () => {
    dismissals++;
  });
  const render = (columns: number) =>
    overlay.render(columns).map((line) => stripTerminalSequences(line).trimEnd());
  const resize = "Enlarge the terminal to show the entire QR code.";

  expect(render(width)).toEqual(full);
  expect(render(width - 1).join(" ")).toBe(resize);
  terminal.rows--;
  expect(render(width).join(" ")).toBe(resize);
  terminal.rows++;
  expect(render(width)).toEqual(full);
  expect(dismissals).toBe(0);
  overlay.handleInput?.("x");
  expect(dismissals).toBe(1);
});
