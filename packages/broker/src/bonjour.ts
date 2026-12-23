import { spawn } from "node:child_process";

type Advertiser = {
  on(event: "error", listener: () => void): void;
  once(event: "close", listener: () => void): void;
  kill(): void;
};
type SpawnAdvertiser = (file: string, args: string[], options: { stdio: "ignore" }) => Advertiser;

export function startBonjour(port: number, spawnAdvertiser: SpawnAdvertiser = spawn) {
  let child: Advertiser | undefined;
  let restart: ReturnType<typeof setTimeout> | undefined;

  function retry() {
    console.error("Bonjour advertising stopped; retrying in 5 seconds.");
    restart = setTimeout(launch, 5_000);
  }

  function launch() {
    restart = undefined;
    let advertiser: Advertiser;
    try {
      advertiser = spawnAdvertiser(
        "/usr/bin/dns-sd",
        ["-R", "fluorine", "_fluorine._tcp", "local", String(port)],
        { stdio: "ignore" },
      );
    } catch {
      retry();
      return;
    }
    child = advertiser;
    // Close follows exit or a spawn error; only close schedules a restart.
    advertiser.on("error", () => {});
    advertiser.once("close", () => {
      if (child !== advertiser) return;
      child = undefined;
      retry();
    });
  }

  launch();
  return () => {
    clearTimeout(restart);
    const advertiser = child;
    child = undefined;
    advertiser?.kill();
  };
}
