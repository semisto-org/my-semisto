import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { versSaisie } from "../../lib/montantSaisi";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, messageRefus, refusDe, type GroupeOptions } from "../../api/administratif";
import {
  cloturerExercice,
  enregistrerAnnexe,
  enregistrerApprobation,
  rouvrirExercice,
  useExercices,
  useFicheExercice,
  type Controle,
  type FicheExercice,
  type LigneExercice,
  type PiecesOuvertes,
  type ResultatGeste,
} from "../../api/administratifExercices";
import { carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { ChoixCherche } from "./ChoixCherche";
import { avec as avecBase, ChargementFiche, Fermer, Journal, lien, useTitreFiche } from "./PiecesCommunes";
import { Tiroir } from "../../ui/Tiroir";

// Les EXERCICES d'une structure (v1 `administratio/fiscal_years`) : la liste,
// puis la fiche d'un exercice dans le tiroir (`?fiche=`) : bilan, contrôles
// avant clôture, comptes annuels et leur PDF, approbation par l'AG, clôture et
// réouverture, journal ; l'annexe se complète dans le même tiroir
// (`&mode=annexe`). Les gestes sont ceux de la v1, réservés aux admins du hub ;
// clôturer et rouvrir demandent une confirmation.

const BASE = "/administratif/exercices";
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(BASE, params, changements);

const TONS: Record<LigneExercice["etat"]["cle"], string> = {
  closed: "bg-tuile-pousse text-ton-succes",
  to_close: "bg-tuile-ble text-ton-attention",
  current: "bg-encre/7 text-encre-douce",
};

const montant = (cents: number) => <span className={`tabular-nums ${cents < 0 ? "text-ton-erreur" : ""}`}>{euros(cents)}</span>;

export function Exercices() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const requete = useExercices(params, lentille === true);
  const fiche = Number(params.get("fiche")) || null;
  const annexe = params.get("mode") === "annexe";
  const [annonce, setAnnonce] = useState("");
  const aller = (changements: Record<string, string | null>) => naviguer(avec(params, { mode: null, ...changements }), { replace: true });

  return (
    <CadreAdministratif
      titre="Exercices"
      ecran="fiscal_years"
      lentille={lentille}
      requete={requete}
      structureRequise
      sousTitre={(l) => l.sous_titre}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
          <p role="status" className="sr-only" data-testid="annonce">
            {annonce}
          </p>
          <div className={`${carte} overflow-hidden`}>
            <table className="w-full border-collapse text-sm" data-testid="tableau">
              <caption className="sr-only">Exercices de {l.structure.nom}</caption>
              <thead>
                <tr className="border-b border-encre/7 text-left text-xs font-bold uppercase tracking-wide text-texte-discret">
                  <th scope="col" className="px-4 py-2.5">
                    Exercice
                  </th>
                  <th scope="col" className="hidden px-4 py-2.5 text-right sm:table-cell">
                    Recettes
                  </th>
                  <th scope="col" className="hidden px-4 py-2.5 text-right sm:table-cell">
                    Dépenses
                  </th>
                  <th scope="col" className="px-4 py-2.5 text-right">
                    Résultat
                  </th>
                  <th scope="col" className="px-4 py-2.5 text-right">
                    État
                  </th>
                </tr>
              </thead>
              <tbody>
                {l.exercices.map((e) => (
                  <tr key={e.id} data-cle={e.id} aria-current={fiche === e.id || undefined} className="border-b border-encre/5 last:border-0 aria-[current]:bg-survol-liste">
                    <th scope="row" className="px-4 py-1.5 text-left font-normal">
                      <Link to={avec(params, { fiche: String(e.id), mode: null })} data-ouvre-tiroir="" className={`inline-flex min-h-11 flex-col justify-center ${lien}`}>
                        {e.libelle}
                      </Link>
                      <span className="block text-xs text-texte-discret">{e.periode}</span>
                    </th>
                    <td className="hidden px-4 py-1.5 text-right sm:table-cell">{montant(e.recettes_cents)}</td>
                    <td className="hidden px-4 py-1.5 text-right sm:table-cell">{montant(e.depenses_cents)}</td>
                    <td className="px-4 py-1.5 text-right font-bold">{montant(e.resultat_cents)}</td>
                    <td className="px-4 py-1.5 text-right">
                      <Pastille etat={e.etat} />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <p className="m-0 text-xs text-texte-discret" data-testid="aide-exercices">
            {l.aide}
          </p>
          {fiche !== null && (
            <TiroirExercice
              id={fiche}
              annexe={annexe}
              titre={l.exercices.find((e) => e.id === fiche)?.libelle ?? null}
              aller={aller}
              annoncer={setAnnonce}
              onFermer={() => aller({ fiche: null })}
            />
          )}
        </div>
      )}
    </CadreAdministratif>
  );
}

function Pastille({ etat }: { etat: LigneExercice["etat"] }) {
  return <span className={`inline-block whitespace-nowrap rounded-full px-2.5 py-0.5 text-xs font-bold ${TONS[etat.cle]}`}>{etat.libelle}</span>;
}

// ── Le tiroir ───────────────────────────────────────────────────────────────

type Aller = (changements: Record<string, string | null>) => void;

function TiroirExercice({
  id,
  annexe,
  titre,
  aller,
  annoncer,
  onFermer,
}: {
  id: number;
  annexe: boolean;
  titre: string | null;
  aller: Aller;
  annoncer: (texte: string) => void;
  onFermer: () => void;
}) {
  const requete = useFicheExercice(id);
  const titreId = useId();
  return (
    <Tiroir titreId={titreId} onFermer={onFermer}>
      {!requete.data ? (
        <ChargementFiche titreId={titreId} titre={titre ?? "Exercice"} erreur={requete.isError ? "Impossible de charger cet exercice." : null} onFermer={onFermer} />
      ) : annexe ? (
        <Annexe fiche={requete.data} titreId={titreId} aller={aller} annoncer={annoncer} onFermer={onFermer} />
      ) : (
        <Fiche fiche={requete.data} titreId={titreId} annoncer={annoncer} onFermer={onFermer} />
      )}
    </Tiroir>
  );
}

// Après un geste, la fiche se redessine (le bouton qui avait le focus n'existe
// plus) : on pose la réponse dans le cache, puis le focus va au titre une
// fois la fiche redessinée.
function useGeste(fiche: FicheExercice, annoncer: (t: string) => void) {
  const client = useQueryClient();
  return (r: ResultatGeste) => {
    client.setQueryData(["administratif", "exercice-fiche", fiche.id], r.exercice);
    void client.invalidateQueries({ queryKey: ["administratif", "exercices"] });
    annoncer(r.message);
  };
}

function Section({ titre, children, testId }: { titre: string; children: ReactNode; testId?: string }) {
  return (
    <section className="flex flex-col gap-2" data-testid={testId}>
      <h3 className="m-0 text-sm font-black text-encre">{titre}</h3>
      {children}
    </section>
  );
}

function Fiche({ fiche, titreId, annoncer, onFermer }: { fiche: FicheExercice; titreId: string; annoncer: (t: string) => void; onFermer: () => void }) {
  const [params] = useSearchParams();
  const titre = useTitreFiche();
  // Un geste a redessiné la fiche : le focus va au titre, une fois le rendu fait.
  const [apresGeste, setApresGeste] = useState(0);
  useEffect(() => {
    if (apresGeste) titre.current?.focus();
  }, [apresGeste, titre]);
  const poser = useGeste(fiche, annoncer);
  const reussi = (r: ResultatGeste) => {
    poser(r);
    setApresGeste((n) => n + 1);
  };
  const c = fiche.chiffres;
  const ca = fiche.comptes_annuels;

  return (
    <div className="flex flex-col gap-6 p-6" data-testid="fiche-exercice">
      <div className="flex items-start justify-between gap-3">
        <div className="min-w-0">
          <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
            {fiche.libelle}
          </h2>
          <p className="m-0 mt-1 text-sm text-encre-douce">
            {fiche.structure.nom} · {fiche.periode}
          </p>
          <p className="m-0 mt-2">
            <Pastille etat={fiche.etat} />
          </p>
        </div>
        <Fermer onFermer={onFermer} />
      </div>

      {fiche.cloture && (
        <div className="rounded-xl bg-tuile-pousse/60 p-4 text-sm text-ton-succes" data-testid="cloture">
          <p className="m-0 font-bold">{fiche.cloture.texte}</p>
          <p className="m-0 mt-1">{fiche.cloture.effet}</p>
          {fiche.cloture.sceau && <p className="m-0 mt-1 break-words text-xs">{fiche.cloture.sceau}</p>}
        </div>
      )}

      <dl className="m-0 grid grid-cols-2 gap-3" data-testid="chiffres">
        {(
          [
            ["Recettes", c.recettes_cents, fiche.base],
            ["Dépenses", c.depenses_cents, fiche.base],
            ["Résultat", c.resultat_cents, fiche.base],
            ["Trésorerie", c.tresorerie_cents, c.tresorerie_au],
          ] as const
        ).map(([libelle, cents, aide]) => (
          <div key={libelle} className="rounded-xl border border-encre/7 p-3">
            <dt className="text-xs font-bold uppercase tracking-wide text-texte-discret">{libelle}</dt>
            <dd className="m-0 mt-1 text-lg font-black">{montant(cents)}</dd>
            <dd className="m-0 text-xs text-texte-discret">{aide}</dd>
          </div>
        ))}
      </dl>

      {fiche.controles && <Controles fiche={fiche} />}

      <Section titre="Recettes et dépenses par catégorie">
        {(
          [
            ["Recettes", fiche.categories.recettes],
            ["Dépenses", fiche.categories.depenses],
          ] as const
        ).map(([libelle, lignes]) => (
          <div key={libelle}>
            <h4 className="m-0 text-sm font-bold text-encre">{libelle}</h4>
            {lignes.length ? (
              <ul className="m-0 list-none p-0 text-sm">
                {lignes.map((r) => (
                  <li key={r.categorie} className="flex justify-between gap-3 border-b border-encre/5 py-1.5 last:border-0">
                    <span className="min-w-0 break-words text-encre">{r.categorie}</span>
                    {montant(r.cents)}
                  </li>
                ))}
              </ul>
            ) : (
              <p className="m-0 text-sm text-texte-discret">Rien sur cet exercice.</p>
            )}
          </div>
        ))}
      </Section>

      <Section titre="Trésorerie">
        {fiche.tresorerie.comptes.length ? (
          <ul className="m-0 flex list-none flex-col gap-2 p-0 text-sm" data-testid="tresorerie">
            {fiche.tresorerie.comptes.map((a) => (
              <li key={a.nom} className="rounded-xl border border-encre/7 p-3">
                <p className="m-0 flex justify-between gap-3 font-bold text-encre">
                  <span className="min-w-0 break-words">{a.nom}</span>
                  {montant(a.cloture_cents)}
                </p>
                <p className="m-0 mt-1 text-xs text-encre-douce">
                  {fiche.tresorerie.ouverture_au} : {euros(a.ouverture_cents)} · entrées {euros(a.entrees_cents)} · sorties {euros(a.sorties_cents)} · {fiche.tresorerie.cloture_au.toLowerCase()} :{" "}
                  {euros(a.cloture_cents)}
                </p>
              </li>
            ))}
          </ul>
        ) : (
          <p className="m-0 text-sm text-texte-discret">Rien sur cet exercice.</p>
        )}
      </Section>

      <Section titre={fiche.dettes_titre}>
        <Ouvertes bloc={fiche.dettes} testId="dettes" />
        <Ouvertes bloc={fiche.creances} testId="creances" />
      </Section>

      <Section titre="Pièces">
        <ul className="m-0 list-none p-0 text-sm text-encre">
          {fiche.pieces.map((p) => (
            <li key={p.libelle}>
              <strong>{p.libelle}</strong> : {p.texte}
            </li>
          ))}
        </ul>
      </Section>

      <Section titre="Comptes annuels" testId="comptes-annuels">
        <p className="m-0 text-sm text-encre-douce">{ca.aide}</p>
        <div className="flex flex-wrap gap-2">
          <a
            href={ca.pdf.url}
            target="_blank"
            rel="noopener"
            className={`inline-flex min-h-11 items-center rounded-full bg-[var(--color-pole-heroes)] px-4 text-sm font-bold text-white no-underline ${focus}`}
          >
            {ca.pdf.libelle}
            <span className="sr-only"> (nouvel onglet)</span>
          </a>
          {fiche.gestes.annexe && (
            <Link
              to={avec(params, { fiche: String(fiche.id), mode: "annexe" })}
              replace
              className={`inline-flex min-h-11 items-center rounded-full border border-encre/10 px-4 text-sm font-bold text-encre no-underline ${focus}`}
            >
              Compléter l'annexe
            </Link>
          )}
        </div>
        {ca.etats.map((etat) => (
          <table key={etat.cle} className="w-full border-collapse text-sm">
            <caption className="py-1 text-left text-sm font-bold text-encre">{etat.libelle}</caption>
            <thead>
              <tr className="border-b border-encre/7 text-xs text-texte-discret">
                <th scope="col" className="py-1 text-left font-bold">
                  Rubrique
                </th>
                <th scope="col" className="py-1 text-right font-bold">
                  {ca.colonnes.exercice}
                </th>
                {ca.colonnes.precedent && (
                  <th scope="col" className="py-1 text-right font-bold">
                    {ca.colonnes.precedent}
                  </th>
                )}
              </tr>
            </thead>
            <tbody>
              {[...etat.lignes, etat.total].map((r, i) => (
                <tr key={r.libelle} className={`border-b border-encre/5 ${i === etat.lignes.length ? "font-bold" : ""}`}>
                  <th scope="row" className="py-1.5 pr-2 text-left font-[inherit] text-encre">
                    {r.libelle}
                  </th>
                  <td className="py-1.5 text-right">{montant(r.cents)}</td>
                  {ca.colonnes.precedent && <td className="py-1.5 pl-2 text-right text-texte-discret">{euros(r.precedent_cents ?? 0)}</td>}
                </tr>
              ))}
            </tbody>
          </table>
        ))}
        <p className="m-0 text-xs text-texte-discret">{ca.rubriques_aide}</p>
        {ca.patrimoine.map((p) => (
          <div key={p.cle} className="rounded-xl border border-encre/7 p-3">
            <p className="m-0 flex justify-between gap-3 text-sm font-bold text-encre">
              <span>{p.libelle}</span>
              {montant(p.total_cents)}
            </p>
            {p.lignes.length > 0 && (
              <ul className="m-0 mt-1 list-none p-0 text-sm">
                {p.lignes.map((r) => (
                  <li key={r.libelle} className="flex justify-between gap-3 py-0.5">
                    <span className="min-w-0 break-words text-encre">{r.libelle}</span>
                    {montant(r.cents)}
                  </li>
                ))}
              </ul>
            )}
          </div>
        ))}
      </Section>

      <Approbation fiche={fiche} poser={poser} />

      {fiche.gestes.cloturer && <Cloturer fiche={fiche} reussi={reussi} />}
      {fiche.gestes.rouvrir && <Rouvrir fiche={fiche} reussi={reussi} />}
      {!fiche.gestes.cloturer && !fiche.gestes.rouvrir && <p className="m-0 text-sm text-texte-discret">Seul un admin du hub clôture ou rouvre un exercice.</p>}

      <Journal journal={fiche.journal} />
    </div>
  );
}

// Les contrôles avant clôture : bloquants d'abord dans l'ordre de la v1, chacun
// avec les pièces, mouvements ou exercices qu'il cite.
function Controles({ fiche }: { fiche: FicheExercice }) {
  const controles = fiche.controles ?? [];
  return (
    <Section titre="Avant de clôturer" testId="controles">
      {controles.length === 0 ? (
        <p className="m-0 rounded-xl bg-tuile-pousse/60 p-3 text-sm font-bold text-ton-succes">Tout est en ordre : l'exercice peut être clôturé.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {controles.map((c) => (
            <li key={c.cle}>
              <ControleDetail controle={c} />
            </li>
          ))}
        </ul>
      )}
    </Section>
  );
}

function ControleDetail({ controle: c }: { controle: Controle }) {
  const [params] = useSearchParams();
  return (
    <details className={`rounded-xl border ${c.bloquant ? "border-alerte/30" : "border-ton-attention/20"}`} data-controle={c.cle}>
      <summary className={`flex min-h-11 cursor-pointer items-center gap-2 px-3 py-2 text-sm font-bold text-encre ${focus}`}>
        <span className={`inline-flex min-w-6 justify-center rounded-full px-1.5 text-xs ${c.bloquant ? "bg-tuile-rose text-ton-erreur" : "bg-tuile-ble text-ton-attention"}`}>{c.nombre}</span>
        <span>
          {c.libelle} <span className={`text-xs font-normal ${c.bloquant ? "text-ton-erreur" : "text-ton-attention"}`}>({c.niveau})</span>
        </span>
      </summary>
      <div className="border-t border-encre/7 px-3 py-2 text-sm">
        <p className="m-0 text-xs text-encre-douce">{c.aide}</p>
        {c.elements.length > 0 && (
          <ul className="m-0 mt-1 list-none p-0">
            {c.elements.map((e, i) => (
              <li key={i} className="flex flex-wrap items-center justify-between gap-x-3 border-b border-encre/5 last:border-0">
                {e.url ? (
                  <Lien url={e.url} className={`inline-flex min-h-11 items-center ${lien}`}>
                    {e.libelle}
                  </Lien>
                ) : e.exercice_id ? (
                  <Link
                    to={avec(params, { fiche: String(e.exercice_id), mode: null })}
                    replace
                    className={`inline-flex min-h-11 items-center ${lien}`}
                  >
                    {e.libelle}
                  </Link>
                ) : (
                  <span>{e.libelle}</span>
                )}
                {e.detail && <span className="text-xs tabular-nums text-texte-discret">{e.detail}</span>}
              </li>
            ))}
          </ul>
        )}
        {c.plus && <p className="m-0 mt-1 text-xs text-texte-discret">{c.plus}</p>}
      </div>
    </details>
  );
}

function Ouvertes({ bloc, testId }: { bloc: PiecesOuvertes; testId: string }) {
  return (
    <div className="rounded-xl border border-encre/7 p-3" data-testid={testId}>
      <p className="m-0 flex justify-between gap-3 text-sm font-bold text-encre">
        <span>{bloc.titre}</span>
        {montant(bloc.total_cents)}
      </p>
      <p className="m-0 text-xs text-texte-discret">{bloc.aide}</p>
      {bloc.elements.length > 0 && (
        <ul className="m-0 mt-1 list-none p-0 text-sm">
          {bloc.elements.map((p) => (
            <li key={p.id} className="flex flex-wrap items-center justify-between gap-x-3 border-b border-encre/5 last:border-0">
              <span className="min-w-0 break-words">
                {p.reference && <span className="mr-1 text-xs tabular-nums text-texte-discret">{p.reference}</span>}
                <Lien url={p.url} className={`inline-flex min-h-11 items-center ${lien}`}>
                  {p.libelle}
                </Lien>
                {p.tiers && <span className="text-texte-discret"> · {p.tiers}</span>}
              </span>
              {montant(p.total_cents)}
            </li>
          ))}
        </ul>
      )}
      {bloc.plus && <p className="m-0 mt-1 text-xs text-texte-discret">{bloc.plus}</p>}
    </div>
  );
}

// Un refus dit dans la section, qui prend le focus.
function Refus({ id, message }: { id: string; message: string | null }) {
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (message) ref.current?.focus();
  }, [message]);
  if (!message) return null;
  return (
    <p ref={ref} id={id} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
      {message}
    </p>
  );
}

const bouton = `inline-flex min-h-11 items-center rounded-full px-4 text-sm font-bold aria-disabled:cursor-not-allowed aria-disabled:opacity-50 ${focus}`;

// Clôturer : bloqué tant qu'un contrôle bloquant reste ouvert (dit à côté du
// bouton), puis une confirmation : la clôture fige les pièces.
function Cloturer({ fiche, reussi }: { fiche: FicheExercice; reussi: (r: ResultatGeste) => void }) {
  const [ouvert, setOuvert] = useState(false);
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const id = useId();
  const declencheur = useRef<HTMLButtonElement>(null);
  const confirmer = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (ouvert) confirmer.current?.focus();
  }, [ouvert]);
  const bloque = !fiche.cloturable;

  const envoyer = () => {
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    cloturerExercice(fiche.id).then(reussi, (e) => {
      setEnvoi(false);
      setErreur(messageRefus(refusDe(e), "La clôture n'a pas abouti. Réessaie."));
    });
  };

  return (
    <section className="flex flex-col gap-2 rounded-xl border border-encre/7 p-4" data-testid="cloturer">
      <h3 className="m-0 text-sm font-black text-encre">Clôturer {fiche.libelle.replace(/^Exercice/, "l'exercice")}</h3>
      <p className="m-0 text-sm text-encre-douce">La clôture fige le bilan tel qu'il est maintenant et verrouille les pièces de l'exercice. C'est ce bilan que l'assemblée générale approuve.</p>
      {!ouvert ? (
        <div>
          <button
            ref={declencheur}
            type="button"
            aria-disabled={bloque || undefined}
            aria-describedby={bloque ? `${id}-bloque` : undefined}
            onClick={() => !bloque && setOuvert(true)}
            className={`${bouton} bg-[var(--color-pole-heroes)] text-white`}
          >
            Clôturer {fiche.libelle.replace(/^Exercice/, "l'exercice")}
          </button>
          {bloque && (
            <p id={`${id}-bloque`} className="m-0 mt-2 text-xs font-bold text-alerte">
              Règle d'abord les contrôles bloquants ci-dessus.
            </p>
          )}
        </div>
      ) : (
        <div className="flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
          <p id={`${id}-confirmation`} className="m-0 text-sm text-encre">
            {fiche.confirmations.cloturer}
          </p>
          <Refus id={`${id}-erreur`} message={erreur} />
          <div className="flex flex-wrap gap-2">
            <button
              ref={confirmer}
              type="button"
              aria-disabled={envoi || undefined}
              aria-describedby={`${id}-confirmation`}
              onClick={envoyer}
              className={`${bouton} border-2 border-alerte bg-white text-alerte`}
            >
              {envoi ? "Clôture…" : "Oui, clôturer"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOuvert(false);
                setErreur(null);
                requestAnimationFrame(() => declencheur.current?.focus());
              }}
              className={`${bouton} border border-encre/10 bg-white text-encre`}
            >
              Annuler
            </button>
          </div>
        </div>
      )}
    </section>
  );
}

// Rouvrir : un motif (gardé au journal avec le bilan figé), puis une confirmation.
function Rouvrir({ fiche, reussi }: { fiche: FicheExercice; reussi: (r: ResultatGeste) => void }) {
  const [ouvert, setOuvert] = useState(false);
  const [motif, setMotif] = useState("");
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const id = useId();
  const declencheur = useRef<HTMLButtonElement>(null);
  const champ = useRef<HTMLTextAreaElement>(null);
  useEffect(() => {
    if (ouvert) champ.current?.focus();
  }, [ouvert]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    if (!motif.trim()) {
      setErreur("Indique le motif de la réouverture : le journal des pièces le garde.");
      champ.current?.focus();
      return;
    }
    setEnvoi(true);
    setErreur(null);
    rouvrirExercice(fiche.id, motif.trim()).then(reussi, (err) => {
      setEnvoi(false);
      setErreur(messageRefus(refusDe(err), "La réouverture n'a pas abouti. Réessaie."));
    });
  };

  return (
    <section className="flex flex-col gap-2 rounded-xl border border-encre/7 p-4" data-testid="rouvrir">
      <h3 className="m-0 text-sm font-black text-encre">Rouvrir l'exercice</h3>
      <p className="m-0 text-sm text-encre-douce">À réserver à une vraie correction (facture oubliée, erreur de montant). Le motif et le bilan figé restent au journal des pièces.</p>
      {!ouvert ? (
        <div>
          <button ref={declencheur} type="button" onClick={() => setOuvert(true)} className={`${bouton} border-2 border-alerte bg-white text-alerte`}>
            Rouvrir l'exercice
          </button>
        </div>
      ) : (
        <form onSubmit={envoyer} noValidate className="flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
          <p id={`${id}-confirmation`} className="m-0 text-sm text-encre">
            {fiche.confirmations.rouvrir}
          </p>
          <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
            Motif de la réouverture
            <textarea
              ref={champ}
              value={motif}
              onChange={(e) => setMotif(e.target.value)}
              rows={2}
              aria-required="true"
              aria-invalid={erreur ? true : undefined}
              aria-describedby={erreur ? `${id}-erreur` : undefined}
              className={`rounded-xl border border-filet-champ bg-white px-3 py-2 text-[15px] font-normal text-encre ${focus}`}
            />
          </label>
          <Refus id={`${id}-erreur`} message={erreur} />
          <div className="flex flex-wrap gap-2">
            <button type="submit" aria-disabled={envoi || undefined} aria-describedby={`${id}-confirmation`} className={`${bouton} border-2 border-alerte bg-white text-alerte`}>
              {envoi ? "Réouverture…" : "Oui, rouvrir"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOuvert(false);
                setErreur(null);
                requestAnimationFrame(() => declencheur.current?.focus());
              }}
              className={`${bouton} border border-encre/10 bg-white text-encre`}
            >
              Annuler
            </button>
          </div>
        </form>
      )}
    </section>
  );
}

// L'approbation par l'AG, la décharge et le dépôt : lue par tous, inscrite par
// un admin une fois l'exercice clôturé.
// Le bouton « Enregistrer » reste en place : le focus aussi.
function Approbation({ fiche, poser }: { fiche: FicheExercice; poser: (r: ResultatGeste) => void }) {
  const a = fiche.approbation;
  const [assemblee, setAssemblee] = useState(a.assemblee_id ? String(a.assemblee_id) : "");
  const [depot, setDepot] = useState(a.depose_le ?? "");
  const [decharge, setDecharge] = useState(a.decharge_accordee);
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const id = useId();
  const libelleAssemblee = a.assemblees.find((o) => o.cle === assemblee)?.libelle ?? null;
  const chercher = (q: string): Promise<GroupeOptions[]> => {
    const n = q.trim().toLowerCase();
    return Promise.resolve([{ libelle: null, options: a.assemblees.filter((o) => !n || o.libelle.toLowerCase().includes(n)) }]);
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    enregistrerApprobation(fiche.id, { assemblee_id: assemblee || null, decharge_accordee: decharge, depose_le: depot || null }).then(
      (r) => {
        setEnvoi(false);
        poser(r);
      },
      (err) => {
        setEnvoi(false);
        setErreur(messageRefus(refusDe(err)));
      },
    );
  };

  return (
    <Section titre="Approbation et dépôt" testId="approbation">
      <p className={`m-0 text-sm font-bold ${a.en_retard ? "text-ton-erreur" : a.etape === "filed" ? "text-ton-succes" : "text-encre"}`}>{a.texte}</p>
      {a.decharge && <p className="m-0 text-sm text-encre-douce">{a.decharge}</p>}
      <p className="m-0 text-sm text-encre-douce">{a.aide}</p>
      {fiche.gestes.approbation && (
        <form onSubmit={envoyer} noValidate className="flex flex-col gap-3 rounded-xl border border-encre/7 p-3">
          <div className="flex flex-col gap-1">
            <ChoixCherche
              valeur={assemblee}
              libelle={libelleAssemblee}
              chercher={(q) => chercher(q)}
              vide="Pas encore approuvés"
              onChoisir={(cle) => setAssemblee(cle)}
              etiquette="Approuvés par l'AG du"
              testId="assemblee"
            />
            {a.assemblees.length === 0 && (
              <p className="m-0 text-xs text-encre-douce">
                Aucune AG de cette structure après la fin de l'exercice.{" "}
                <Lien url={a.nouvelle_assemblee} className={`inline-flex min-h-11 items-center ${lien}`}>
                  Ajouter l'AG
                </Lien>
              </p>
            )}
          </div>
          <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
            Déposés au greffe le
            <input
              type="date"
              value={depot}
              onChange={(e) => setDepot(e.target.value)}
              className={`min-h-11 rounded-xl border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`}
            />
          </label>
          <label className="flex min-h-11 items-center gap-2 text-sm text-encre">
            <input type="checkbox" checked={decharge} onChange={(e) => setDecharge(e.target.checked)} className={`h-5 w-5 ${focus}`} />
            Décharge accordée aux administrateurs
          </label>
          <Refus id={`${id}-erreur`} message={erreur} />
          <div>
            <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-[var(--color-pole-heroes)] text-white`}>
              {envoi ? "Enregistrement…" : "Enregistrer"}
            </button>
          </div>
        </form>
      )}
    </Section>
  );
}

// ── L'annexe ─────────────────────────────────────────────────────────────────

// Un montant en cents tel qu'on le retape (« 1234,50 »), vide pour zéro.
const enEuros = (cents: number) => (cents ? versSaisie(cents) : "");

function Annexe({ fiche, titreId, aller, annoncer, onFermer }: { fiche: FicheExercice; titreId: string; aller: Aller; annoncer: (t: string) => void; onFermer: () => void }) {
  const titre = useTitreFiche();
  const a = fiche.annexe;
  const modifiable = fiche.gestes.annexe && !a.figee;
  const [postes, setPostes] = useState<Record<string, string>>(() =>
    Object.fromEntries(a.patrimoine.flatMap((c) => c.postes.filter((p) => !p.calcule).map((p) => [p.cle, enEuros(p.cents)]))),
  );
  const [textes, setTextes] = useState<Record<string, string>>(() => Object.fromEntries(a.textes.map((t) => [t.cle, t.valeur ?? ""])));
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const id = useId();
  const poser = useGeste(fiche, annoncer);
  const retour = () => aller({ fiche: String(fiche.id), mode: null });

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (envoi || !modifiable) return;
    setEnvoi(true);
    setErreur(null);
    enregistrerAnnexe(fiche.id, { ...textes, patrimoine: postes }).then(
      (r) => {
        poser(r);
        retour();
      },
      (err) => {
        setEnvoi(false);
        setErreur(messageRefus(refusDe(err)));
      },
    );
  };

  return (
    <form onSubmit={envoyer} noValidate className="flex flex-col gap-5 p-6" data-testid="annexe">
      <div className="flex items-start justify-between gap-3">
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
          {a.titre}
        </h2>
        <Fermer onFermer={onFermer} />
      </div>
      {a.figee && <p className="m-0 rounded-xl bg-tuile-pousse/60 p-3 text-sm font-bold text-ton-succes">L'exercice est clôturé : son annexe est figée avec ses comptes.</p>}
      {a.patrimoine.map((cote) => (
        <fieldset key={cote.cle} className="m-0 flex flex-col gap-2 rounded-xl border border-encre/7 p-3">
          <legend className="px-1 text-sm font-black text-encre">{cote.libelle}</legend>
          <p className="m-0 text-xs text-texte-discret">{a.montant_au}</p>
          {cote.postes.map((p) =>
            p.calcule ? (
              <p key={p.cle} className="m-0 flex flex-wrap items-baseline justify-between gap-x-3 text-sm">
                <span className="text-encre">{p.libelle}</span>
                <span className="text-right">
                  <strong className="tabular-nums">{euros(p.cents)}</strong>
                  <span className="block text-xs text-texte-discret">Calculé depuis les comptes</span>
                </span>
              </p>
            ) : (
              <label key={p.cle} className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 text-sm">
                <span className="min-w-0 text-encre">{p.libelle}</span>
                <input
                  type="text"
                  inputMode="decimal"
                  placeholder="0,00"
                  value={postes[p.cle] ?? ""}
                  readOnly={!modifiable}
                  onChange={(e) => setPostes((v) => ({ ...v, [p.cle]: e.target.value }))}
                  className={`min-h-11 w-36 rounded-xl border border-filet-champ bg-white px-3 text-right tabular-nums text-[15px] read-only:bg-fond-vide ${focus}`}
                />
              </label>
            ),
          )}
        </fieldset>
      ))}
      {a.textes.map((t) => (
        <label key={t.cle} className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
          {t.libelle}
          <textarea
            value={textes[t.cle] ?? ""}
            readOnly={!modifiable}
            onChange={(e) => setTextes((v) => ({ ...v, [t.cle]: e.target.value }))}
            rows={t.cle === "regles_evaluation" ? 6 : 3}
            aria-describedby={t.aide ? `${id}-${t.cle}` : undefined}
            className={`rounded-xl border border-filet-champ bg-white px-3 py-2 text-[15px] font-normal text-encre read-only:bg-fond-vide ${focus}`}
          />
          {t.aide && (
            <span id={`${id}-${t.cle}`} className="font-normal text-texte-discret">
              {t.aide}
            </span>
          )}
        </label>
      ))}
      <Refus id={`${id}-erreur`} message={erreur} />
      <div className="flex flex-wrap gap-2">
        {modifiable && (
          <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-[var(--color-pole-heroes)] text-white`}>
            {envoi ? "Enregistrement…" : "Enregistrer l'annexe"}
          </button>
        )}
        <button type="button" onClick={retour} className={`${bouton} border border-encre/10 bg-white text-encre`}>
          {modifiable ? "Annuler" : "Revenir à l'exercice"}
        </button>
      </div>
    </form>
  );
}
