import { useCallback, useEffect, useRef, useState } from "react";

// Shared check-off flourish for todos: local "completing" state → brief motion →
// then the existing mutate. Under prefers-reduced-motion (or when tests force
// delay 0), commit runs immediately while still flipping the checked look.

export const TASK_COMPLETE_MS = 420;

let delayForTests: number | null = null;

/** Vitest sets 0 in test-setup; the unit test restores null to exercise timing. */
export function setTaskCompleteDelayForTests(ms: number | null) {
  delayForTests = ms;
}

export function prefersReducedMotion(): boolean {
  return typeof window !== "undefined" && typeof window.matchMedia === "function" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}

export function taskCompleteDelay(): number {
  if (delayForTests !== null) return delayForTests;
  return prefersReducedMotion() ? 0 : TASK_COMPLETE_MS;
}

export type CompletingClasses = { row: string; box: string; title: string };

/** CSS hooks from app.css. `vanish` fades the row out (lists that drop the task). */
export function completingClasses(completing: boolean, vanish = true): CompletingClasses {
  if (!completing) return { row: "", box: "", title: "" };
  return {
    row: vanish ? "task-completing task-completing-row" : "task-completing",
    box: "task-completing-box",
    title: "task-completing-title",
  };
}

/**
 * Hold a local completing state, run the flourish, then call `commit`.
 * Call `cancel` on mutate error so the row restores.
 */
export function useTaskCheckOff() {
  const [completing, setCompleting] = useState(false);
  const completingRef = useRef(false);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(
    () => () => {
      if (timer.current) clearTimeout(timer.current);
    },
    [],
  );

  const cancel = useCallback(() => {
    if (timer.current) {
      clearTimeout(timer.current);
      timer.current = null;
    }
    completingRef.current = false;
    setCompleting(false);
  }, []);

  const begin = useCallback((commit: () => void) => {
    if (completingRef.current) return;
    completingRef.current = true;
    setCompleting(true);
    // Always defer commit to the next macrotask so the checked look can paint
    // before mutate/invalidate (even when the flourish duration is 0).
    const ms = taskCompleteDelay();
    timer.current = setTimeout(() => {
      timer.current = null;
      commit();
    }, ms);
  }, []);

  return { completing, begin, cancel };
}
