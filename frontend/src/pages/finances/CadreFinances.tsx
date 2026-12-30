import { useEffect, useRef, type ReactNode } from "react";
import { Link, useLocation, useNavigate } from "react-router";
import type { UseQueryResult } from "@tanstack/react-query";
import { ApiError } from "../../api/client";
import type { FinancesFrame, Periods } from "../../api/finances";
import { useMe } from "../../api/me";
import { useAnnouncer } from "../../lib/announce";
import { useAnnonceDArrivee, useFocusALArrivee } from "../projet/annonceDArrivee";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { FiguresHeader } from "./FiguresHeader";

// The shell of the « Chiffres » pages that need the finance right: the shared
// header, the choice of structure when the hub has several, how fresh the figures
// are (before any figure when they are old), then at the foot how to read them.
// It also says the reserved access, the loading and the failure.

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
  actions,
}: {
  titre: string;
  lentille: boolean | null;
  requete: UseQueryResult<T>;
  children: (donnees: T) => ReactNode;
  // Un écran qui a un sens sans comptes (un formulaire) : rendu même vide.
  memeVide?: boolean;
  actions?: (donnees: T) => ReactNode;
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

  const page = donnees && !refuse ? donnees.title : titre;
  return (
    <div className="flex min-w-0 max-w-page flex-col gap-5 pb-10 md:gap-6">
      <FiguresHeader
        page={page === "Chiffres" ? null : page}
        lead={donnees && !refuse ? donnees.subtitle : null}
        finance={!refuse}
        h1={h1}
        actions={
          frame && (frame.structures.length > 0 || actions) ? (
            <>
              <Structures frame={frame} />
              {!frame.empty && donnees && actions?.(donnees)}
            </>
          ) : null
        }
      />

      {refuse ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">Ces chiffres sont réservés aux personnes qui y ont accès dans ce hub. Demande-le à un·e admin du hub.</p>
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
          <Fraicheur frame={frame} />
          {(memeVide || !frame.empty) && children(donnees)}
          <Pied frame={frame} />
        </>
      ) : null}
      <p role="status" className="sr-only" data-testid="finances-status">
        {dit}
      </p>
    </div>
  );
}

// A choice of the header, drawn as a white pill. It is the searchable list of the
// kit without its magnifier: these lists hold a few lines.
export function PillChoice({ label, options, value, onChoose, testId, className = "" }: { label: string; options: { valeur: string; libelle: string }[]; value: string; onChoose: (value: string) => void; testId: string; className?: string }) {
  return (
    <ListeCherchable
      etiquette={label}
      options={options}
      valeur={value}
      onChoisir={onChoose}
      testId={testId}
      compact
      className={`[&>input]:cursor-pointer [&>input]:rounded-full [&>input]:border-encre/15 [&>input]:pl-4 [&>input]:font-bold [&>input+span]:hidden ${className}`}
    />
  );
}

// Shown only when the hub has several structures. One without accounts can still
// be chosen: the page then says why it is empty.
function Structures({ frame }: { frame: FinancesFrame }) {
  const { pathname, search } = useLocation();
  const navigate = useNavigate();
  if (frame.structures.length === 0) return null;
  return (
    <PillChoice
      label="Structure"
      options={frame.structures.map((s) => ({ valeur: s.id, libelle: s.empty ? `${s.name} (vide)` : s.name }))}
      value={frame.structure_id}
      onChoose={(id) => {
        const params = new URLSearchParams(search);
        params.set("structure_id", id);
        void navigate(`${pathname}?${params}`);
      }}
      testId="finances-structures"
      className="w-[230px] max-w-full max-md:w-full"
    />
  );
}

const footLink = `inline-flex min-h-11 items-center font-bold text-prune underline underline-offset-2 hover:text-encre ${focus}`;

function Pied({ frame }: { frame: FinancesFrame }) {
  const { pathname } = useLocation();
  return (
    <footer className="flex flex-wrap items-center gap-x-5 gap-y-1 text-secondaire text-texte-discret" data-testid="finances-foot">
      {frame.freshness.state === "fresh" && <p className="m-0" data-testid="finances-fresh">{frame.freshness.text}</p>}
      {!pathname.endsWith("/method") && (
        <Link to={`/finances/method?structure_id=${frame.structure_id}`} className={footLink} data-testid="finances-method-link">
          Comment lire ces chiffres
        </Link>
      )}
      {frame.ask_url && (
        <a href={frame.ask_url} className={footLink} data-testid="finances-ask">
          Poser une question
        </a>
      )}
    </footer>
  );
}

// ISC-1512: impossible to miss when the statements are old.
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
  return null; // « fresh » is said at the foot of the page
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
