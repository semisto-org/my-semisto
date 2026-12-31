import type { ReactNode } from "react";
import { Link } from "react-router";
import type { EverythingLink } from "../api/everything";

// Le lien d'une ligne de « Tout » : sa page React quand elle existe, la v1 sinon.
export function AppLink({ link: link, className, children }: { link: EverythingLink; className: string; children: ReactNode }) {
  return "app" in link ? (
    <Link to={link.app} className={className}>
      {children}
    </Link>
  ) : (
    <a href={link.v1} className={className}>
      {children}
    </a>
  );
}
