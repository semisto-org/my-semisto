import { renderHook } from "@testing-library/react";
import { afterEach, expect, it, vi } from "vitest";
import { useStayAtBottom } from "./useStayAtBottom";

afterEach(() => vi.unstubAllGlobals());

// The composer grows: the scroll area shrinks and the observer fires.
function mount(atBottom: boolean) {
  let resize = () => {};
  const disconnect = vi.fn();
  vi.stubGlobal("ResizeObserver", class {
    constructor(callback: () => void) { resize = callback; }
    observe() {}
    disconnect = disconnect;
  });
  const el = document.createElement("div");
  Object.defineProperty(el, "scrollHeight", { value: 900 });
  el.scrollTop = 400;
  const hook = renderHook(() => useStayAtBottom({ current: el }, { current: atBottom }, true));
  return { el, resize: () => resize(), disconnect, unmount: hook.unmount };
}

it("keeps the last messages in sight while the composer grows", () => {
  const { el, resize, disconnect, unmount } = mount(true);
  resize();
  expect(el.scrollTop).toBe(900);
  unmount();
  expect(disconnect).toHaveBeenCalled();
});

it("does not move someone reading older messages", () => {
  const { el, resize } = mount(false);
  resize();
  expect(el.scrollTop).toBe(400);
});
