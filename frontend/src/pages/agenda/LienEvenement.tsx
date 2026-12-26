import type { ReactNode } from "react";
import type { Evenement } from "../../api/agenda";
import { ouvrirRecording } from "../../lib/v1";
import { useClicPanneau } from "./PanneauEvenement";

// The door of an event: its side panel when it can be opened, else the activity's page on the website, else nothing.
export function LienEvenement({ e, children, className }: { e: Evenement; children: ReactNode; className?: string }) {
  const clic = useClicPanneau();
  if (e.openable) {
    return (
      <a href={ouvrirRecording(e.id)} className={className} onClick={clic(e)}>
        {children}
      </a>
    );
  }
  if (e.website_url) {
    return (
      <a href={e.website_url} className={className} target="_blank" rel="noreferrer noopener">
        {children}
        <span className="sr-only"> (page de l'activité, nouvel onglet)</span>
      </a>
    );
  }
  if (e.mail_url) {
    return (
      <a href={e.mail_url} className={className}>
        {children}
        <span className="sr-only"> (ouvrir l'email)</span>
      </a>
    );
  }
  return <span className={className}>{children}</span>;
}
