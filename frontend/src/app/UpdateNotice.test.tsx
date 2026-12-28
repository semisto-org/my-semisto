import type { Mock } from "vitest";
import { act, cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { MIN_GAP_MS, POLL_MS, UpdateNotice } from "./UpdateNotice";

const TITLE = "Une nouvelle version de My Semisto est en ligne";
let deployed: string | null;
let fetchMock: Mock<typeof fetch>;

function openPage(version: string | null) {
  if (!version) return;
  const meta = document.createElement("meta");
  meta.name = "app-version";
  meta.content = version;
  document.head.append(meta);
}
const wait = (ms: number) => act(() => vi.advanceTimersByTimeAsync(ms));

describe("UpdateNotice", () => {
  beforeEach(() => {
    vi.useFakeTimers();
    deployed = "aaa";
    fetchMock = vi.fn(async () => new Response(JSON.stringify({ status: "ok", frontend: deployed })));
    vi.stubGlobal("fetch", fetchMock);
  });
  afterEach(() => {
    cleanup();
    document.querySelector('meta[name="app-version"]')?.remove();
    vi.unstubAllGlobals();
    vi.useRealTimers();
  });

  it("says nothing while the page is up to date, then offers to reload", async () => {
    openPage("aaa");
    const reload = vi.fn();
    render(<UpdateNotice reload={reload} />);
    await wait(POLL_MS);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(screen.queryByText(TITLE)).toBeNull();

    deployed = "bbb";
    await wait(POLL_MS);
    expect(screen.getByRole("status")).toHaveTextContent(TITLE);
    expect(reload).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole("button", { name: "Recharger" }));
    expect(reload).toHaveBeenCalledOnce();
  });

  it("« Plus tard » hides it until the next version", async () => {
    openPage("aaa");
    deployed = "bbb";
    render(<UpdateNotice />);
    await wait(POLL_MS);
    fireEvent.click(screen.getByRole("button", { name: "Plus tard" }));
    await wait(POLL_MS);
    expect(screen.queryByText(TITLE)).toBeNull();
    deployed = "ccc";
    await wait(POLL_MS);
    expect(screen.getByText(TITLE)).toBeInTheDocument();
  });

  it("checks when the page comes back to the foreground, at most once a minute", async () => {
    openPage("aaa");
    deployed = "bbb";
    render(<UpdateNotice />);
    const comeBack = () => act(async () => void document.dispatchEvent(new Event("visibilitychange")));
    await comeBack();
    expect(fetchMock).not.toHaveBeenCalled();
    await wait(MIN_GAP_MS);
    await comeBack();
    await comeBack();
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(screen.getByText(TITLE)).toBeInTheDocument();
  });

  it("goes away when both versions agree again, and ignores a server that is down", async () => {
    openPage("aaa");
    deployed = "bbb";
    render(<UpdateNotice />);
    await wait(POLL_MS);
    fetchMock.mockResolvedValueOnce(new Response("", { status: 502 }));
    await wait(POLL_MS);
    expect(screen.getByText(TITLE)).toBeInTheDocument();
    deployed = "aaa";
    await wait(POLL_MS);
    expect(screen.queryByText(TITLE)).toBeNull();
  });

  it("never checks without a version (Vite dev server)", async () => {
    openPage(null);
    render(<UpdateNotice />);
    await wait(POLL_MS * 2);
    expect(fetchMock).not.toHaveBeenCalled();
  });
});
