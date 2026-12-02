import { describe, expect, it } from "vitest";
import { checksumDe, enBase64, Md5 } from "./md5";

const hex = (o: Uint8Array) => [...o].map((x) => x.toString(16).padStart(2, "0")).join("");
const texte = (s: string) => new TextEncoder().encode(s);

describe("md5", () => {
  it("les vecteurs de la RFC 1321", () => {
    expect(hex(new Md5().digest())).toBe("d41d8cd98f00b204e9800998ecf8427e");
    expect(hex(new Md5().update(texte("abc")).digest())).toBe("900150983cd24fb0d6963f7d28e17f72");
    expect(hex(new Md5().update(texte("12345678901234567890123456789012345678901234567890123456789012345678901234567890")).digest())).toBe(
      "57edf4a22be3c955ac49da2e2107b67a",
    );
  });

  it("par morceaux, le même condensé qu'en un bloc", () => {
    const tout = texte("x".repeat(200) + "fin de la forêt comestible");
    const md5 = new Md5();
    for (let i = 0; i < tout.length; i += 37) md5.update(tout.subarray(i, i + 37));
    expect(hex(md5.digest())).toBe(hex(new Md5().update(tout).digest()));
  });

  it("le checksum d'un fichier, en base64 comme ActiveStorage", async () => {
    expect(await checksumDe(new Blob(["abc"]))).toBe(enBase64(new Md5().update(texte("abc")).digest()));
    expect(await checksumDe(new Blob(["abc"]))).toBe("kAFQmDzST7DWlj99KOF/cg==");
  });
});
