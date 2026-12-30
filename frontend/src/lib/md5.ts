// MD5 incrémental, pour le `checksum` qu'exige l'envoi direct d'ActiveStorage
// (base64 du condensé binaire, comme `openssl md5 -binary | base64`). Le
// fichier se lit par tranches : une vidéo de 100 Mo ne tient jamais en mémoire
// d'un bloc. Pas de dépendance : l'algorithme tient ici (RFC 1321).

const S = [7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21];
const K = Array.from({ length: 64 }, (_, i) => Math.floor(Math.abs(Math.sin(i + 1)) * 2 ** 32) >>> 0);

export class Md5 {
  private h = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476];
  private remainder = new Uint8Array(64);
  private inRemainder = 0;
  private length = 0;

  update(bytes: Uint8Array): this {
    this.length += bytes.length;
    let i = 0;
    if (this.inRemainder > 0) {
      const n = Math.min(64 - this.inRemainder, bytes.length);
      this.remainder.set(bytes.subarray(0, n), this.inRemainder);
      this.inRemainder += n;
      i = n;
      if (this.inRemainder < 64) return this;
      this.block(this.remainder, 0);
      this.inRemainder = 0;
    }
    for (; i + 64 <= bytes.length; i += 64) this.block(bytes, i);
    if (i < bytes.length) {
      this.remainder.set(bytes.subarray(i), 0);
      this.inRemainder = bytes.length - i;
    }
    return this;
  }

  digest(): Uint8Array {
    const bits = this.length * 8;
    const end = new Uint8Array(((this.inRemainder + 8) >> 6) * 64 + 64 - this.inRemainder);
    end[0] = 0x80;
    const view = new DataView(end.buffer);
    view.setUint32(end.length - 8, bits >>> 0, true);
    view.setUint32(end.length - 4, Math.floor(bits / 2 ** 32), true);
    const length = this.length;
    this.update(end);
    this.length = length;
    const output = new Uint8Array(16);
    const v = new DataView(output.buffer);
    this.h.forEach((x, j) => v.setUint32(j * 4, x, true));
    return output;
  }

  private block(o: Uint8Array, start: number) {
    const m = new Array<number>(16);
    for (let j = 0; j < 16; j++) {
      const k = start + j * 4;
      m[j] = (o[k]! | (o[k + 1]! << 8) | (o[k + 2]! << 16) | (o[k + 3]! << 24)) >>> 0;
    }
    let [a, b, c, d] = this.h as [number, number, number, number];
    for (let i = 0; i < 64; i++) {
      let f: number;
      let g: number;
      if (i < 16) {
        f = (b & c) | (~b & d);
        g = i;
      } else if (i < 32) {
        f = (d & b) | (~d & c);
        g = (5 * i + 1) % 16;
      } else if (i < 48) {
        f = b ^ c ^ d;
        g = (3 * i + 5) % 16;
      } else {
        f = c ^ (b | ~d);
        g = (7 * i) % 16;
      }
      const t = d;
      d = c;
      c = b;
      const x = (a + f + K[i]! + m[g]!) >>> 0;
      b = (b + ((x << S[i]!) | (x >>> (32 - S[i]!)))) >>> 0;
      a = t;
    }
    this.h = [(this.h[0]! + a) >>> 0, (this.h[1]! + b) >>> 0, (this.h[2]! + c) >>> 0, (this.h[3]! + d) >>> 0];
  }
}

export const inBase64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes));

const TRANCHE = 2 * 1024 * 1024;

// `Blob.arrayBuffer` partout où il existe ; FileReader sinon (vieux Safari, jsdom).
const read = (b: Blob): Promise<ArrayBuffer> =>
  typeof b.arrayBuffer === "function"
    ? b.arrayBuffer()
    : new Promise((ok, ko) => {
        const r = new FileReader();
        r.onload = () => ok(r.result as ArrayBuffer);
        r.onerror = () => ko(r.error);
        r.readAsArrayBuffer(b);
      });

// Le checksum d'un fichier, tranche par tranche ; `signal` l'interrompt.
export async function checksumOf(file: Blob, signal?: AbortSignal): Promise<string> {
  const md5 = new Md5();
  for (let start = 0; start < file.size; start += TRANCHE) {
    if (signal?.aborted) throw new DOMException("Envoi annulé", "AbortError");
    md5.update(new Uint8Array(await read(file.slice(start, start + TRANCHE))));
  }
  return inBase64(md5.digest());
}
