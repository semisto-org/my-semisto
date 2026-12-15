import { act, renderHook } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { completingClasses, setTaskCompleteDelayForTests, TASK_COMPLETE_MS, taskCompleteDelay, useTaskCheckOff } from "./taskCompletion";

describe("taskCompletion", () => {
  beforeEach(() => {
    setTaskCompleteDelayForTests(null);
    vi.stubGlobal("matchMedia", (q: string) => ({
      matches: q === "(prefers-reduced-motion: reduce)" ? false : false,
      media: q,
      addEventListener() {},
      removeEventListener() {},
    }));
  });

  afterEach(() => {
    setTaskCompleteDelayForTests(0);
    vi.unstubAllGlobals();
    vi.useRealTimers();
  });

  it("exposes the flourish duration and class names", () => {
    expect(TASK_COMPLETE_MS).toBe(420);
    expect(taskCompleteDelay()).toBe(TASK_COMPLETE_MS);
    expect(completingClasses(false)).toEqual({ row: "", box: "", title: "" });
    expect(completingClasses(true).row).toContain("task-completing-row");
    expect(completingClasses(true, false).row).toBe("task-completing");
    expect(completingClasses(true).box).toBe("task-completing-box");
    expect(completingClasses(true).title).toBe("task-completing-title");
  });

  it("commits on the next macrotask under prefers-reduced-motion", () => {
    vi.useFakeTimers();
    vi.stubGlobal("matchMedia", (q: string) => ({
      matches: q === "(prefers-reduced-motion: reduce)",
      media: q,
      addEventListener() {},
      removeEventListener() {},
    }));
    expect(taskCompleteDelay()).toBe(0);
    const commit = vi.fn();
    const { result } = renderHook(() => useTaskCheckOff());
    act(() => result.current.begin(commit));
    expect(result.current.completing).toBe(true);
    expect(commit).not.toHaveBeenCalled();
    act(() => {
      vi.runAllTimers();
    });
    expect(commit).toHaveBeenCalledOnce();
  });

  it("waits for the flourish before commit, and cancel restores the row", () => {
    vi.useFakeTimers();
    const commit = vi.fn();
    const { result } = renderHook(() => useTaskCheckOff());
    act(() => result.current.begin(commit));
    expect(result.current.completing).toBe(true);
    expect(commit).not.toHaveBeenCalled();
    act(() => {
      vi.advanceTimersByTime(TASK_COMPLETE_MS - 1);
    });
    expect(commit).not.toHaveBeenCalled();
    act(() => {
      vi.advanceTimersByTime(1);
    });
    expect(commit).toHaveBeenCalledOnce();
    act(() => result.current.cancel());
    expect(result.current.completing).toBe(false);
  });

  it("ignores a second begin while completing", () => {
    vi.useFakeTimers();
    const first = vi.fn();
    const second = vi.fn();
    const { result } = renderHook(() => useTaskCheckOff());
    act(() => result.current.begin(first));
    act(() => result.current.begin(second));
    act(() => {
      vi.advanceTimersByTime(TASK_COMPLETE_MS);
    });
    expect(first).toHaveBeenCalledOnce();
    expect(second).not.toHaveBeenCalled();
  });
});
