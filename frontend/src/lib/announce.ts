import { useCallback, useEffect, useRef, useState } from "react";

// Two ways a screen reader can stay silent on a message that repeats itself,
// and the two hooks that keep it talking.

// An alert remounts on each refusal (give it `key={alertKey}`), so the same
// sentence twice in a row is read again. `setText(null)` clears it.
export function useAlertText() {
  const [state, setState] = useState<{ text: string | null; n: number }>({ text: null, n: 0 });
  const set = useCallback((text: string | null) => setState((s) => ({ text, n: text ? s.n + 1 : s.n })), []);
  return [state.text, set, state.n] as const;
}

// A `role=status` region does not repeat an unchanged text: the region is
// emptied, then filled on the next tick, so an identical message is read again.
export function useAnnouncer(delay = 50) {
  const [text, setText] = useState("");
  const timer = useRef<number | undefined>(undefined);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  const announce = useCallback(
    (message: string) => {
      window.clearTimeout(timer.current);
      setText("");
      timer.current = window.setTimeout(() => setText(message), delay);
    },
    [delay],
  );
  return [text, announce] as const;
}
