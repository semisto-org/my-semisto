import { useLayoutEffect, useRef, type ReactNode, type RefObject } from "react";
import { Link } from "react-router";
import type { OngletSession, PageSession } from "../../api/academySession";
import { plage } from "../../lib/dates";

// L'en-tête d'une session Academy et ses onglets, partagés par les pages v2 de
// la session (Inscrit·es, Présences, Jour J), comme `_session_header` en v1 :
// parcours, type, nom, dates, lieu, animateur·rices, le bouton du Jour J quand
// une séance a lieu aujourd'hui, puis les onglets (v2 par le routeur, v1 sinon).

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const pastille = "inline-flex items-center rounded-full px-2.5 py-0.5 text-xs font-semibold ring-1 ring-inset";

const MILLIERS = "\u202f";
// « 1 450 € », « 12,50 € » : les montants comme la v1 (`eur_cents`), sans décimales inutiles.
export function euros(cents: number): string {
  const absolu = Math.abs(Math.round(cents));
  const entier = Math.floor(absolu / 100)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, MILLIERS);
  const reste = absolu % 100;
  return `${cents < 0 ? "−" : ""}${entier}${reste ? `,${String(reste).padStart(2, "0")}` : ""}\u00a0€`;
}

const jourLong = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));

export function dates(du: string | null, au: string | null): string | null {
  if (!du) return null;
  return !au || au === du ? jourLong(du) : plage(du, au);
}

// Un lien de l'API : l'écran v2 par le routeur, l'écran v1 par un rechargement.
export function Lien({ url, className, children, ...reste }: { url: string; className?: string; children: ReactNode } & Record<string, unknown>) {
  if (url.startsWith("/app/")) {
    return (
      <Link to={url.slice(4) || "/"} className={className} {...reste}>
        {children}
      </Link>
    );
  }
  return (
    <a href={url} className={className} {...reste}>
      {children}
    </a>
  );
}

const PARCOURS: Record<string, string> = {
  preparing: "bg-white text-encre-douce ring-encre/14",
  done: "bg-encre/7 text-encre-douce ring-encre/10",
  closed: "bg-encre/7 text-encre-douce ring-encre/10",
  open: "bg-tuile-lavande text-encre ring-prune/20",
  confirmed: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  running: "bg-tuile-ble text-ton-attention ring-ton-attention/20",
  cancelled: "bg-tuile-rose text-ton-erreur ring-ton-erreur/15",
};

export type EnteteDeSession = { session: PageSession["session"]; onglets: OngletSession[]; reglages: string | null };

export function EnteteSession({
  entete,
  actif,
  titre,
  jourJ = true,
  children,
}: {
  entete: EnteteDeSession;
  actif: string;
  titre?: RefObject<HTMLHeadingElement | null>;
  // Le bouton du Jour J n'a pas lieu d'être sur la page du Jour J elle-même.
  jourJ?: boolean;
  children?: ReactNode;
}) {
  const s = entete.session;
  const tabs = useRef<HTMLDivElement>(null);
  // On a phone the row scrolls: the page we are on must be visible in it. Horizontal only, never the page.
  useLayoutEffect(() => {
    const row = tabs.current;
    const current = row?.querySelector<HTMLElement>('[aria-current="page"]');
    if (row && current) row.scrollLeft = Math.max(0, current.offsetLeft - (row.clientWidth - current.offsetWidth) / 2);
  }, [actif]);
  const salons = s.salons ?? [];
  const meta = [dates(s.du, s.au), s.lieu, s.animateurs.length ? s.animateurs.join(", ") : null].filter(Boolean) as string[];
  return (
    <>
      <header className="flex flex-wrap items-end justify-between gap-x-8 gap-y-4" data-testid="session-entete">
        <div className="min-w-0">
          <div className="mb-2 flex flex-wrap items-center gap-2">
            <span className={`${pastille} ${PARCOURS[s.parcours.cle] ?? PARCOURS.preparing}`} data-testid="parcours">
              {s.parcours.libelle}
            </span>
            {s.type && (
              <Lien url={s.type.url} className={`inline-flex min-h-11 items-center gap-1.5 text-xs font-bold uppercase tracking-[0.13em] text-texte-discret no-underline hover:text-encre ${focus}`}>
                <span aria-hidden="true" className="h-2 w-2 flex-none rounded-full" style={{ background: s.type.couleur ?? "var(--color-pole-academy)" }} />
                {s.type.nom}
              </Lien>
            )}
          </div>
          <h1 ref={titre} tabIndex={-1} className="m-0 break-words text-[clamp(1.75rem,5vw,2.5rem)] font-extrabold leading-tight tracking-tight text-encre outline-none">
            {s.nom}
          </h1>
          {(meta.length > 0 || salons.length > 0) && (
            <p className="m-0 mt-1 text-texte-discret">
              {meta.join(" · ")}
              {/* Le salon de la session, dans la Messagerie (demande de la coordination Academy). */}
              {salons.map((salon, i) => (
                <span key={salon.url} data-testid="session-salon">
                  {meta.length > 0 || i > 0 ? " · " : ""}
                  <Lien url={salon.url} className={`font-semibold text-prune underline underline-offset-2 hover:text-encre ${focus}`}>
                    {salons.length === 1 ? "Salon de la session" : `Salon « ${salon.nom} »`}
                  </Lien>
                </span>
              ))}
            </p>
          )}
        </div>

        {jourJ && s.jour_j && (
          <Lien url={s.jour_j} className={`${bouton} w-full bg-encre text-white sm:w-auto`}>
            C'est aujourd'hui : ouvrir le Jour J
          </Lien>
        )}

        {children}
      </header>

      {/* Sous md, les onglets défilent, avec un fondu au bord droit pour le dire ; à partir de md, ils passent à la ligne. */}
      <nav aria-label="Pages de la session" data-help="session-tabs" className="relative -mt-2 border-b border-encre/10">
        <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 right-0 z-[1] w-8 bg-gradient-to-l from-[var(--color-canevas)] to-transparent md:hidden" />
        <div ref={tabs} className="flex items-end gap-x-5 overflow-x-auto pr-8 [scrollbar-width:none] md:flex-wrap md:overflow-visible md:pr-0">
          {entete.onglets.map((o) => {
            const courant = o.cle === actif;
            return (
              <Lien
                key={o.cle}
                url={o.url}
                aria-current={courant ? "page" : undefined}
                // Le chiffre de l'onglet se lit séparé du libellé : « Tâches (3) », « Bilan, solde 1 250 € ».
                aria-label={o.solde_cents !== null ? `${o.libelle}, solde ${euros(o.solde_cents)}` : o.compte !== null ? `${o.libelle} (${o.compte})` : undefined}
                className={`-mb-px inline-flex min-h-11 min-w-11 flex-none items-center justify-center gap-1.5 border-b-2 text-[15px] no-underline ${focus} ${
                  courant ? "border-prune font-bold text-encre" : "border-transparent text-texte-discret hover:text-encre"
                }`}
              >
                {o.libelle}
                {o.solde_cents !== null ? (
                  <span className={`text-sm font-semibold tabular-nums ${o.solde_cents < 0 ? "text-ton-erreur" : o.solde_cents > 0 ? "text-encre" : "text-texte-discret"}`}>
                    {euros(o.solde_cents)}
                  </span>
                ) : (
                  o.compte !== null && (
                    <span className="rounded-full bg-encre/7 px-1.5 text-xs font-semibold tabular-nums text-encre-douce">
                      {o.compte}
                    </span>
                  )
                )}
              </Lien>
            );
          })}
          {entete.reglages && (
            <Lien
              url={entete.reglages}
              // Une sous-page des réglages (« Prix ») garde l'onglet marqué, sans se dire la page même.
              aria-current={actif === "reglages" ? "page" : actif.startsWith("reglages/") ? "true" : undefined}
              className={`-mb-px ml-auto inline-flex min-h-11 flex-none items-center border-b-2 text-[15px] no-underline ${focus} ${
                actif === "reglages" || actif.startsWith("reglages/") ? "border-prune font-bold text-encre" : "border-transparent text-texte-discret hover:text-encre"
              }`}
            >
              Réglages
            </Lien>
          )}
        </div>
      </nav>
    </>
  );
}
