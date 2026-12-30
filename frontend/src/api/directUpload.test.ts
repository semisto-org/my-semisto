import { afterEach, describe, expect, it, vi } from "vitest";
import { sendFile, SIZES_BY_USAGE } from "./directUpload";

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

    const signedId = await sendFile(new File(["abc"], "photo.png", { type: "image/png" }), { hubId: null, usage: "member_avatar" });

    expect(signedId).toBe("sg");
    const body = JSON.parse(fetchMock.mock.calls[0]![1].body);
    expect(body).toMatchObject({ filename: "photo.png", byte_size: 3, purpose: "member_avatar" });
  });

  it("les usages membres portent la borne commune de 100 Mo", () => {
    for (const usage of ["member_avatar", "marketplace_photo", "mission_update_photo", "mission_photo", "expense_receipt", "notebook_manuscript", "notebook_pdf"] as const) {
      expect(SIZES_BY_USAGE[usage]).toBe(100 * 1024 * 1024);
    }
  });

  it("l'usage project_upload porte le plafond de la v1 (5 Go) : au-delà, refusé avant toute réservation", async () => {
    expect(SIZES_BY_USAGE.project_upload).toBe(5 * 1024 ** 3);
    const fetchMock = vi.fn();
    vi.stubGlobal("fetch", fetchMock);
    const big = new File(["x"], "film.mp4");
    Object.defineProperty(big, "size", { value: 5 * 1024 ** 3 + 1 });
    await expect(sendFile(big, { hubId: 3, usage: "project_upload" })).rejects.toMatchObject({ status: 422, code: "too_large" });
    expect(fetchMock).not.toHaveBeenCalled();
    // Sans l'usage, 100 Mo restent la borne.
    const average = new File(["x"], "film.mp4");
    Object.defineProperty(average, "size", { value: 101 * 1024 * 1024 });
    await expect(sendFile(average, { hubId: 3 })).rejects.toMatchObject({ code: "too_large" });
  });
});
