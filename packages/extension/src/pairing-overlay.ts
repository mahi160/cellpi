import { type Component, Text, visibleWidth } from "@earendil-works/pi-tui";

/** For a phone that cannot scan the screen it is using. Not a notification: those reach the phone. */
export function pairingTextOverlay(payload: unknown, dismiss: () => void): Component {
  const text = new Text(
    `${JSON.stringify(payload)}\n\nThis code is a password. It pairs one phone and lasts 10 minutes.\nPaste it into CellPi · any key to close`,
    0,
    0,
  );
  return {
    render: (width) => text.render(width),
    handleInput: () => dismiss(),
    invalidate: () => text.invalidate(),
  };
}

export function pairingOverlay(
  qr: string,
  hosts: readonly string[],
  terminal: { readonly rows: number },
  dismiss: () => void,
): Component {
  const lines = qr.replace(/\n$/, "").split("\n");
  const qrWidth = Math.max(...lines.map(visibleWidth));
  const code = lines.map((line) => `\x1b[38;2;0;0;0;48;2;255;255;255m${line}\x1b[0m`);
  const instructions = new Text(
    `Hosts: ${hosts.join(", ")}\nScan within 10 minutes · any key closes`,
    0,
    0,
  );
  const resize = new Text("Enlarge the terminal to show the entire QR code.", 0, 0);

  return {
    render(width) {
      const info = instructions.render(width);
      if (width < qrWidth || code.length + info.length > terminal.rows) {
        return resize.render(width).slice(0, terminal.rows);
      }
      return [...code, ...info];
    },
    handleInput: () => dismiss(),
    invalidate() {
      instructions.invalidate();
      resize.invalidate();
    },
  };
}
