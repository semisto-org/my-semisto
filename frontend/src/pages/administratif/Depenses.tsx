import { useEffect, useId, useRef } from "react";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import {
  chercherContacts,
  chercherProjets,
  enregistrerChamp,
  euros,
  supprimerDepense,
  useDepense,
  useDepenses,
  useFormulaireDepense,
  type FicheDepense,
  type LigneDepense,
  type ListeDepenses,
  type OptionsDepense,
} from "../../api/administratif";
import { bouton, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { FormulaireDepense, type Rapprochee } from "./FormulaireDepense";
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

// v2 : les Dépenses d'Administratif (v1 `administratio/expenses`, dont la liste et la fiche redirigent ici ; les filtres sont retenus d'une visite à l'autre, `useFiltresMemorises`). Les onglets
// de statut comptés dans les autres filtres, les filtres de la v1 (mêmes
// paramètres d'adresse), le tableau aux colonnes choisies par la personne et
// aux cellules qui se modifient sur place, ses totaux sur tout le filtre, et le
// tiroir (`?piece=`, un lien qui se partage) : la fiche d'une pièce, son
// journal et sa suppression ; Modifier (`&mode=modifier`), Dupliquer
// (`?piece=nouvelle&dupliquer=`) et Nouvelle dépense (`?piece=nouvelle`).

const ECRAN: Ecran = {
  base: "/administration/expenses",
  memoire: "depenses",
  singulier: "dépense",
  pluriel: "dépenses",
  ventiles: "depenses",
  Nom: "Dépense",
  recherche: "Libellé, fournisseur, catégorie",
  vide: "Enregistre ici les factures, frais et autres sorties d'argent du hub.",
};
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(ECRAN.base, params, changements);

const STATUTS: Record<string, string> = {
  planned: "bg-encre/7 text-encre-douce",
  processing: "bg-tuile-ble text-ton-attention",
  ready_for_payment: "bg-tuile-lavande text-prune",
  paid: "bg-tuile-pousse text-ton-succes",
};

export function Depenses() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const pret = useFiltresMemorises("depenses", lentille === true);
  const requete = useDepenses(params, lentille === true && pret);
  const nouvelle = params.get("piece") === "nouvelle";
  const piece = nouvelle ? null : Number(params.get("piece")) || null;
  const modifier = params.get("mode") === "modifier";
  const dupliquer = Number(params.get("dupliquer")) || null;
  // Le mouvement du Rapprochement dont on crée la dépense (`?piece=nouvelle&depuis=`).
  const depuis = nouvelle ? Number(params.get("depuis")) || null : null;
  const t = useTableauPieces({ ecran: ECRAN, liste: requete.data, cle: "depenses", cleFiche: "depense", enregistrerChamp });
  const formulaire = useFormulaireDepense({ actif: lentille === true && t.listes });
  const cellule: Cellules<LigneDepense, OptionsDepense> = { ...t.cellule, options: formulaire.data?.options ?? null };
  // Un écran qui mène ici après un geste (Peppol : « Créer la dépense ») passe
  // son message dans l'état de navigation ; on le dit une fois, la liste là.
  const lieu = useLocation();
  const recue = (lieu.state as { annonce?: string } | null)?.annonce;
  const dite = useRef<string | null>(null);
  const { setAnnonce } = t;
  const chargee = requete.data !== undefined;
  useEffect(() => {
    if (!recue || !chargee || dite.current === lieu.key) return;
    dite.current = lieu.key;
    setAnnonce(recue);
  }, [recue, chargee, lieu.key, setAnnonce]);

  return (
    <CadreAdministratif
      titre="Dépenses"
      ecran="expenses"
      lentille={lentille}
      requete={requete}
      sousTitre={(l) => [l.contexte.structure?.nom ?? "Toutes les structures", l.contexte.exercice ? `Exercice ${l.contexte.exercice}` : "Tous les exercices"].join(" · ")}
      actions={(l) => (
        <>
          {/* La boîte Peppol se relève depuis son écran (v1 : le bouton « Récupérer » de la liste). */}
          <a href={l.liens.peppol} className={`${bouton} border border-encre/15 bg-white text-encre hover:bg-canevas`}>
            {l.peppol_a_traiter === 0 ? "Factures Peppol" : l.peppol_a_traiter === 1 ? "1 facture Peppol à traiter" : `${l.peppol_a_traiter} factures Peppol à traiter`}
          </a>
          <Link to={avec(params, { piece: "nouvelle", mode: null, dupliquer: null, depuis: null })} className={`${bouton.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouvelle dépense
          </Link>
        </>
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
                  Les {l.plafond.toLocaleString("fr-BE")} dépenses les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Affine les filtres pour voir les autres. Les totaux portent sur tout le filtre.
                </p>
              )}
              <Tableau<LigneDepense>
                legende="Dépenses"
                colonnes={l.colonnes}
                definitions={definitions(l, params, cellule)}
                lignes={l.lignes}
                cle={(d) => d.id}
                courante={piece}
                piedLibelle={`Total · ${l.total === 1 ? "1 dépense" : `${l.total.toLocaleString("fr-BE")} dépenses`}`}
                onColonnes={t.poserColonnes}
                onOuvrir={(d) => naviguer(avec(params, { piece: String(d.id), mode: null, dupliquer: null }))}
                ouvrir={(d) => <OuvrirDetail to={avec(params, { piece: String(d.id), mode: null, dupliquer: null })} nom={d.name} />}
              />
            </>
          )}
          {(piece !== null || nouvelle) && (
            <TiroirDepense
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

function definitions(liste: ListeDepenses, params: URLSearchParams, cellule: Cellules<LigneDepense, OptionsDepense>): Record<string, DefinitionColonne<LigneDepense>> {
  const o = cellule.options;
  const editable = editables<LigneDepense>(liste.colonnes.libelles, cellule);
  const plusieursTaux = (d: LigneDepense) => (d.multi_taux ? "plusieurs taux : se modifie depuis la fiche" : null);
  const ouvrir = (d: LigneDepense) => <LibelleOuvrant to={avec(params, { piece: String(d.id), mode: null, dupliquer: null })} nom={d.name} />;
  const fournisseur = (d: LigneDepense) =>
    d.supplier || d.especes ? (
      <span className="flex min-w-0 items-center gap-1.5">
        {d.supplier && (
          <Lien url={d.supplier.url} className={`inline-flex min-h-11 min-w-0 items-center truncate text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}>
            {d.supplier.nom}
          </Lien>
        )}
        {d.especes && <span className="flex-none rounded-md bg-tuile-ble px-1.5 text-xs font-bold text-ton-attention">Espèces</span>}
      </span>
    ) : null;
  const poles = (d: LigneDepense) =>
    d.poles.length ? (
      <span className="flex gap-1">
        {d.poles.map((p) => (
          <span key={p.id} className="rounded-md bg-tuile-pousse px-1.5 text-xs font-bold leading-5 text-ton-succes">
            {p.nom}
          </span>
        ))}
      </span>
    ) : null;
  const statut = (d: LigneDepense) => <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${STATUTS[d.status.cle] ?? STATUTS.planned}`}>{d.status.libelle}</span>;

  return {
    date: { rendu: editable("date", "invoice_date", (d) => jour(d.date), (d) => d.valeurs.invoice_date ?? "", { type: "date" }) },
    number: { rendu: (d) => d.number && <span className="font-mono text-xs text-encre-douce">{d.number}</span> },
    allocation: { rendu: (d) => (d.allocation ? "Oui" : "Non") },
    supplier: {
      rendu: editable("supplier", "supplier_contact_id", fournisseur, (d) => d.valeurs.supplier_contact_id ?? "", { type: "recherche", chercher: chercherContacts, vide: "Aucun fournisseur" }, {
        declencheur: "crayon",
        libelle: (d) => (d.valeurs.supplier_contact_id ? (d.supplier?.nom ?? null) : null),
      }),
    },
    name: { rendu: editable("name", "name", ouvrir, (d) => d.valeurs.name, { type: "texte" }, { declencheur: "crayon" }) },
    category: { rendu: editable("category", "category", (d) => d.category, (d) => d.valeurs.category, { type: "texte", suggestions: o?.categories }) },
    poles: { rendu: editable("poles", "pole_ids", poles, (d) => d.valeurs.pole_ids, o && { type: "multiple", options: o.poles }) },
    project: {
      rendu: editable("project", "project_id", (d) => d.project.join(", "), (d) => d.valeurs.project_id ?? "", { type: "recherche", chercher: (q, signal) => chercherProjets(q, signal), vide: "Aucun projet" }, {
        figee: (d) => (d.valeurs.plusieurs_projets ? "plusieurs projets : se répartit depuis la fiche" : null),
        libelle: (d) => (d.valeurs.project_id ? (d.project[0] ?? null) : null),
      }),
    },
    amount_excl_vat: {
      droite: true,
      rendu: editable("amount_excl_vat", "amount_excl_vat", (d) => euros(d.amount_excl_vat), (d) => d.valeurs.amount_excl_vat, { type: "montant" }, { figee: plusieursTaux }),
      total: euros(liste.totaux.amount_excl_vat),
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
    payment_date: { rendu: editable("payment_date", "payment_date", (d) => jour(d.payment_date), (d) => d.valeurs.payment_date ?? "", { type: "date" }) },
    payment_type: { rendu: editable("payment_type", "payment_type", (d) => d.payment_type, (d) => d.valeurs.payment_type, o && { type: "choix", options: o.paiements }) },
    piece: { rendu: (d) => <Justificatif ligne={d} lienFiche={avec(params, { piece: String(d.id), mode: null, dupliquer: null })} /> },
    total_incl_vat: {
      droite: true,
      rendu: editable(
        "total_incl_vat",
        "total_incl_vat",
        (d) => <span className="font-bold text-encre">{euros(d.total_incl_vat)}</span>,
        (d) => d.valeurs.total_incl_vat,
        { type: "montant" },
        { figee: plusieursTaux },
      ),
      total: euros(liste.totaux.total_incl_vat),
    },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

// Le tiroir : la fiche (`id`), son formulaire (`modifier`), ou une nouvelle
// dépense (`id` nul, éventuellement la copie de `dupliquer`). `titre` : le
// libellé de la rangée, pour nommer le tiroir pendant le chargement.
function TiroirDepense({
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
  const requete = useDepense(id !== null && !modifier ? id : null);
  const titreId = useId();
  const enregistree = (fiche: FicheDepense, creee: boolean, rapprochement?: Rapprochee) => {
    const nom = fiche.libelle ?? "Sans libellé";
    if (rapprochement?.fait) {
      // Née d'un mouvement et rapprochée : retour au Rapprochement, sur le mouvement suivant.
      versRapprochement(`Dépense « ${nom} » créée et rapprochée du mouvement.`);
      return;
    }
    annoncer(
      rapprochement
        ? `Dépense « ${nom} » créée, mais le rapprochement a échoué : ${rapprochement.message}`
        : creee
          ? `Dépense « ${nom} » créée.`
          : "Dépense enregistrée.",
    );
    aller({ piece: String(fiche.id) });
  };
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      {id === null || modifier ? (
        <FormulaireDepense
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
        <ChargementFiche titreId={titreId} titre={titre ?? "Dépense"} erreur={requete.isError ? "Impossible de charger cette dépense." : null} onFermer={onFermer} />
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
  fiche: FicheDepense;
  titreId: string;
  aller: Aller;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprimee: () => void;
}) {
  const dt = "text-xs text-texte-discret";
  const titre = useTitreFiche();
  return (
    <article className="flex flex-col" data-testid="fiche-depense">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          {fiche.numero && <span className="font-mono">{fiche.numero}</span>}
          <span className={`rounded-full px-2 py-0.5 font-bold ${STATUTS[fiche.statut.cle] ?? STATUTS.planned}`}>{fiche.statut.libelle}</span>
          {fiche.fournisseur && (
            <Lien url={fiche.fournisseur.url} className={`inline-flex min-h-11 min-w-0 items-center truncate underline ${focus}`}>
              {fiche.fournisseur.nom}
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
        <div className="mt-3 flex flex-wrap gap-2">
          <button type="button" onClick={() => aller({ piece: String(fiche.id), mode: "modifier" })} className={`${bouton} bg-encre text-white hover:bg-encre-douce`}>
            Modifier
          </button>
          <button type="button" onClick={() => aller({ piece: "nouvelle", dupliquer: String(fiche.id) })} className={`${bouton} border border-encre/10 bg-white text-encre`}>
            Dupliquer
          </button>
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
            <dt className={dt}>Date de facture</dt>
            <dd className="m-0 tabular-nums">{jour(fiche.date_facture) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Date de paiement</dt>
            <dd className="m-0 tabular-nums">{jour(fiche.date_paiement) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Catégorie</dt>
            <dd className="m-0">{fiche.categorie ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Pôles</dt>
            <dd className="m-0">{fiche.poles.length ? fiche.poles.map((p) => p.nom).join(", ") : <Empty />}</dd>
          </div>
          {fiche.structure && (
            <div>
              <dt className={dt}>Structure</dt>
              <dd className="m-0">{fiche.structure}</dd>
            </div>
          )}
          {fiche.ventilation.length > 0 && (
            <div className="col-span-2">
              <dt className={dt}>Ventilation par projet</dt>
              <dd className="m-0">{fiche.ventilation.map((v) => `${v.projet ?? "Projet retiré"} : ${euros(v.montant_cents)}`).join(" · ")}</dd>
            </div>
          )}
        </dl>


        <Justificatifs fiche={fiche} />
        <Mouvements fiche={fiche} />
        <Journal journal={fiche.journal} />
        <Suppression ecran={ECRAN} fiche={fiche} supprimer={supprimerDepense} annoncer={annoncer} onSupprimee={onSupprimee} />
      </div>
    </article>
  );
}
