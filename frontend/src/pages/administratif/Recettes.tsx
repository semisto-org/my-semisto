import { useId } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import {
  chercherContacts,
  chercherProjets,
  enregistrerChampRecette,
  euros,
  supprimerRecette,
  useFormulaireRecette,
  useRecette,
  useRecettes,
  type FicheRecette,
  type LigneRecette,
  type ListeRecettes,
  type OptionsRecette,
} from "../../api/administratif";
import { bouton, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { FormulaireRecette } from "./FormulaireRecette";
import type { Rapprochee } from "./FormulaireDepense";
import {
  ChargementFiche,
  Fermer,
  Filtres,
  Journal,
  Justificatif,
  Justificatifs,
  LibelleOuvrant,
  Mouvements,
  Onglets,
  OuvrirDetail,
  Suppression,
  Vide,
  avec as avecBase,
  editables,
  jour,
  lien,
  useFiltresMemorises,
  useTableauPieces,
  useTitreFiche,
  type Aller,
  type Cellules,
  type Ecran,
  retourRapprochement,
} from "./PiecesCommunes";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "../../ui/Tiroir";
import { Empty } from "../../ui/Empty";

// v2 : les Recettes d'Administratif (v1 `administratio/revenues`), sur le
// patron des Dépenses : onglets À encaisser, Brouillons, Encaissées ; les
// filtres de la v1 ; le tableau aux colonnes choisies et aux cellules qui se
// modifient sur place ; le tiroir (`?piece=`) avec la fiche (client, facture
// de vente et son envoi Peppol, contribution au fonctionnement, origine
// interne), Modifier, Dupliquer (ou Dupliquer la facture) et Nouvelle recette.

const ECRAN: Ecran = {
  base: "/administration/revenues",
  memoire: "recettes",
  singulier: "recette",
  pluriel: "recettes",
  ventiles: "recettes",
  Nom: "Recette",
  recherche: "Libellé, client, catégorie",
  vide: "Enregistre ici les ventes, subsides, dons et autres entrées d'argent du hub.",
};
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(ECRAN.base, params, changements);

// Les couleurs de statut de la v1 (`REVENUE_STATUS_BADGE`).
const STATUTS: Record<string, string> = {
  draft: "bg-encre/7 text-encre-douce",
  confirmed: "bg-tuile-lavande text-prune",
  received: "bg-tuile-pousse text-ton-succes",
};

export function Recettes() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const pret = useFiltresMemorises("recettes", lentille === true);
  const requete = useRecettes(params, lentille === true && pret);
  const nouvelle = params.get("piece") === "nouvelle";
  const piece = nouvelle ? null : Number(params.get("piece")) || null;
  const modifier = params.get("mode") === "modifier";
  const dupliquer = Number(params.get("dupliquer")) || null;
  // Le mouvement du Rapprochement dont on crée la recette (`?piece=nouvelle&depuis=`).
  const depuis = nouvelle ? Number(params.get("depuis")) || null : null;
  const t = useTableauPieces({ ecran: ECRAN, liste: requete.data, cle: "recettes", cleFiche: "recette", enregistrerChamp: enregistrerChampRecette });
  const formulaire = useFormulaireRecette({ actif: lentille === true && t.listes });
  const cellule: Cellules<LigneRecette, OptionsRecette> = { ...t.cellule, options: formulaire.data?.options ?? null };

  return (
    <CadreAdministratif
      titre="Recettes"
      ecran="revenues"
      lentille={lentille}
      requete={requete}
      sousTitre={(l) => [l.contexte.structure?.nom ?? "Toutes les structures", l.contexte.exercice ? `Exercice ${l.contexte.exercice}` : "Tous les exercices"].join(" · ")}
      actions={() => (
        <Link to={avec(params, { piece: "nouvelle", mode: null, dupliquer: null, depuis: null })} className={`${bouton.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
          <span aria-hidden="true">+</span>Nouvelle recette
        </Link>
      )}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {requete.isPlaceholderData ? "Mise à jour de la liste…" : ""}
          </p>
          <p role="status" className="sr-only" data-testid="annonce">
            {t.annonce}
          </p>
          <Onglets ecran={ECRAN} liste={l} />
          <Filtres ecran={ECRAN} liste={l} />
          {l.lignes.length === 0 ? (
            <Vide ecran={ECRAN} liste={l} />
          ) : (
            <>
              {l.tronque && (
                <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                  Les {l.plafond.toLocaleString("fr-BE")} recettes les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Affine les filtres pour voir les autres. Les totaux portent sur tout le filtre.
                </p>
              )}
              <Tableau<LigneRecette>
                legende="Recettes"
                colonnes={l.colonnes}
                definitions={definitions(l, params, cellule)}
                lignes={l.lignes}
                cle={(d) => d.id}
                courante={piece}
                piedLibelle={`Total · ${l.total === 1 ? "1 recette" : `${l.total.toLocaleString("fr-BE")} recettes`}`}
                onColonnes={t.poserColonnes}
                onOuvrir={(d) => naviguer(avec(params, { piece: String(d.id), mode: null, dupliquer: null }))}
                ouvrir={(d) => <OuvrirDetail to={avec(params, { piece: String(d.id), mode: null, dupliquer: null })} nom={d.name} />}
              />
            </>
          )}
          {(piece !== null || nouvelle) && (
            <TiroirRecette
              id={piece}
              modifier={modifier}
              dupliquer={nouvelle ? dupliquer : null}
              depuis={depuis}
              titre={l.lignes.find((d) => d.id === piece)?.name ?? null}
              aller={(changements) => naviguer(avec(params, { mode: null, dupliquer: null, depuis: null, ...changements }), { replace: true })}
              versRapprochement={(annonce) => naviguer(retourRapprochement(params), { replace: true, state: { annonce } })}
              annoncer={t.setAnnonce}
              onFermer={t.fermerTiroir}
              onSupprimee={t.supprimee}
              retour={t.retour}
            />
          )}
        </div>
      )}
    </CadreAdministratif>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function definitions(liste: ListeRecettes, params: URLSearchParams, cellule: Cellules<LigneRecette, OptionsRecette>): Record<string, DefinitionColonne<LigneRecette>> {
  const o = cellule.options;
  const editable = editables<LigneRecette>(liste.colonnes.libelles, cellule);
  const plusieursTaux = (d: LigneRecette) => (d.multi_taux ? "plusieurs taux : se modifie depuis la fiche" : null);
  const fiche = (d: LigneRecette) => avec(params, { piece: String(d.id), mode: null, dupliquer: null });
  const client = (d: LigneRecette) =>
    d.client || d.especes ? (
      <span className="flex min-w-0 items-center gap-1.5">
        {d.client && (
          <Lien url={d.client.url} className={`inline-flex min-h-11 min-w-0 items-center truncate text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}>
            {d.client.nom}
          </Lien>
        )}
        {d.especes && <span className="flex-none rounded-md bg-tuile-ble px-1.5 text-xs font-bold text-ton-attention">Espèces</span>}
      </span>
    ) : null;
  const pole = (d: LigneRecette) => d.pole && <span className="rounded-md bg-tuile-pousse px-1.5 text-xs font-bold leading-5 text-ton-succes">{d.pole.nom}</span>;
  const statut = (d: LigneRecette) => <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${STATUTS[d.status.cle] ?? STATUTS.draft}`}>{d.status.libelle}</span>;

  return {
    date: { rendu: editable("date", "date", (d) => jour(d.date), (d) => d.valeurs.date ?? "", { type: "date" }) },
    number: { rendu: (d) => d.number && <span className="font-mono text-xs text-encre-douce">{d.number}</span> },
    allocation: { rendu: (d) => (d.allocation ? "Oui" : "Non") },
    pole: { rendu: editable("pole", "pole_id", pole, (d) => d.valeurs.pole_id ?? "", o && { type: "choix", options: o.poles, vide: "Sans pôle" }) },
    amount_excl_vat: {
      droite: true,
      rendu: editable("amount_excl_vat", "amount_excl_vat", (d) => euros(d.amount_excl_vat), (d) => d.valeurs.amount_excl_vat, { type: "montant" }, { figee: plusieursTaux }),
      total: euros(liste.totaux.amount_excl_vat),
    },
    category: { rendu: editable("category", "category", (d) => d.category, (d) => d.valeurs.category, { type: "texte", suggestions: o?.categories }) },
    name: { rendu: editable("name", "name", (d) => <LibelleOuvrant to={fiche(d)} nom={d.name} />, (d) => d.valeurs.name, { type: "texte" }, { declencheur: "crayon" }) },
    client: {
      rendu: editable("client", "contact_id", client, (d) => d.valeurs.contact_id ?? "", { type: "recherche", chercher: chercherContacts, vide: "Aucun client" }, {
        declencheur: "crayon",
        libelle: (d) => (d.valeurs.contact_id ? (d.client?.nom ?? null) : null),
      }),
    },
    project: {
      rendu: editable("project", "project_id", (d) => d.project.join(", "), (d) => d.valeurs.project_id ?? "", { type: "recherche", chercher: (q, signal) => chercherProjets(q, signal), vide: "Aucun projet" }, {
        figee: (d) => (d.valeurs.plusieurs_projets ? "plusieurs projets : se répartit depuis la fiche" : null),
        libelle: (d) => (d.valeurs.project_id ? (d.project[0] ?? null) : null),
      }),
    },
    vat_rate: {
      rendu: editable(
        "vat_rate",
        "vat_rate",
        (d) => (
          <span className="text-xs text-encre-douce">
            {d.vat_rate}
            {d.multi_taux && <span className="ml-1 rounded-md bg-tuile-lavande px-1.5 font-bold text-prune">Multi-taux</span>}
          </span>
        ),
        (d) => d.valeurs.vat_rate,
        o && { type: "choix", options: o.taux },
        { figee: plusieursTaux },
      ),
    },
    status: { rendu: editable("status", "status", statut, (d) => d.valeurs.status, o && { type: "choix", options: o.statuts }) },
    received_at: { rendu: editable("received_at", "received_at", (d) => jour(d.received_at), (d) => d.valeurs.received_at ?? "", { type: "date" }) },
    payment_method: { rendu: editable("payment_method", "payment_method", (d) => d.payment_method, (d) => d.valeurs.payment_method, o && { type: "choix", options: o.encaissements }) },
    piece: { rendu: (d) => <Justificatif ligne={d} lienFiche={fiche(d)} /> },
    total_incl_vat: {
      droite: true,
      rendu: editable(
        "total_incl_vat",
        "total_incl_vat",
        (d) => (
          <span className="flex flex-col items-end">
            <span className="font-bold text-encre">{euros(d.total_incl_vat)}</span>
            {d.contribution !== null && d.contribution > 0 && <span className="text-xs font-normal text-texte-discret">dont {euros(d.contribution)} de contribution</span>}
          </span>
        ),
        (d) => d.valeurs.total_incl_vat,
        { type: "montant" },
        { figee: plusieursTaux },
      ),
      total: euros(liste.totaux.total_incl_vat),
    },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

// La fiche (`id`), son formulaire (`modifier`), ou une nouvelle recette (`id`
// nul, éventuellement la copie de `dupliquer`).
function TiroirRecette({
  id,
  modifier,
  dupliquer,
  depuis,
  titre,
  aller,
  versRapprochement,
  annoncer,
  onFermer,
  onSupprimee,
  retour,
}: {
  id: number | null;
  modifier: boolean;
  dupliquer: number | null;
  depuis: number | null;
  titre: string | null;
  aller: Aller;
  versRapprochement: (annonce: string) => void;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprimee: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const requete = useRecette(id !== null && !modifier ? id : null);
  const titreId = useId();
  const enregistree = (fiche: FicheRecette, creee: boolean, rapprochement?: Rapprochee) => {
    const nom = fiche.libelle ?? "Sans libellé";
    if (rapprochement?.fait) {
      // Née d'un mouvement et rapprochée : retour au Rapprochement, sur le mouvement suivant.
      versRapprochement(`Recette « ${nom} » créée et rapprochée du mouvement.`);
      return;
    }
    annoncer(
      rapprochement
        ? `Recette « ${nom} » créée, mais le rapprochement a échoué : ${rapprochement.message}`
        : creee
          ? `Recette « ${nom} » créée.`
          : "Recette enregistrée.",
    );
    aller({ piece: String(fiche.id) });
  };
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      {id === null || modifier ? (
        <FormulaireRecette
          id={id}
          dupliquer={dupliquer}
          depuis={depuis}
          titreId={titreId}
          entete={<Fermer onFermer={onFermer} />}
          onEnregistree={enregistree}
          onAnnuler={() => (id === null ? onFermer() : aller({ piece: String(id) }))}
        />
      ) : requete.data ? (
        <Fiche key={requete.data.id} fiche={requete.data} titreId={titreId} aller={aller} annoncer={annoncer} onFermer={onFermer} onSupprimee={() => onSupprimee(requete.data!.id)} />
      ) : (
        <ChargementFiche titreId={titreId} titre={titre ?? "Recette"} erreur={requete.isError ? "Impossible de charger cette recette." : null} onFermer={onFermer} />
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
  fiche: FicheRecette;
  titreId: string;
  aller: Aller;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprimee: () => void;
}) {
  const dt = "text-xs text-texte-discret";
  const titre = useTitreFiche();
  const envoi = fiche.facture?.envoi;
  const secondaire = `${bouton} border border-encre/10 bg-white text-encre`;
  return (
    <article className="flex flex-col" data-testid="fiche-recette">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          {fiche.numero && <span className="font-mono">{fiche.numero}</span>}
          <span className={`rounded-full px-2 py-0.5 font-bold ${STATUTS[fiche.statut.cle] ?? STATUTS.draft}`}>{fiche.statut.libelle}</span>
          {fiche.client && (
            <Lien url={fiche.client.url} className={`inline-flex min-h-11 min-w-0 items-center truncate underline ${focus}`}>
              {fiche.client.nom}
            </Lien>
          )}
          {fiche.especes && <span className="rounded-md bg-tuile-ble px-1.5 font-bold text-ton-attention">Espèces</span>}
          <span className="ml-auto">
            <Fermer onFermer={onFermer} />
          </span>
        </div>
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {fiche.libelle ?? "Sans libellé"}
        </h2>
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(fiche.ttc_cents)}</p>
        <p className="m-0 mt-0.5 text-xs tabular-nums text-encre-douce">
          HT {euros(fiche.ht_cents)} · TVA {euros(fiche.tva_cents)} ({fiche.taux})
        </p>
        <p className="m-0 mt-1 flex flex-wrap items-center gap-x-2 text-sm" data-testid="facture">
          {fiche.facture ? (
            <>
              <Lien url={fiche.facture.url} className={`inline-flex min-h-11 items-center ${lien}`}>
                {fiche.facture.libelle}
              </Lien>
              {envoi?.statut && (
                <span className="text-xs text-encre-douce">
                  {envoi.canal ? `${envoi.canal} : ` : ""}
                  {envoi.statut.libelle}
                </span>
              )}
            </>
          ) : (
            fiche.emettre_facture && (
              <Lien url={fiche.emettre_facture} className={`inline-flex min-h-11 items-center ${lien}`}>
                Émettre une facture
              </Lien>
            )
          )}
          {fiche.peppol && <span className="rounded-md bg-fond-vide px-1.5 text-xs font-bold text-encre-douce">Reprise de Billit (Peppol)</span>}
        </p>
        <div className="mt-3 flex flex-wrap gap-2">
          <button type="button" onClick={() => aller({ piece: String(fiche.id), mode: "modifier" })} className={`${bouton} bg-encre text-white hover:bg-encre-douce`}>
            Modifier
          </button>
          {/* v1 : une recette facturée se duplique par sa facture (un brouillon neuf). */}
          {fiche.liens.dupliquer_facture ? (
            <Lien url={fiche.liens.dupliquer_facture} className={secondaire}>
              Dupliquer la facture
            </Lien>
          ) : (
            <button type="button" onClick={() => aller({ piece: "nouvelle", dupliquer: String(fiche.id) })} className={secondaire}>
              Dupliquer
            </button>
          )}
        </div>
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {fiche.lignes.length > 0 && (
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">Lignes</h3>
            <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0 text-sm">
              {fiche.lignes.map((l, i) => (
                <li key={i} className="flex flex-wrap justify-between gap-x-3 gap-y-1 px-3 py-2">
                  <span className="min-w-0 break-words">{l.libelle ?? "Sans libellé"}</span>
                  <span className="flex-none tabular-nums">
                    {l.taux} · <strong>{euros(l.ht_cents)}</strong>
                  </span>
                </li>
              ))}
            </ul>
          </section>
        )}

        <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-3 text-sm">
          <div>
            <dt className={dt}>Date</dt>
            <dd className="m-0 tabular-nums">{jour(fiche.date) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Date d'encaissement</dt>
            <dd className="m-0 tabular-nums">{jour(fiche.date_encaissement) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Mode d'encaissement</dt>
            <dd className="m-0">{fiche.mode_encaissement}</dd>
          </div>
          <div>
            <dt className={dt}>Catégorie</dt>
            <dd className="m-0">{fiche.categorie ?? <Empty />}</dd>
          </div>
          {fiche.rubrique && (
            <div>
              <dt className={dt}>Rubrique des comptes annuels</dt>
              <dd className="m-0">{fiche.rubrique}</dd>
            </div>
          )}
          <div>
            <dt className={dt}>Pôle</dt>
            <dd className="m-0">{fiche.pole?.nom ?? <Empty />}</dd>
          </div>
          {fiche.structure && (
            <div>
              <dt className={dt}>Structure</dt>
              <dd className="m-0">{fiche.structure}</dd>
            </div>
          )}
          <div>
            <dt className={dt}>Contribution au fonctionnement</dt>
            <dd className="m-0 tabular-nums">{fiche.contribution_cents ? euros(fiche.contribution_cents) : <Empty />}</dd>
          </div>
          {fiche.ventilation.length > 0 && (
            <div className="col-span-2">
              <dt className={dt}>Ventilation par projet</dt>
              <dd className="m-0">{fiche.ventilation.map((v) => `${v.projet ?? "Projet retiré"} : ${euros(v.montant_cents)}`).join(" · ")}</dd>
            </div>
          )}
          {fiche.inscriptions && (
            <div className="col-span-2">
              <dt className={dt}>Recette d'inscriptions</dt>
              <dd className="m-0">Déjà comptée dans Academy par les paiements des inscriptions.</dd>
            </div>
          )}
        </dl>

        <Justificatifs
          fiche={fiche}
          apres={fiche.origine_interne && !fiche.justificatifs.length ? <p className="m-0 text-sm text-encre-douce">{fiche.origine_interne}. Pas de justificatif attendu.</p> : undefined}
        />
        <Mouvements fiche={fiche} />
        <Journal journal={fiche.journal} />
        <Suppression ecran={ECRAN} fiche={fiche} supprimer={supprimerRecette} annoncer={annoncer} onSupprimee={onSupprimee} />
      </div>
    </article>
  );
}
