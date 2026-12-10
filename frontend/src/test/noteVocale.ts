import { vi } from "vitest";

// Un micro de poche pour les tests : MediaRecorder rend un blob au `stop()`, et
// getUserMedia une piste qu'on peut couper. Le navigateur de test n'a ni l'un ni l'autre.
export function simulerMicro() {
  Object.assign(URL, { createObjectURL: () => "blob:note", revokeObjectURL: () => {} });
  class FauxEnregistreur {
    state = "inactive";
    mimeType = "audio/webm;codecs=opus";
    ecouteurs: Record<string, (e: { data?: Blob }) => void> = {};
    addEventListener(n: string, f: (e: { data?: Blob }) => void) {
      this.ecouteurs[n] = f;
    }
    start() {
      this.state = "recording";
    }
    stop() {
      this.state = "inactive";
      this.ecouteurs.dataavailable?.({ data: new Blob(["son"], { type: "audio/webm" }) });
      this.ecouteurs.stop?.({});
    }
  }
  vi.stubGlobal("MediaRecorder", FauxEnregistreur);
  Object.defineProperty(navigator, "mediaDevices", {
    value: { getUserMedia: vi.fn().mockResolvedValue({ getTracks: () => [{ stop: vi.fn() }] }) },
    configurable: true,
  });
}
