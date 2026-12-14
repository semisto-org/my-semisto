import type { ReactNode } from "react";
import { Link } from "react-router";
import type { EverythingLink } from "../api/everything";

// Le lien d'une ligne de « Tout » : sa page React quand elle existe, la v1 sinon.
export function Lien({ lien, className, children }: { lien: EverythingLink; className: string; children: ReactNode }) {
  return "app" in lien ? (
    <Link to={lien.app} className={className}>
      {children}
    </Link>
  ) : (
    <a href={lien.v1} className={className}>
      {children}
    </a>
  );
}
