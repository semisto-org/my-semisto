import { useId } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros } from "../../api/administratif";
import {
  enregistrerChampVente,
  supprimerVente,
  useVente,
  useVentes,
  type FicheVente,
  type LigneVente,
  type ListeVentes,
} from "../../api/administratifComptoir";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { FormulaireVente } from "./FormulaireVente";
import {
  ChargementFiche,
  Fermer,
  LibelleOuvrant,
  OuvrirDetail,
  Suppression,
  avec as avecBase,
  editables,
  jour,
  lien,
  useTableauPieces,
  useTitreFiche,
  type Aller,
  type Cellules,
  type Ecran,
} from "./PiecesCommunes";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "../../ui/Tiroir";
import { Empty } from "../../ui/Empty";

// v2 : les Ventes du comptoir (v1 `administratio/sales`) : les ventes de
// l'exercice de la barre, les plus récentes d'abord, au tableau aux colonnes
// choisies (date, paiement et note se corrigent sur place), le total TTC en
// pied. Le tiroir (`?piece=`) montre la fiche : articles, TVA par taux,
// acheteur, recettes générées ; Modifier corrige la vente, « Nouvelle vente »
// la saisit. Une vente d'un exercice clôturé est figée et le dit.

const ECRAN: Ecran = {
  base: "/administration/sales",
  singulier: "vente",
  pluriel: "ventes",
  Nom: "Vente",
  recherche: "",
  vide: "Enregistre ici les ventes du comptoir : chacune alimente les recettes et la caisse.",
};
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(ECRAN.base, params, changements);
const compte = (n: number) => (n === 1 ? "1 vente" : `${n.toLocaleString("fr-BE")} ventes`);

// Pourquoi une vente ne se supprime pas (v1 `destroy`).
const REFUS: Record<string, string> = {
  exercice_cloture: "Cette vente est dans un exercice clôturé : elle ne se supprime plus.",
  rapprochee: "Une recette de cette vente est rapprochée d'un mouvement : défais d'abord le rapprochement, puis supprime la vente.",
};

export function Ventes() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const requete = useVentes(params, lentille === true);
  const nouvelle = params.get("piece") === "nouvelle";
  const piece = nouvelle ? null : Number(params.get("piece")) || null;
  const modifier = params.get("mode") === "modifier";
  const t = useTableauPieces({ ecran: ECRAN, liste: requete.data, cle: "ventes", cleFiche: "vente", enregistrerChamp: enregistrerChampVente, nom: (l) => l.articles });

  return (
    <CadreAdministratif
      titre="Ventes"
      ecran="sales"
      lentille={lentille}
      requete={requete}
      sousTitre={(l) => [l.contexte.structure?.nom ?? "Toutes les structures", l.contexte.exercice ? `Exercice ${l.contexte.exercice}` : "Tous les exercices"].join(" · ")}
      actions={() => (
        <Link to={avec(params, { piece: "nouvelle", mode: null })} className={`${bouton.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
          <span aria-hidden="true">+</span>Nouvelle vente
        </Link>
      )}
    >
      {(l) => {
        const cellule: Cellules<LigneVente, ListeVentes["options"]> = { ...t.cellule, options: l.options };
        return (
          <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
            <p role="status" className="sr-only">
              {requete.isPlaceholderData ? "Mise à jour de la liste…" : ""}
            </p>
            <p role="status" className="sr-only" data-testid="annonce">
              {t.annonce}
            </p>
            {l.lignes.length === 0 ? (
              <div className={`${carte} p-6`} data-testid="liste-vide">
                <h2 className="m-0 text-lg font-black text-encre">Aucune vente</h2>
                <p className="mb-0 mt-1 text-encre-douce">{l.aucune ? ECRAN.vide : "Aucune vente sur cet exercice."}</p>
              </div>
            ) : (
              <>
                {l.tronque && (
                  <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                    Les {l.plafond.toLocaleString("fr-BE")} ventes les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Le total porte sur tout l'exercice.
                  </p>
                )}
                <Tableau<LigneVente>
                  legende="Ventes"
                  colonnes={l.colonnes}
                  definitions={definitions(l, params, cellule)}
                  lignes={l.lignes}
                  cle={(d) => d.id}
                  courante={piece}
                  piedLibelle={`Total · ${compte(l.total)}`}
                  onColonnes={t.poserColonnes}
                  onOuvrir={(d) => naviguer(avec(params, { piece: String(d.id), mode: null }))}
                  ouvrir={(d) => <OuvrirDetail to={avec(params, { piece: String(d.id), mode: null })} nom={d.articles} />}
                />
              </>
            )}
            {(piece !== null || nouvelle) && (
              <TiroirVente
                id={piece}
                modifier={modifier}
                titre={l.lignes.find((d) => d.id === piece)?.articles ?? null}
                aller={(changements) => naviguer(avec(params, { mode: null, ...changements }), { replace: true })}
                annoncer={t.setAnnonce}
                onFermer={t.fermerTiroir}
                onSupprimee={t.supprimee}
                retour={t.retour}
              />
            )}
          </div>
        );
      }}
    </CadreAdministratif>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function definitions(liste: ListeVentes, params: URLSearchParams, cellule: Cellules<LigneVente, ListeVentes["options"]>): Record<string, DefinitionColonne<LigneVente>> {
  const o = cellule.options;
  const editable = editables<LigneVente>(liste.colonnes.libelles, cellule);
  const fiche = (d: LigneVente) => avec(params, { piece: String(d.id), mode: null });
  // Exercice clôturé : la vente ne se corrige plus (la raison est dite).
  const figee = (d: LigneVente) => (d.figee ? "exercice clôturé : la vente ne se corrige plus" : null);
  return {
    date: { rendu: editable("date", "sold_at", (d) => <span className="tabular-nums">{jour(d.date)}</span>, (d) => d.valeurs.sold_at ?? "", { type: "date" }, { figee }) },
    articles: {
      rendu: (d) => (
        <span className="flex min-w-0 max-w-[28rem] items-center gap-2">
          <span className="min-w-0 truncate">
            <LibelleOuvrant to={fiche(d)} nom={d.articles} />
          </span>
          {d.figee && <span className="flex-none rounded-md bg-tuile-lavande px-1.5 text-xs font-bold leading-5 text-encre-douce">Exercice clôturé</span>}
        </span>
      ),
    },
    buyer: {
      rendu: (d) =>
        d.buyer.url ? (
          <Lien url={d.buyer.url} className={`inline-flex min-h-11 min-w-0 items-center truncate text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}>
            {d.buyer.nom}
          </Lien>
        ) : (
          <span className="text-encre-douce">{d.buyer.nom}</span>
        ),
    },
    payment_method: { rendu: editable("payment_method", "payment_method", (d) => d.payment_method, (d) => d.valeurs.payment_method, o && { type: "choix", options: o.paiements }, { figee }) },
    note: {
      rendu: editable("note", "note", (d) => d.note && <span className="block max-w-72 truncate">{d.note}</span>, (d) => d.valeurs.note, { type: "texte" }, {
        figee: (d) => figee(d) ?? (d.note_multiligne ? "note sur plusieurs lignes : elle se corrige depuis la fiche" : null),
      }),
    },
    total: { droite: true, rendu: (d) => <strong className="tabular-nums">{euros(d.total)}</strong>, total: euros(liste.totaux.total) },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function TiroirVente({
  id,
  modifier,
  titre,
  aller,
  annoncer,
  onFermer,
  onSupprimee,
  retour,
}: {
  id: number | null;
  modifier: boolean;
  titre: string | null;
  aller: Aller;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprimee: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const requete = useVente(id);
  const titreId = useId();
  const enregistree = (fiche: FicheVente, creee: boolean) => {
    annoncer(creee ? `Vente enregistrée : ${fiche.articles}, ${euros(fiche.total_cents)}.` : "Vente enregistrée.");
    aller({ piece: String(fiche.id) });
  };
  const formulaire = id === null || (modifier && requete.data && !requete.data.exercice_cloture);
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      {formulaire ? (
        <FormulaireVente
          fiche={id === null ? null : requete.data!}
          titreId={titreId}
          entete={<Fermer onFermer={onFermer} />}
          onEnregistree={enregistree}
          onAnnuler={() => (id === null ? onFermer() : aller({ piece: String(id) }))}
        />
      ) : requete.data ? (
        <Fiche fiche={requete.data} titreId={titreId} aller={aller} annoncer={annoncer} onFermer={onFermer} onSupprimee={() => onSupprimee(requete.data!.id)} />
      ) : (
        <ChargementFiche titreId={titreId} titre={titre ?? "Vente"} erreur={requete.isError ? "Impossible de charger cette vente." : null} onFermer={onFermer} />
      )}
    </Tiroir>
  );
}

function Fiche({
  fiche,
  titreId,
  aller,
  annoncer,
  onFermer,
  onSupprimee,
}: {
  fiche: FicheVente;
  titreId: string;
  aller: Aller;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprimee: () => void;
}) {
  const titre = useTitreFiche();
  const dt = "text-xs text-texte-discret";
  const th = "px-3 py-2 text-left text-xs font-bold text-texte-discret";
  return (
    <article className="flex flex-col" data-testid="fiche-vente">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          <span>{fiche.paiement.libelle}</span>
          {fiche.acheteur.url ? (
            <Lien url={fiche.acheteur.url} className={`inline-flex min-h-11 min-w-0 items-center truncate underline ${focus}`}>
              {fiche.acheteur.nom}
            </Lien>
          ) : (
            <span>{fiche.acheteur.nom}</span>
          )}
          <span className="ml-auto">
            <Fermer onFermer={onFermer} />
          </span>
        </div>
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {fiche.date ? `Vente du ${jour(fiche.date)}` : "Vente"}
        </h2>
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(fiche.total_cents)}</p>
        {fiche.exercice_cloture ? (
          <p className="m-0 mt-2 rounded-xl bg-fond-vide px-3 py-2 text-sm text-encre-douce" data-testid="exercice-cloture">
            {fiche.exercice_cloture}
          </p>
        ) : (
          <div className="mt-3 flex flex-wrap gap-2">
            <button type="button" onClick={() => aller({ piece: String(fiche.id), mode: "modifier" })} className={`${bouton} bg-encre text-white hover:bg-encre-douce`}>
              Modifier
            </button>
          </div>
        )}
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Articles</h3>
          <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0 text-sm">
            {fiche.lignes.map((l) => (
              <li key={l.id} className="flex flex-wrap justify-between gap-x-3 gap-y-1 px-3 py-2">
                <span className="min-w-0 break-words">
                  {l.produit}
                  <span className="block text-xs text-encre-douce">
                    {l.quantite} × {euros(l.prix_cents)} · TVA {l.taux}
                  </span>
                </span>
                <strong className="flex-none tabular-nums">{euros(l.total_cents)}</strong>
              </li>
            ))}
          </ul>
        </section>

        {fiche.ventilation.length > 0 && (
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">TVA par taux</h3>
            <div className="overflow-x-auto rounded-xl border border-encre/7">
              <table className="min-w-full text-sm tabular-nums">
                <thead className="bg-fond-vide">
                  <tr>
                    <th scope="col" className={th}>
                      Taux
                    </th>
                    <th scope="col" className={`${th} text-right`}>
                      HTVA
                    </th>
                    <th scope="col" className={`${th} text-right`}>
                      TVA
                    </th>
                    <th scope="col" className={`${th} text-right`}>
                      TTC
                    </th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-encre/7">
                  {fiche.ventilation.map((v) => (
                    <tr key={v.taux}>
                      <th scope="row" className="px-3 py-2 text-left font-normal">
                        {v.taux}
                      </th>
                      <td className="px-3 py-2 text-right">{euros(v.ht_cents)}</td>
                      <td className="px-3 py-2 text-right">{euros(v.tva_cents)}</td>
                      <td className="px-3 py-2 text-right font-bold">{euros(v.ttc_cents)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </section>
        )}

        <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-3 text-sm">
          <div>
            <dt className={dt}>Date</dt>
            <dd className="m-0 tabular-nums">{jour(fiche.date) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Moyen de paiement</dt>
            <dd className="m-0">{fiche.paiement.libelle}</dd>
          </div>
          <div className="col-span-2">
            <dt className={dt}>Acheteur</dt>
            <dd className="m-0">{fiche.acheteur.nom}</dd>
          </div>
          {fiche.note && (
            <div className="col-span-2">
              <dt className={dt}>Note</dt>
              <dd className="m-0 whitespace-pre-line break-words">{fiche.note}</dd>
            </div>
          )}
        </dl>

        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Recettes liées</h3>
          {fiche.recettes.length === 0 ? (
            <p className="m-0 text-sm text-encre-douce">Aucune recette liée à cette vente.</p>
          ) : (
            <ul className="m-0 flex list-none flex-col gap-1 p-0 text-sm">
              {fiche.recettes.map((r) => (
                <li key={r.id} className="flex flex-wrap items-center justify-between gap-x-3">
                  <span className="flex flex-wrap items-center gap-x-2">
                    <Link to={`/administration/revenues?piece=${r.id}`} className={`inline-flex min-h-11 items-center ${lien}`}>
                      {r.numero ?? "Sans numéro"}
                    </Link>
                    <span className="text-xs text-encre-douce">TVA {r.taux}</span>
                    {r.rapprochee && <span className="rounded-md bg-tuile-pousse px-1.5 text-xs font-bold text-ton-succes">Rapprochée</span>}
                  </span>
                  <span className="tabular-nums">{euros(r.total_cents)}</span>
                </li>
              ))}
            </ul>
          )}
        </section>

        <Suppression
          ecran={ECRAN}
          fiche={{ id: fiche.id, libelle: fiche.articles, suppression: fiche.suppression }}
          supprimer={(id) => supprimerVente(id)}
          refus={REFUS}
          explication="La vente quitte les comptes : ses recettes sont supprimées (le motif reste au journal), le stock est rendu et, en espèces, la caisse suit."
          annoncer={annoncer}
          onSupprimee={onSupprimee}
        />
      </div>
    </article>
  );
}
