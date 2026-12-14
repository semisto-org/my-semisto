import { useEffect, useRef, type ReactNode } from "react";
import { Link, useLocation } from "react-router";
import type { UseQueryResult } from "@tanstack/react-query";
import { ApiError } from "../../api/client";
import type { FinancesFrame, Periods } from "../../api/finances";
import { useMe } from "../../api/me";
import { useAnnouncer } from "../../lib/announce";
import { useAnnonceDArrivee, useFocusALArrivee } from "../projet/annonceDArrivee";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";

// La coquille de la lentille Finances (v1 `financio/_header`) : l'en-tête et
// « Poser une question », la navigation de la lentille (les écrans pas encore
// refaits s'ouvrent en v1, la structure avec), le choix de la structure (des
// liens, qui se partagent), puis la fraîcheur des chiffres, avant tout chiffre.
// Elle dit aussi l'accès réservé, le chargement et l'échec.

// Sans le droit, ni requête ni écran (le serveur refuserait de toute façon).
export function useLentilleFinances() {
  const me = useMe();
  return me.data ? me.data.grants.includes("financio") : null;
}

export function CadreFinances<T extends { frame: FinancesFrame; title: string; subtitle: string }>({
  titre,
  lentille,
  requete,
  children,
  memeVide = false,
}: {
  titre: string;
  lentille: boolean | null;
  requete: UseQueryResult<T>;
  children: (donnees: T) => ReactNode;
  // Un écran qui a un sens sans comptes (un formulaire) : rendu même vide.
  memeVide?: boolean;
}) {
  const h1 = useRef<HTMLHeadingElement>(null);
  const refuse = lentille === false || (requete.error instanceof ApiError && requete.error.status === 403);
  const donnees = requete.data;
  const frame = donnees && !refuse ? donnees.frame : null;
  useFocusALArrivee(frame ? "pret" : null, h1);

  // Changer de structure ne change pas le titre : le dire.
  const [dit, annoncer] = useAnnouncer();
  // L'annonce laissée par l'écran d'avant (« Dépense prévue signalée… »).
  useAnnonceDArrivee(Boolean(frame), h1, annoncer);
  const structure = frame?.structure_name ?? null;
  const vue = useRef<string | null>(null);
  useEffect(() => {
    if (!structure || requete.isPlaceholderData) return;
    if (vue.current && vue.current !== structure) annoncer(`Structure : ${structure}`);
    vue.current = structure;
  }, [structure, requete.isPlaceholderData, annoncer]);

  return (
    <div className="flex min-w-0 max-w-[1280px] flex-col gap-5">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <div className="min-w-0">
          <p className="m-0 text-sm font-bold text-prune">Finances</p>
          <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.6rem)] font-black leading-tight text-encre focus:outline-none">
            {donnees && !refuse ? donnees.title : titre}
          </h1>
          {donnees && !refuse && <p className="mb-0 mt-1 max-w-3xl text-sm text-texte-discret">{donnees.subtitle}</p>}
        </div>
        {frame?.ask_url && (
          <a href={frame.ask_url} className={`${bouton} border border-prune/20 bg-white text-prune hover:bg-survol-liste`} data-testid="finances-ask">
            Poser une question
          </a>
        )}
      </header>

      {refuse ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">Finances est réservé aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : requete.isError && !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger cette page.</p>
          <button
            type="button"
            onClick={() => {
              void requete.refetch().then(() => h1.current?.focus());
            }}
            className={`${bouton} bg-encre text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : donnees && frame ? (
        <>
          <Navigation frame={frame} />
          <Structures frame={frame} />
          <Fraicheur frame={frame} />
          {(memeVide || !frame.empty) && children(donnees)}
        </>
      ) : null}
      <p role="status" className="sr-only" data-testid="finances-status">
        {dit}
      </p>
    </div>
  );
}

function Navigation({ frame }: { frame: FinancesFrame }) {
  return (
    <nav aria-label="Sections de la lentille Finances" className="relative -mx-4 overflow-x-auto px-4 pb-1 sm:mx-0 sm:px-0" data-testid="finances-nav">
      <ul className="m-0 flex list-none gap-1.5 p-0 sm:flex-wrap">
        {frame.nav.map((entry) => (
          <li key={entry.key} className="flex-none">
            <Lien
              url={entry.url}
              aria-current={entry.current ? "page" : undefined}
              className={`inline-flex min-h-11 items-center rounded-full px-4 text-sm font-semibold no-underline ${focus} ${
                entry.current ? "bg-encre text-white" : "border border-encre/10 bg-white text-encre-douce hover:border-prune/40 hover:text-encre"
              }`}
            >
              {entry.label}
            </Lien>
          </li>
        ))}
      </ul>
    </nav>
  );
}

// Rendu seulement si le hub tient plus d'une structure. Une structure sans
// comptes reste choisissable (l'écran dit pourquoi il est vide), mais se lit grisée.
function Structures({ frame }: { frame: FinancesFrame }) {
  const { pathname, search } = useLocation();
  if (frame.structures.length === 0) return null;
  const vers = (id: string) => {
    const params = new URLSearchParams(search);
    params.set("structure_id", id);
    return `${pathname}?${params}`;
  };
  return (
    <div role="group" aria-labelledby="finances-structure-label" className="flex flex-wrap items-center gap-2" data-testid="finances-structures">
      <span id="finances-structure-label" className="mr-1 text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret">
        Structure
      </span>
      {frame.structures.map((s) => {
        const actif = s.id === frame.structure_id;
        return (
          <Link
            key={s.id}
            to={vers(s.id)}
            aria-current={actif ? "true" : undefined}
            className={`inline-flex min-h-11 items-center gap-1.5 rounded-md border px-3 text-sm font-semibold no-underline ${focus} ${
              actif ? "border-encre bg-encre text-white" : `border-encre/10 bg-white hover:border-prune/40 ${s.empty ? "text-texte-discret" : "text-encre"}`
            }`}
            data-testid={`finances-structure-${s.id}`}
          >
            {s.name}
            {s.empty && (
              <span className={`text-xs font-medium ${actif ? "text-white/80" : "text-texte-discret"}`}>
                <span className="sr-only">, </span>vide<span className="sr-only"> : pas encore de comptes pour cette structure</span>
              </span>
            )}
          </Link>
        );
      })}
    </div>
  );
}

// ISC-1512 : discrète quand les relevés sont à jour, impossible à manquer sinon.
function Fraicheur({ frame }: { frame: FinancesFrame }) {
  const f = frame.freshness;
  if (f.state === "empty")
    return (
      <div className="rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce" data-testid="finances-empty-structure">
        <strong className="font-semibold">{f.title}</strong> {f.text}
      </div>
    );
  if (f.state === "stale")
    return (
      <div className="flex items-start gap-3 rounded-xl border border-ton-attention/20 bg-tuile-ble px-4 py-3" data-testid="finances-stale">
        <span aria-hidden="true" className="mt-1.5 h-2.5 w-2.5 flex-none rounded-full bg-point-miel ring-[1.5px] ring-encre" />
        <p className="m-0 text-sm leading-relaxed text-ton-attention">
          <strong className="font-semibold">{f.title}</strong> {f.text}
        </p>
      </div>
    );
  if (f.state === "fresh")
    return (
      <p className="m-0 text-sm text-texte-discret" data-testid="finances-fresh">
        {f.text}
      </p>
    );
  return null;
}

// Le choix de la période (v1 `financio/_period_switcher`) : des liens qui
// gardent la structure et les filtres, et ramènent à la première page.
export function Periodes({ periods }: { periods: Periods }) {
  const { pathname, search } = useLocation();
  // Une autre période est dite quand ses chiffres sont arrivés (les données
  // précédentes restent affichées jusque-là), jamais à l'arrivée sur l'écran.
  const courante = periods.items.find((p) => p.current);
  const precedente = useRef(courante?.key);
  const [dit, annoncer] = useAnnouncer();
  useEffect(() => {
    if (!courante || precedente.current === courante.key) return;
    precedente.current = courante.key;
    annoncer(`${periods.label} : ${courante.label}`);
  }, [courante, periods.label, annoncer]);
  const vers = (key: string) => {
    const params = new URLSearchParams(search);
    params.set("period", key);
    params.delete("page");
    return `${pathname}?${params}`;
  };
  return (
    <div role="group" aria-labelledby="finances-period-label" className="flex flex-wrap items-center gap-2" data-testid="finances-periods">
      <span id="finances-period-label" className="mr-1 text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret">
        {periods.label}
      </span>
      {periods.items.map((p) => (
        <Link
          key={p.key}
          to={vers(p.key)}
          aria-current={p.current ? "true" : undefined}
          className={`inline-flex min-h-11 items-center rounded-md border px-3 text-sm font-semibold no-underline ${focus} ${
            p.current ? "border-encre bg-encre text-white" : "border-encre/10 bg-white text-encre-douce hover:border-prune/40"
          }`}
          data-testid={`finances-period-${p.key}`}
        >
          {p.label}
        </Link>
      ))}
      <span role="status" className="sr-only" data-testid="finances-periods-status">
        {dit}
      </span>
    </div>
  );
}
