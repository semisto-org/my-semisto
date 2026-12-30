import { vi } from "vitest";

// Un micro de poche pour les tests : MediaRecorder rend un blob au `stop()`, et
// getUserMedia une piste qu'on peut couper. Le navigateur de test n'a ni l'un ni l'autre.
export function simulateMicrophone() {
  Object.assign(URL, { createObjectURL: () => "blob:note", revokeObjectURL: () => {} });
  class FalseRecorder {
    state = "inactive";
    mimeType = "audio/webm;codecs=opus";
    listeners: Record<string, (e: { data?: Blob }) => void> = {};
    addEventListener(n: string, f: (e: { data?: Blob }) => void) {
      this.listeners[n] = f;
    }
    start() {
      this.state = "recording";
    }
    stop() {
      this.state = "inactive";
      this.listeners.dataavailable?.({ data: new Blob(["son"], { type: "audio/webm" }) });
      this.listeners.stop?.({});
    }
  }
  vi.stubGlobal("MediaRecorder", FalseRecorder);
  Object.defineProperty(navigator, "mediaDevices", {
    value: { getUserMedia: vi.fn().mockResolvedValue({ getTracks: () => [{ stop: vi.fn() }] }) },
    configurable: true,
  });
}
