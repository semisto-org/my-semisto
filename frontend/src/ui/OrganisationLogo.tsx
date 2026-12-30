import { useState } from "react";
import { initials } from "./Avatar";

// The logo of an organisation (CRM, 2026-12-30), whole, never cropped, on white:
// a person is a coloured disc, an organisation is a white tile. Without a logo,
// or when it does not load, its initials on lavender. Decorative: the name is
// written beside it.
//
// `tile` is a square of `size` px (a row, a header). `banner` fills the width of
// a card, `size` high, and leaves the logo its own shape.
export function OrganisationLogo({ name, src, size = 40, shape = "tile" }: { name: string; src: string | null | undefined; size?: number; shape?: "tile" | "banner" }) {
  // A new address tries again.
  const [failed, setFailed] = useState<string | null>(null);
  const picture = src && failed !== src ? src : null;
  const banner = shape === "banner";
  const pad = banner ? 16 : Math.max(3, Math.round(size * 0.09));
  return (
    <span
      aria-hidden="true"
      data-logo={picture ? "" : undefined}
      className={`flex flex-none items-center justify-center overflow-hidden font-black ${picture ? `bg-white ${banner ? "" : "ring-1 ring-inset ring-encre/10"}` : "bg-tuile-lavande text-prune"}`}
      style={{
        width: banner ? "100%" : size,
        height: size,
        borderRadius: banner ? 0 : Math.round(size * 0.24),
        padding: picture ? pad : 0,
        fontSize: banner ? 30 : Math.round(size * 0.36),
      }}
    >
      {picture ? (
        <img src={picture} alt="" loading="lazy" decoding="async" onError={() => setFailed(picture)} className="block max-h-full max-w-full object-contain" />
      ) : (
        initials(name.replace(/^["'[(«\s]+/, ""))
      )}
    </span>
  );
}
