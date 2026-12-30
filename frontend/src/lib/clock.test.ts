import { afterEach, describe, expect, it } from "vitest";
import { serverOffset, currentNow, noteServerHour, forgetServerHour } from "./clock";

afterEach(() => forgetServerHour());

describe("horloge du serveur", () => {
  it("corrige un portable qui retarde de deux minutes", () => {
    const local = Date.now();
    const server = new Date(local + 120_000).toUTCString();
    noteServerHour(server, local - 100, local + 100);
    expect(Math.abs(serverOffset() - 120_000)).toBeLessThan(1_500);
    expect(Math.abs(currentNow() - (Date.now() + 120_000))).toBeLessThan(1_500);
  });

  it("ignore l'écart que l'en-tête à la seconde ne distingue pas", () => {
    const local = Date.now();
    noteServerHour(new Date(local).toUTCString(), local, local + 50);
    expect(serverOffset()).toBe(0);
  });

  it("ignore une réponse lente, un en-tête absent ou illisible", () => {
    const local = Date.now();
    noteServerHour(new Date(local + 600_000).toUTCString(), local - 10_000, local);
    noteServerHour(null, local, local);
    noteServerHour("pas une date", local, local);
    expect(serverOffset()).toBe(0);
  });
});
