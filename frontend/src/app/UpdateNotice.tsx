import { useEffect, useState } from "react";

// « Une nouvelle version de My Semisto est en ligne », as on Terranova. The app
// never reloads its HTML while one moves from screen to screen: a tab left open,
// or the app installed on a phone (no reload button), stays on the version it was
// opened with. The page carries that version (`app-version`, put by SpaController);
// /api/v1/health gives the deployed one.

// Every ten minutes while the page is visible, and when it comes back to the
// foreground or online, at most once a minute.
export const POLL_MS = 10 * 60 * 1000;
export const MIN_GAP_MS = 60 * 1000;

const loadedVersion = () => document.querySelector('meta[name="app-version"]')?.getAttribute("content") || null;

// Null when the server can't be reached: a network failure says nothing about versions.
// Plain fetch, not `api()`: this check must never send anyone to the sign-in page.
async function fetchDeployedVersion(): Promise<string | null> {
  try {
    const response = await fetch("/api/v1/health", { cache: "no-store", headers: { Accept: "application/json" } });
    if (!response.ok) return null;
    const { frontend } = (await response.json()) as { frontend?: unknown };
    return typeof frontend === "string" && frontend ? frontend : null;
  } catch {
    return null;
  }
}

// The deployed version when it is not the one of this page, null otherwise
// (and always null with the Vite dev server, whose HTML carries no version).
export function useNewVersion(): string | null {
  const [deployed, setDeployed] = useState<string | null>(null);

  useEffect(() => {
    const loaded = loadedVersion();
    if (!loaded) return;
    let cancelled = false;
    let lastCheck = Date.now();
    const check = async (force = false) => {
      if (document.visibilityState !== "visible") return;
      if (!force && Date.now() - lastCheck < MIN_GAP_MS) return;
      lastCheck = Date.now();
      const version = await fetchDeployedVersion();
      // While a deploy switches over, the old server may still answer once: the
      // notice goes away again if both versions agree.
      if (!cancelled && version) setDeployed(version === loaded ? null : version);
    };
    const onReturn = () => void check();
    // A part of the app loaded on demand is gone from the server: most likely a new version.
    const onMissingPart = () => void check(true);
    const timer = window.setInterval(() => void check(true), POLL_MS);
    document.addEventListener("visibilitychange", onReturn);
    window.addEventListener("pageshow", onReturn);
    window.addEventListener("online", onReturn);
    window.addEventListener("vite:preloadError", onMissingPart);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", onReturn);
      window.removeEventListener("pageshow", onReturn);
      window.removeEventListener("online", onReturn);
      window.removeEventListener("vite:preloadError", onMissingPart);
    };
  }, []);

  return deployed;
}

// Never reloads by itself: someone may be writing. « Plus tard » hides it until the next version.
export function UpdateNotice({ reload = () => window.location.reload() }: { reload?: () => void }) {
  const deployed = useNewVersion();
  const [dismissed, setDismissed] = useState<string | null>(null);
  return (
    // The live region is there before the notice, or screen readers miss it.
    <div
      role="status"
      aria-live="polite"
      className="pointer-events-none fixed inset-x-0 top-[max(0.75rem,env(safe-area-inset-top))] z-[65] flex justify-center px-3 print:hidden"
    >
      {deployed && deployed !== dismissed && <UpdateCard onReload={reload} onLater={() => setDismissed(deployed)} />}
    </div>
  );
}

const action = "inline-flex min-h-11 items-center rounded-full px-4 text-bouton font-black focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon md:min-h-[38px]";

export function UpdateCard({ onReload, onLater }: { onReload: () => void; onLater: () => void }) {
  return (
    <div className="sur-encre annonce-inscription pointer-events-auto flex flex-wrap items-center gap-x-5 gap-y-2 rounded-menu bg-encre py-3 pl-4 pr-3 text-white shadow-toast">
      <div className="min-w-[15rem] flex-1">
        <p className="m-0 text-bouton font-black">Une nouvelle version de My Semisto est en ligne</p>
        <p className="m-0 text-sm text-texte-sur-encre">Termine ce que tu fais, puis recharge la page.</p>
      </div>
      <div className="ml-auto flex shrink-0 items-center gap-1">
        <button type="button" onClick={onLater} className={`${action} text-texte-sur-encre hover:text-white`}>
          Plus tard
        </button>
        <button type="button" onClick={onReload} className={`${action} bg-bourgeon text-encre hover:bg-white`}>
          Recharger
        </button>
      </div>
    </div>
  );
}
