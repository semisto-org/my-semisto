import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { Link, useLocation } from "react-router";
import type { UseQueryResult } from "@tanstack/react-query";
import { ApiError } from "../../api/client";
import type { AccueilAdministratif, Barre, ContexteAdministratif, EntreeBarre } from "../../api/administratif";
import { useMe } from "../../api/me";
import { Breadcrumb } from "../../ui/Navigation";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";

// La coquille d'Administratif (v1 `administratio/_barre_contenu` + `_header`) :
// la barre de la lentille, avec la structure et l'exercice en tête puis les
// cinq groupes d'écrans, et l'en-tête de l'écran (titre, sous-titre, gestes).
// Les écrans pas encore refaits s'ouvrent en v1 (rechargement complet), la
// structure et l'exercice avec. Pas de texte d'intro. Elle dit aussi l'accès
// réservé, le chargement et l'échec.

const ACCENT = "var(--color-pole-heroes)";

// Sans la lentille, ni requête ni écran (le serveur refuserait de toute façon).
export function useLentilleAdministratif() {
  const me = useMe();
  return me.data ? me.data.grants.includes("administratio") : null;
}

type Donnees = Pick<AccueilAdministratif, "barre" | "contexte">;

export function CadreAdministratif<T extends Donnees>({
  titre,
  sousTitre,
  ecran,
  lentille,
  requete,
  actions,
  structureRequise = false,
  nonFiltre = false,
  children,
}: {
  titre: string;
  sousTitre?: (donnees: T) => string;
  ecran: string;
  lentille: boolean | null;
  requete: UseQueryResult<T>;
  actions?: (donnees: T) => ReactNode;
  // L'écran regarde toujours UNE structure (TVA, caisse) : pas de « Toutes ».
  structureRequise?: boolean;
  // L'écran ne lit ni la structure ni l'exercice (la boîte Peppol) : les choix
  // restent proposés (ils suivent la personne d'un écran à l'autre) et le disent.
  // `"exercice"` : l'écran filtre par structure mais ne lit pas l'exercice (les Membres : une
  // adhésion n'a pas de date de pièce) ; seule la barre d'exercice le dit.
  nonFiltre?: boolean | "exercice";
  children: (donnees: T) => ReactNode;
}) {
  const h1 = useRef<HTMLHeadingElement>(null);
  const refuse = lentille === false || (requete.error instanceof ApiError && requete.error.status === 403);
  const donnees = requete.data;

  return (
    <div className="flex min-w-0 max-w-[1280px] flex-col gap-6 lg:grid lg:grid-cols-[15rem_minmax(0,1fr)] lg:items-start lg:gap-10">
      {donnees && !refuse ? <BarreAdministratif barre={donnees.barre} contexte={donnees.contexte} ecran={ecran} structureRequise={structureRequise} nonFiltre={nonFiltre} /> : <div className="hidden lg:block" />}

      <div className="flex min-w-0 flex-col gap-6">
        <Breadcrumb
          items={[
            { libelle: "Administratif", to: ecran === "overview" ? undefined : "/administratif" },
            { libelle: titre },
          ]}
        />
        <header className="flex flex-wrap items-end justify-between gap-4">
          <div className="min-w-0">
            <p className="m-0 text-sm font-bold" style={{ color: ACCENT }}>
              Administratif
            </p>
            <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.6rem)] font-black leading-tight text-encre focus:outline-none">
              {titre}
            </h1>
            {donnees && !refuse && sousTitre && <p className="mb-0 mt-1 text-sm text-texte-discret">{sousTitre(donnees)}</p>}
          </div>
          {donnees && !refuse && actions && <div className="flex flex-wrap items-center gap-2">{actions(donnees)}</div>}
        </header>

        {refuse ? (
          <div role="alert" className={`${carte} p-6`}>
            <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
            <p className="mb-0 mt-2 text-encre-douce">Administratif est réservé aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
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
        ) : donnees ? (
          children(donnees)
        ) : null}
      </div>
    </div>
  );
}

// ── La barre ───────────────────────────────────────────────────────────────

function BarreAdministratif({
  barre,
  contexte,
  ecran,
  structureRequise,
  nonFiltre,
}: {
  barre: Barre;
  contexte: ContexteAdministratif;
  ecran: string;
  structureRequise: boolean;
  nonFiltre: boolean | "exercice";
}) {
  const [ouverte, setOuverte] = useState(false);
  const idNav = useId();
  const location = useLocation();
  // Changer d'écran ou de choix referme la navigation du téléphone.
  useEffect(() => setOuverte(false), [location.pathname, location.search]);

  return (
    <aside className={`${carte} flex min-w-0 flex-col gap-3 p-3 lg:sticky lg:top-6`} aria-label="Administratif">
      <ChoixStructure contexte={contexte} requise={structureRequise} nonFiltre={nonFiltre === true} />
      <ChoixExercice contexte={contexte} nonFiltre={nonFiltre !== false} />
      <button
        type="button"
        aria-expanded={ouverte}
        aria-controls={idNav}
        onClick={() => setOuverte((o) => !o)}
        className={`flex min-h-11 items-center justify-between rounded-xl border border-encre/10 px-3 text-[15px] font-bold text-encre lg:hidden ${focus}`}
      >
        Sections d'Administratif
        <span aria-hidden="true">{ouverte ? "▴" : "▾"}</span>
      </button>
      <nav id={idNav} aria-label="Sections d'Administratif" className={`${ouverte ? "flex" : "hidden"} flex-col gap-1 lg:flex`}>
        <EntreeDeBarre entree={barre.accueil} actif={ecran === barre.accueil.cle} />
        {barre.groupes.map((groupe) => (
          <div key={groupe.cle} data-testid={`groupe-${groupe.cle}`}>
            {/* Un libellé de groupe, pas un titre : la barre précède le titre de l'écran. */}
            <p id={`${idNav}-${groupe.cle}`} className="mb-1 mt-3 px-3 text-xs font-bold text-texte-discret">
              {groupe.libelle}
            </p>
            <ul aria-labelledby={`${idNav}-${groupe.cle}`} className="m-0 flex list-none flex-col gap-0.5 p-0">
              {groupe.entrees.map((e) => (
                <li key={e.cle}>
                  <EntreeDeBarre entree={e} actif={ecran === e.cle} />
                </li>
              ))}
            </ul>
          </div>
        ))}
        <ul className="m-0 mt-3 flex list-none flex-col gap-0.5 border-t border-encre/10 p-0 pt-3">
          {barre.reglages.map((e) => (
            <li key={e.cle}>
              <EntreeDeBarre entree={e} actif={ecran === e.cle} />
            </li>
          ))}
        </ul>
      </nav>
    </aside>
  );
}

function EntreeDeBarre({ entree, actif }: { entree: EntreeBarre; actif: boolean }) {
  return (
    <Lien
      url={entree.url}
      aria-current={actif ? "page" : undefined}
      data-testid={`entree-${entree.cle}`}
      className={`flex min-h-11 items-center gap-2 rounded-xl px-3 text-[15px] no-underline ${focus} ${
        actif ? "bg-[var(--color-pole-heroes-teinte)] font-bold text-[var(--color-pole-heroes)]" : "text-encre hover:bg-survol-liste"
      }`}
    >
      <span className="min-w-0 flex-1 truncate">{entree.libelle}</span>
      {entree.badge ? <span className="sr-only">, </span> : null}
      {entree.badge ? (
        <span className="flex-none rounded-full bg-[var(--color-pole-heroes)] px-2 text-xs font-bold leading-5 text-white">
          {entree.badge}
          <span className="sr-only"> en attente</span>
        </span>
      ) : null}
    </Lien>
  );
}

// ── Structure et exercice : une liste de liens qu'on déplie ─────────────────
// Le choix réécrit l'adresse de l'écran ; rien ne s'enregistre en choisissant
// (l'exercice est retenu par la session, comme en v1, à la lecture suivante).

function avec(search: string, changements: Record<string, string | null>): string {
  const params = new URLSearchParams(search);
  for (const [cle, valeur] of Object.entries(changements)) {
    if (valeur === null) params.delete(cle);
    else params.set(cle, valeur);
  }
  const q = params.toString();
  return q ? `?${q}` : "";
}

function Deroulant({
  libelle,
  valeur,
  detail,
  choix,
  testid,
}: {
  libelle: string;
  valeur: string;
  detail: string;
  choix: { cle: string; libelle: string; detail?: string; vers: string; actif: boolean }[];
  testid: string;
}) {
  const [ouvert, setOuvert] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const id = useId();
  const location = useLocation();
  const fermer = () => {
    setOuvert(false);
    declencheur.current?.focus();
  };
  useEffect(() => setOuvert(false), [location.search]);

  return (
    <div
      className="relative"
      data-testid={testid}
      // Le focus qui quitte la liste (Tab, clic ailleurs) la referme, sans le reprendre.
      onBlur={(e) => {
        if (ouvert && !e.currentTarget.contains(e.relatedTarget as Node | null)) setOuvert(false);
      }}
      onKeyDown={(e) => {
        if (e.key === "Escape" && ouvert) {
          e.stopPropagation();
          fermer();
        }
      }}
    >
      <button
        ref={declencheur}
        type="button"
        aria-expanded={ouvert}
        aria-controls={id}
        onClick={() => setOuvert((o) => !o)}
        className={`flex min-h-11 w-full items-center gap-2 rounded-xl border border-filet-champ bg-white px-3 py-1.5 text-left ${focus}`}
      >
        <span className="flex min-w-0 flex-1 flex-col leading-tight">
          <span className="text-xs text-texte-discret">{libelle}</span>
          <span className="truncate text-[15px] font-bold text-encre">{valeur}</span>
          <span className="truncate text-xs text-texte-discret">{detail}</span>
        </span>
        <span aria-hidden="true" className="flex-none text-texte-discret">
          {ouvert ? "▴" : "▾"}
        </span>
      </button>
      {ouvert && (
        <ul id={id} className="m-0 mt-1 flex max-h-80 list-none flex-col gap-0.5 overflow-y-auto rounded-xl border border-encre/10 bg-white p-1">
          {choix.map((c) => (
            <li key={c.cle}>
              <Link
                to={c.vers}
                aria-current={c.actif ? "true" : undefined}
                onClick={() => {
                  // Le bouton reprend le focus : la liste qui se ferme ne le perd pas.
                  setOuvert(false);
                  requestAnimationFrame(() => declencheur.current?.focus());
                }}
                className={`flex min-h-11 items-center gap-2 rounded-lg px-3 text-[15px] text-encre no-underline hover:bg-survol-liste ${focus} ${c.actif ? "font-bold" : ""}`}
              >
                <span className="min-w-0 flex-1 truncate">{c.libelle}</span>
                {c.detail && <span className="flex-none text-xs text-texte-discret">{c.detail}</span>}
                {c.actif && (
                  <span aria-hidden="true" className="flex-none" style={{ color: ACCENT }}>
                    ✓
                  </span>
                )}
              </Link>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

const NON_FILTRE = "Non filtré ici";

function ChoixStructure({ contexte, requise, nonFiltre }: { contexte: ContexteAdministratif; requise: boolean; nonFiltre: boolean }) {
  const { search, pathname } = useLocation();
  const { structures, structure } = contexte;
  const affichee = structure ?? (structures.length === 1 ? structures[0]! : null);
  const nom = affichee?.nom ?? "Toutes les structures";
  if (structures.length < 2) {
    return (
      <p className="m-0 flex min-h-11 flex-col justify-center rounded-xl px-3 leading-tight" data-testid="structure">
        <span className="text-xs text-texte-discret">Structure</span>
        <span className="truncate text-[15px] font-bold text-encre">{nom}</span>
        {nonFiltre && <span className="truncate text-xs text-texte-discret">{NON_FILTRE}</span>}
      </p>
    );
  }
  const choix = [
    ...(requise ? [] : [{ cle: "toutes", libelle: "Toutes les structures", vers: pathname + avec(search, { structure_id: null }), actif: !structure }]),
    ...structures.map((s) => ({ cle: String(s.id), libelle: s.nom, vers: pathname + avec(search, { structure_id: String(s.id) }), actif: structure?.id === s.id })),
  ];
  const detail = nonFiltre ? NON_FILTRE : requise ? "Déclarante" : structure ? "Filtre de cet écran" : `${structures.length} structures`;
  return <Deroulant libelle="Structure" valeur={nom} detail={detail} choix={choix} testid="structure" />;
}

const SANS_PERIODE = { periode: null, quarter: null, piece: null };

function ChoixExercice({ contexte, nonFiltre }: { contexte: ContexteAdministratif; nonFiltre: boolean }) {
  const { search, pathname } = useLocation();
  const { exercice, exercices } = contexte;
  const annee = new Date().getFullYear();
  const statut = (a: number) => (exercices.find((e) => e.annee === a)?.cloture ? "Clôturé" : a === annee ? "En cours" : "Ouvert");
  const valeur = exercice ? `Exercice ${exercice}` : "Tous les exercices";
  const detail = nonFiltre ? NON_FILTRE : exercice ? statut(exercice) : "Aucun filtre de date";
  // Changer d'exercice retire les filtres de période et la pièce ouverte, comme
  // en v1 (`administratio_barre_vers_exercice`) : ils appartenaient à l'ancien.
  const choix = [
    ...exercices.map((e) => ({
      cle: String(e.annee),
      libelle: `Exercice ${e.annee}`,
      detail: statut(e.annee),
      vers: pathname + avec(search, { exercice: String(e.annee), ...SANS_PERIODE }),
      actif: exercice === e.annee,
    })),
    { cle: "tous", libelle: "Tous les exercices", vers: pathname + avec(search, { exercice: "tous", ...SANS_PERIODE }), actif: exercice === null },
  ];
  return <Deroulant libelle="Exercice" valeur={valeur} detail={detail} choix={choix} testid="exercice" />;
}
