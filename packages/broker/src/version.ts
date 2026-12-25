import extension from "../../extension/package.json" with { type: "json" };

// Inlined by the bundler: the broker ships inside the extension package.
export const version = extension.version;

export function isNewer(candidate: string, current: string): boolean {
  const parts = (value: string) => value.split(/[.-]/, 3).map(Number);
  const [a, b] = [parts(candidate), parts(current)];
  for (let i = 0; i < 3; i++) {
    if (a[i] !== b[i]) return (a[i] ?? 0) > (b[i] ?? 0);
  }
  return false;
}
