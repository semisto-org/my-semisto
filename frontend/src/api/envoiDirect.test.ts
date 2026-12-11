import { afterEach, describe, expect, it, vi } from "vitest";
import { envoyerFichier, TAILLES_PAR_USAGE } from "./envoiDirect";

afterEach(() => vi.unstubAllGlobals());

describe("envoyerFichier", () => {
  it("dit l'usage au serveur : la session du portail n'a le droit de réserver que pour un usage membre", async () => {
    const fetchMock = vi.fn().mockResolvedValue(
      new Response(JSON.stringify({ signed_id: "sg", upload_url: "/rails/put", headers: {} }), { status: 201 }),
    );
    vi.stubGlobal("fetch", fetchMock);
    class Xhr {
      status = 204;
      upload: Record<string, unknown> = {};
      onload: (() => void) | null = null;
      open() {}
      setRequestHeader() {}
      send() {
        this.onload?.();
      }
    }
    vi.stubGlobal("XMLHttpRequest", Xhr);

    const signedId = await envoyerFichier(new File(["abc"], "photo.png", { type: "image/png" }), { hubId: null, usage: "member_avatar" });

    expect(signedId).toBe("sg");
    const corps = JSON.parse(fetchMock.mock.calls[0]![1].body);
    expect(corps).toMatchObject({ filename: "photo.png", byte_size: 3, purpose: "member_avatar" });
  });

  it("les usages membres portent la borne commune de 100 Mo", () => {
    for (const usage of ["member_avatar", "marketplace_photo", "mission_update_photo", "mission_photo", "expense_receipt", "notebook_manuscript", "notebook_pdf"] as const) {
      expect(TAILLES_PAR_USAGE[usage]).toBe(100 * 1024 * 1024);
    }
  });

  it("l'usage project_upload porte le plafond de la v1 (5 Go) : au-delà, refusé avant toute réservation", async () => {
    expect(TAILLES_PAR_USAGE.project_upload).toBe(5 * 1024 ** 3);
    const fetchMock = vi.fn();
    vi.stubGlobal("fetch", fetchMock);
    const gros = new File(["x"], "film.mp4");
    Object.defineProperty(gros, "size", { value: 5 * 1024 ** 3 + 1 });
    await expect(envoyerFichier(gros, { hubId: 3, usage: "project_upload" })).rejects.toMatchObject({ status: 422, code: "too_large" });
    expect(fetchMock).not.toHaveBeenCalled();
    // Sans l'usage, 100 Mo restent la borne.
    const moyen = new File(["x"], "film.mp4");
    Object.defineProperty(moyen, "size", { value: 101 * 1024 * 1024 });
    await expect(envoyerFichier(moyen, { hubId: 3 })).rejects.toMatchObject({ code: "too_large" });
  });
});
