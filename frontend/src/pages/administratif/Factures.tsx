import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros } from "../../api/administratif";
import {
  enregistrerChampFacture,
  gesteFacture,
  supprimerFacture,
  texteRefus,
  useFacture,
  useFactures,
  type FicheFacture,
  type GesteFacture,
  type LigneFacture,
  type ListeFactures,
} from "../../api/administratifFactures";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Empty } from "../../ui/Empty";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { FormulaireFacture } from "./FormulaireFacture";
import {
  ChargementFiche,
  Fermer,
  LibelleOuvrant,
  OuvrirDetail,
  avec as avecBase,
  editables,
  jour,
  lien,
  useTableauPieces,
  useTitreFiche,
  type Aller,
  type Cellules,
  type Ecran,
  Onglets,
} from "./PiecesCommunes";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "../../ui/Tiroir";

// La date du jour de la personne (calendrier local), pas celle de Greenwich : le soir, toISOString donnerait demain.
function aujourdhuiLocal(): string {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

// v2 : les factures de vente d'Administratif (v1 `administratio/invoices`) : un
// tableau « façon Airtable » (colonnes choisies et ordonnées, objet et échéance
// d'un brouillon corrigés sur place, totaux en pied, sans pagination) ; la
// facture s'ouvre dans le tiroir (`?piece=`), où le brouillon se modifie, et d'où
// partent les gestes d'argent. Une facture émise est immuable (numéro légal) :
// seule une note de crédit la corrige. Envoi par Peppol (Recommand) ou par
// courriel pour un particulier, ou « Marquer comme envoyée » hors My Semisto.
// L'émission, la numérotation et la TVA restent celles du serveur.

const ECRAN: Ecran = {
  base: "/administration/invoices",
  singulier: "facture",
  pluriel: "factures",
  Nom: "Facture",
  recherche: "Rechercher un client, un objet, un numéro",
  vide: "Une facture se prépare en brouillon, puis s'émet : elle reçoit alors son numéro, son PDF et sa recette.",
};
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(ECRAN.base, params, changements);
const compte = (n: number) => (n === 1 ? "1 facture" : `${n.toLocaleString("fr-BE")} factures`);

const pastille = "inline-flex items-center rounded-full px-2 py-0.5 text-xs font-bold ring-1 ring-inset";

export function Statut({ f }: { f: Pick<LigneFacture, "status" | "sent"> }) {
  const texte = f.status === "issued" ? (f.sent ? "Envoyée" : "Émise") : "Brouillon";
  const ton = f.status === "issued" ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : "bg-fond-vide text-encre-douce ring-encre/10";
  return <span className={`${pastille} ${ton}`}>{texte}</span>;
}

const LIVRAISON: Record<string, string> = { delivered: "Livrée", failed: "Échec de livraison", pending: "En cours de livraison" };
const CANAUX: Record<string, string> = { peppol: "Peppol", email: "Courriel", manual: "Hors My Semisto" };

export function Factures() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const requete = useFactures(params, lentille === true);
  const nouvelle = params.get("piece") === "nouvelle";
  const piece = nouvelle ? null : Number(params.get("piece")) || null;
  const modifier = params.get("mode") === "modifier";
  const t = useTableauPieces({ ecran: ECRAN, liste: requete.data, cle: "factures", cleFiche: "facture", enregistrerChamp: enregistrerChampFacture, nom: (l) => l.title });

  return (
    <CadreAdministratif
      titre="Factures"
      ecran="sales_invoices"
      lentille={lentille}
      requete={requete}
      nonFiltre
      sousTitre={() => "Les factures de vente, écrites et émises ici. Le numéro est attribué à l'émission ; la recette suit."}
      actions={() => (
        <>
          <Link to="/administration/invoice-templates" className={`${bouton} border border-encre/10 bg-white text-encre`}>
            Message des factures
          </Link>
          <Link to={avec(params, { piece: "nouvelle", mode: null, recette: null, dupliquer: null })} className={`${bouton.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouvelle facture
          </Link>
        </>
      )}
    >
      {(l) => {
        const cellule: Cellules<LigneFacture, null> = { ...t.cellule, options: null };
        return (
          <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
            <p role="status" className="sr-only">
              {requete.isPlaceholderData ? "Mise à jour de la liste…" : ""}
            </p>
            <p role="status" className="sr-only" data-testid="annonce">
              {t.annonce}
            </p>
            <Onglets ecran={ECRAN} liste={l} />
            <Recherche valeur={l.filtres.q ?? ""} emis={l.totaux.emis_ttc_cents} />
            {l.lignes.length === 0 ? (
              <div className={`${carte} p-6`} data-testid="liste-vide">
                <h2 className="m-0 text-lg font-black text-encre">Aucune facture</h2>
                <p className="mb-0 mt-1 text-encre-douce">{l.aucune ? ECRAN.vide : "Aucune facture ne correspond à ce filtre."}</p>
              </div>
            ) : (
              <>
                {l.tronque && (
                  <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                    Les {l.plafond.toLocaleString("fr-BE")} factures les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Les totaux portent sur tout le filtre.
                  </p>
                )}
                <Tableau<LigneFacture>
                  legende="Factures"
                  colonnes={l.colonnes}
                  definitions={definitions(l, params, cellule)}
                  lignes={l.lignes}
                  cle={(d) => d.id}
                  courante={piece}
                  piedLibelle={`Total · ${compte(l.total)}`}
                  onColonnes={t.poserColonnes}
                  onOuvrir={(d) => naviguer(avec(params, { piece: String(d.id), mode: null }))}
                  ouvrir={(d) => <OuvrirDetail to={avec(params, { piece: String(d.id), mode: null })} nom={d.title} />}
                />
              </>
            )}
            {(piece !== null || nouvelle) && (
              <TiroirFacture
                id={piece}
                modifier={modifier}
                recette={params.get("recette")}
                dupliquer={params.get("dupliquer")}
                titre={l.lignes.find((d) => d.id === piece)?.label ?? null}
                aller={(changements) => naviguer(avec(params, { mode: null, recette: null, dupliquer: null, ...changements }), { replace: true })}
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

// ── La recherche ─────────────────────────────────────────────────────────────

function Recherche({ valeur, emis }: { valeur: string; emis: number }) {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const [q, setQ] = useState(valeur);
  const id = useId();
  useEffect(() => setQ(valeur), [valeur]);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    naviguer(avec(params, { q: q.trim() || null, piece: null }));
  };
  return (
    <form role="search" aria-label="Rechercher une facture" onSubmit={envoyer} className="flex flex-wrap items-end gap-2">
      <label htmlFor={id} className="sr-only">
        Recherche
      </label>
      <input
        id={id}
        type="search"
        value={q}
        onChange={(e) => setQ(e.target.value)}
        placeholder={ECRAN.recherche}
        className={`min-h-11 min-w-0 flex-[1_1_16rem] rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
      />
      <button type="submit" className={`${bouton} bg-encre text-white`}>
        Rechercher
      </button>
      {valeur && (
        <Link to={avec(params, { q: null, piece: null })} className={`inline-flex min-h-11 items-center px-2 text-sm ${lien}`}>
          Effacer la recherche
        </Link>
      )}
      <span className="ml-auto text-xs text-encre-douce">
        Émis : <strong className="tabular-nums text-encre" data-testid="total-emis">{euros(emis)}</strong>
      </span>
    </form>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

const FIGEE = "facture émise : elle ne se corrige que par une note de crédit";

function definitions(liste: ListeFactures, params: URLSearchParams, cellule: Cellules<LigneFacture, null>): Record<string, DefinitionColonne<LigneFacture>> {
  const editable = editables<LigneFacture>(liste.colonnes.libelles, cellule);
  const fiche = (d: LigneFacture) => avec(params, { piece: String(d.id), mode: null });
  const figee = (d: LigneFacture) => (d.status === "draft" ? null : FIGEE);
  const objet = (d: LigneFacture) => (
    <span className="flex min-w-0 max-w-[28rem] items-center gap-2">
      <span className="min-w-0 truncate">
        <LibelleOuvrant to={fiche(d)} nom={d.kind === "credit_note" ? `Note de crédit · ${d.title}` : d.title} />
      </span>
    </span>
  );
  return {
    number: { rendu: (d) => <span className="font-mono text-xs text-encre-douce">{d.reference ?? "–"}</span> },
    date: { rendu: (d) => <span className="tabular-nums">{jour(d.issue_date)}</span> },
    client: { rendu: (d) => <span className="block max-w-52 truncate">{d.buyer_name}</span> },
    title: { rendu: (d) => (d.status === "draft" ? editable("title", "title", objet, (x) => x.title, { type: "texte" }, { declencheur: "crayon" })(d) : <span title={FIGEE}>{objet(d)}</span>) },
    structure: { rendu: (d) => d.structure?.name },
    pole: { rendu: (d) => d.pole?.name },
    status: { rendu: (d) => <Statut f={d} /> },
    delivery: { rendu: (d) => <Livraison f={d} /> },
    due_date: { rendu: editable("due_date", "due_date", (d) => <span className="tabular-nums">{jour(d.due_date)}</span>, (d) => d.due_date ?? "", { type: "date" }, { figee }) },
    amount_excl_vat: {
      droite: true,
      rendu: (d) => <span className="tabular-nums">{euros(d.kind === "credit_note" ? -d.amount_excl_vat_cents : d.amount_excl_vat_cents)}</span>,
      total: euros(liste.totaux.ht_cents),
    },
    total: { droite: true, rendu: (d) => <strong className="tabular-nums">{euros(d.signed_total_incl_vat_cents)}</strong>, total: euros(liste.totaux.ttc_cents) },
  };
}

function Livraison({ f }: { f: LigneFacture }) {
  if (f.delivery_channel === "manual") return <span className={`${pastille} bg-tuile-pousse text-ton-succes ring-ton-succes/20`}>{CANAUX.manual}</span>;
  if (f.delivery_status) {
    const ton = f.delivery_status === "delivered" ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : f.delivery_status === "failed" ? "bg-tuile-rose text-ton-erreur ring-alerte/30" : "bg-fond-vide text-encre-douce ring-encre/10";
    return (
      <span className={`${pastille} ${ton}`}>
        {CANAUX[f.delivery_channel ?? ""] ?? f.delivery_channel} · {LIVRAISON[f.delivery_status] ?? f.delivery_status}
      </span>
    );
  }
  return f.status === "issued" ? <span className="text-texte-discret">Pas encore envoyée</span> : null;
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function TiroirFacture({
  id,
  modifier,
  recette,
  dupliquer,
  titre,
  aller,
  annoncer,
  onFermer,
  onSupprimee,
  retour,
}: {
  id: number | null;
  modifier: boolean;
  recette: string | null;
  dupliquer: string | null;
  titre: string | null;
  aller: Aller;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprimee: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const requete = useFacture(id);
  const titreId = useId();
  const formulaire = id === null || (modifier && requete.data?.status === "draft");
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      {formulaire ? (
        <FormulaireFacture
          fiche={id === null ? null : requete.data!}
          source={{ recette, dupliquer }}
          titreId={titreId}
          entete={<Fermer onFermer={onFermer} />}
          onEnregistree={(nouvelle, creee) => {
            annoncer(creee ? "Brouillon de facture enregistré." : "Brouillon enregistré.");
            aller({ piece: String(nouvelle) });
          }}
          onAnnuler={() => (id === null ? onFermer() : aller({ piece: String(id) }))}
        />
      ) : requete.data ? (
        <Fiche fiche={requete.data} titreId={titreId} aller={aller} annoncer={annoncer} onFermer={onFermer} onSupprimee={() => onSupprimee(requete.data!.id)} />
      ) : (
        <ChargementFiche titreId={titreId} titre={titre ?? "Facture"} erreur={requete.isError ? "Impossible de charger cette facture." : null} onFermer={onFermer} />
      )}
    </Tiroir>
  );
}

type Demande = "emettre" | "envoyer" | "note-de-credit" | "supprimer" | "retirer-mention" | null;

function Fiche({
  fiche,
  titreId,
  aller,
  annoncer,
  onFermer,
  onSupprimee,
}: {
  fiche: FicheFacture;
  titreId: string;
  aller: Aller;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprimee: () => void;
}) {
  const titre = useTitreFiche();
  const client = useQueryClient();
  const [demande, setDemande] = useState<Demande>(null);
  const [envoi, setEnvoi] = useState(false);
  const [refus, setRefus] = useState<string | null>(null);
  const alerte = useRef<HTMLDivElement>(null);
  const ouvreur = useRef<HTMLElement | null>(null);
  useEffect(() => {
    if (refus) alerte.current?.focus();
  }, [refus]);
  const a = fiche.actions;
  const brouillon = fiche.status === "draft";
  const note = fiche.kind === "credit_note";
  const dt = "text-xs text-texte-discret";

  const relire = () => client.invalidateQueries({ queryKey: ["administratif"] });
  const demander = (d: Demande) => (e: { currentTarget: HTMLElement }) => {
    ouvreur.current = e.currentTarget;
    setRefus(null);
    setDemande(d);
  };
  const annuler = () => {
    setDemande(null);
    requestAnimationFrame(() => ouvreur.current?.focus());
  };
  // Un geste d'argent : un seul à la fois ; le refus s'affiche et prend le focus.
  const faire = (geste: GesteFacture, message: string, corps?: Record<string, unknown>, suite?: (nouvelle: { id: number }) => void) => {
    if (envoi) return;
    setEnvoi(true);
    setRefus(null);
    gesteFacture(fiche.id, geste, corps).then(
      (r) => {
        setEnvoi(false);
        setDemande(null);
        annoncer(message);
        void relire().then(() => (suite ? suite(r) : titre.current?.focus()));
      },
      (e) => {
        setEnvoi(false);
        setDemande(null);
        setRefus(texteRefus(e, "Le geste n'a pas abouti. Réessaie."));
      },
    );
  };
  const supprimer = () => {
    if (envoi) return;
    setEnvoi(true);
    supprimerFacture(fiche.id).then(
      () => {
        annoncer("Brouillon supprimé.");
        onSupprimee();
      },
      (e) => {
        setEnvoi(false);
        setDemande(null);
        setRefus(texteRefus(e, "Le brouillon n'a pas pu être supprimé."));
      },
    );
  };

  const principal = `${bouton} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-50`;
  const secondaire = `${bouton} border border-encre/10 bg-white text-encre`;

  return (
    <article className="flex flex-col" data-testid="fiche-facture">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          {fiche.reference && <span className="font-mono">{fiche.reference}</span>}
          <Statut f={{ status: fiche.status, sent: !!fiche.sent_at }} />
          <span className="ml-auto">
            <Fermer onFermer={onFermer} />
          </span>
        </div>
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {fiche.label}
        </h2>
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(note ? -fiche.total_incl_vat_cents : fiche.total_incl_vat_cents)}</p>
        <div className="mt-3 flex flex-wrap gap-2">
          <a href={fiche.pdf_path} target="_blank" rel="noopener" className={secondaire}>
            Voir le PDF<span className="sr-only"> (nouvel onglet)</span>
          </a>
          {a.update && (
            <button type="button" onClick={() => aller({ piece: String(fiche.id), mode: "modifier" })} className={principal}>
              Modifier le brouillon
            </button>
          )}
          {a.duplicate && (
            <button type="button" onClick={() => aller({ piece: "nouvelle", dupliquer: String(fiche.id) })} className={secondaire}>
              Dupliquer
            </button>
          )}
        </div>
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {refus && (
          <div ref={alerte} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none" data-testid="refus">
            {refus}
          </div>
        )}

        {brouillon && fiche.issue_blockers.length > 0 && (
          <div className="rounded-xl border border-warning-200 bg-warning-50 p-4 text-sm text-warning-800" data-testid="bloquants">
            <p className="m-0 font-bold">Avant d'émettre</p>
            <ul className="mb-0 mt-1 list-disc pl-5">
              {fiche.issue_blockers.map((b) => (
                <li key={b}>{b}</li>
              ))}
            </ul>
            {fiche.contact && !fiche.acheteur?.adresse_complete && (
              <button type="button" onClick={() => aller({ piece: String(fiche.id), mode: "modifier" })} className={`mt-2 inline-flex min-h-11 items-center ${lien}`}>
                Compléter la fiche du client
              </button>
            )}
          </div>
        )}

        {brouillon && (
          <section aria-label="Émission" className="flex flex-col gap-2">
            {demande === "emettre" ? (
              <ConfirmationEnLigne
                texte={note ? "Émettre la note de crédit ? Elle reçoit son numéro et ne pourra plus être modifiée." : "Émettre la facture ? Elle reçoit son numéro et ne pourra plus être modifiée."}
                libelle={note ? "Émettre la note de crédit" : "Émettre la facture"}
                envoi={envoi}
                onConfirmer={() => faire("emettre", note ? "Note de crédit émise." : "Facture émise : son numéro est attribué, la recette est en compta.")}
                onAnnuler={annuler}
                testId="confirmer-emission"
              />
            ) : (
              <button type="button" disabled={!a.issue} onClick={demander("emettre")} className={`${principal} self-start disabled:opacity-50`}>
                {note ? "Émettre la note de crédit" : "Émettre la facture"}
              </button>
            )}
          </section>
        )}

        {!brouillon && a.credit_note && (
          <section aria-label="Note de crédit" className="flex flex-col gap-2">
            {fiche.creditable_cents !== null && <p className="m-0 text-sm text-encre-douce">Reste à créditer : {euros(fiche.creditable_cents)}</p>}
            {demande === "note-de-credit" ? (
              <ConfirmationEnLigne
                texte="Créer un brouillon de note de crédit pour cette facture ? Il reprend toutes ses lignes ; tu pourras les ajuster avant de l'émettre."
                libelle="Créer la note de crédit"
                envoi={envoi}
                onConfirmer={() => faire("note-de-credit", "Brouillon de note de crédit créé.", undefined, (n) => aller({ piece: String(n.id), mode: "modifier" }))}
                onAnnuler={annuler}
                testId="confirmer-note"
              />
            ) : (
              <button type="button" onClick={demander("note-de-credit")} className={`${secondaire} self-start`}>
                Créer une note de crédit
              </button>
            )}
          </section>
        )}

        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Facturé à</h3>
          {fiche.buyer.name ? (
            <p className="m-0 text-sm text-encre">
              <strong>{fiche.buyer.name}</strong>
              <br />
              {fiche.buyer.street}
              <br />
              {[fiche.buyer.postal_code, fiche.buyer.city].filter(Boolean).join(" ")}
              {fiche.buyer.vat_number && (
                <>
                  <br />
                  <span className="text-encre-douce">{fiche.buyer.vat_number}</span>
                </>
              )}
            </p>
          ) : (
            <p className="m-0 text-sm text-encre-douce">Choisis un client.</p>
          )}
          {!brouillon && <p className="m-0 mt-1 text-xs text-encre-douce">Coordonnées figées à l'émission.</p>}
        </section>

        <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-3 text-sm">
          <div>
            <dt className={dt}>Date de la facture</dt>
            <dd className="m-0 tabular-nums">{jour(fiche.issue_date) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Échéance</dt>
            <dd className="m-0 tabular-nums">{jour(fiche.due_date) ?? <Empty />}</dd>
          </div>
          {fiche.structure && (
            <div>
              <dt className={dt}>Émise par</dt>
              <dd className="m-0">{fiche.structure.name}</dd>
            </div>
          )}
          {fiche.pole && (
            <div>
              <dt className={dt}>Pôle</dt>
              <dd className="m-0">{fiche.pole.name}</dd>
            </div>
          )}
          {fiche.buyer_reference && (
            <div className="col-span-2">
              <dt className={dt}>Référence du client</dt>
              <dd className="m-0">{fiche.buyer_reference}</dd>
            </div>
          )}
          {fiche.structured_communication && (
            <div className="col-span-2">
              <dt className={dt}>Communication structurée</dt>
              <dd className="m-0 font-mono tabular-nums">{fiche.structured_communication}</dd>
            </div>
          )}
          {fiche.note && (
            <div className="col-span-2">
              <dt className={dt}>Note</dt>
              <dd className="m-0 whitespace-pre-line break-words">{fiche.note}</dd>
            </div>
          )}
        </dl>

        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Lignes</h3>
          <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0 text-sm">
            {fiche.lines.map((l) =>
              l.kind === "section" ? (
                <li key={l.id} className="bg-fond-vide px-3 py-2 font-bold text-encre">
                  {l.description}
                </li>
              ) : (
                <li key={l.id} className="flex flex-wrap justify-between gap-x-3 gap-y-1 px-3 py-2">
                  <span className="min-w-0 break-words">
                    {l.kind === "advance" && <span className={`${pastille} mr-2 bg-tuile-lavande text-prune ring-prune/20`}>Acompte</span>}
                    {l.description}
                    <span className="block text-xs text-encre-douce">
                      {l.kind === "advance" ? "" : `${l.quantity.replace(".", ",")} × ${euros(l.unit_price_cents)} · `}TVA {l.vat_rate} %
                    </span>
                  </span>
                  <strong className="flex-none tabular-nums">{euros(l.amount_excl_vat_cents)}</strong>
                </li>
              ),
            )}
          </ul>
          <dl className="m-0 mt-3 flex flex-col gap-1 border-t border-encre/7 pt-3 text-sm tabular-nums">
            <div className="flex justify-between">
              <dt className="text-encre-douce">Total HTVA</dt>
              <dd className="m-0">{euros(fiche.amount_excl_vat_cents)}</dd>
            </div>
            {fiche.vat_breakdown.map((g) => (
              <div key={g.rate} className="flex justify-between">
                <dt className="text-encre-douce">TVA {g.rate} %</dt>
                <dd className="m-0">{euros(g.vat_cents)}</dd>
              </div>
            ))}
            <div className="flex justify-between font-bold">
              <dt>Total TVAC</dt>
              <dd className="m-0">{euros(fiche.total_incl_vat_cents)}</dd>
            </div>
          </dl>
        </section>

        {(fiche.credited_invoice || fiche.credit_notes.length > 0 || fiche.revenue) && (
          <section className="flex flex-col gap-2 text-sm">
            {fiche.credited_invoice && (
              <p className="m-0">
                Annule la facture :{" "}
                <Link to={`/administration/invoices?piece=${fiche.credited_invoice.id}`} className={`inline-flex min-h-11 items-center ${lien}`}>
                  {fiche.credited_invoice.label}
                </Link>
              </p>
            )}
            {fiche.credit_notes.length > 0 && (
              <div data-testid="notes-de-credit">
                <h3 className="m-0 mb-1 text-sm font-black text-encre">Notes de crédit</h3>
                <ul className="m-0 flex list-none flex-col p-0">
                  {fiche.credit_notes.map((n) => (
                    <li key={n.id} className="flex flex-wrap items-center justify-between gap-2">
                      <Link to={`/administration/invoices?piece=${n.id}`} className={`inline-flex min-h-11 items-center ${lien}`}>
                        {n.label}
                      </Link>
                      <span className="tabular-nums text-encre-douce">{n.status === "draft" ? "Brouillon" : euros(-n.total_incl_vat_cents)}</span>
                    </li>
                  ))}
                </ul>
              </div>
            )}
            {fiche.revenue && (
              <p className="m-0">
                Recette :{" "}
                <Link to={`/administration/revenues?piece=${fiche.revenue.id}`} className={`inline-flex min-h-11 items-center ${lien}`}>
                  {fiche.revenue.name}
                </Link>
                {fiche.revenue.received && <span className={`${pastille} ml-2 bg-tuile-pousse text-ton-succes ring-ton-succes/20`}>Encaissée</span>}
              </p>
            )}
          </section>
        )}

        {!brouillon && (
          <Envoi
            fiche={fiche}
            demande={demande}
            envoi={envoi}
            demander={demander}
            annuler={annuler}
            faire={faire}
          />
        )}

        {a.destroy && (
          <section aria-label="Suppression">
            {demande === "supprimer" ? (
              <ConfirmationEnLigne
                texte="Supprimer ce brouillon ? Aucun numéro n'a été pris."
                libelle="Supprimer le brouillon"
                danger
                envoi={envoi}
                onConfirmer={supprimer}
                onAnnuler={annuler}
                testId="confirmer-suppression"
              />
            ) : (
              <button type="button" onClick={demander("supprimer")} className={`inline-flex min-h-11 items-center text-sm font-bold text-ton-erreur underline ${focus}`}>
                Supprimer le brouillon
              </button>
            )}
          </section>
        )}
      </div>
    </article>
  );
}

// ── L'envoi (Peppol ou courriel, « Marquer comme envoyée ») ─────────────────

function Envoi({
  fiche,
  demande,
  envoi,
  demander,
  annuler,
  faire,
}: {
  fiche: FicheFacture;
  demande: Demande;
  envoi: boolean;
  demander: (d: Demande) => (e: { currentTarget: HTMLElement }) => void;
  annuler: () => void;
  faire: (geste: GesteFacture, message: string, corps?: Record<string, unknown>) => void;
}) {
  const a = fiche.actions;
  const manuel = fiche.delivery_channel === "manual";
  const envoyee = !!fiche.sent_at;
  const courriel = fiche.buyer.email.trim();
  const [date, setDate] = useState(fiche.sent_at ? fiche.sent_at.slice(0, 10) : aujourdhuiLocal());
  const [formulaire, setFormulaire] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const principal = `${bouton} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-50`;
  const secondaire = `${bouton} border border-encre/10 bg-white text-encre`;
  const echec = fiche.deliveries?.map((d) => d.failure?.message).find(Boolean);
  const texteEnvoi = fiche.direct_email
    ? `Envoyer la facture par courriel à ${courriel} ?`
    : courriel
      ? `Envoyer la facture au client ? Par Peppol s'il y est inscrit, sinon par courriel à ${courriel}.`
      : "Envoyer la facture au client par Peppol ?";
  const ton = fiche.delivery_status === "delivered" ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : fiche.delivery_status === "failed" ? "bg-tuile-rose text-ton-erreur ring-alerte/30" : "bg-fond-vide text-encre-douce ring-encre/10";

  return (
    <section aria-labelledby="envoi-titre" className="flex flex-col gap-3 rounded-xl border border-encre/7 p-4 text-sm" data-testid="envoi">
      <div className="flex items-center justify-between gap-2">
        <h3 id="envoi-titre" className="m-0 text-sm font-black text-encre">
          Envoi au client
        </h3>
        {fiche.delivery_status && <span className={`${pastille} ${ton}`}>{LIVRAISON[fiche.delivery_status] ?? fiche.delivery_status}</span>}
      </div>

      {manuel && fiche.sent_at ? (
        <p className="m-0 text-encre" data-testid="envoyee-hors">
          Envoyée le {jour(fiche.sent_at.slice(0, 10))} en dehors de My Semisto.
          {fiche.sent_by && <span className="block text-xs text-encre-douce">Indiqué par {fiche.sent_by.name}.</span>}
        </p>
      ) : envoyee ? (
        <div className="text-encre">
          <p className="m-0">
            Envoyée le {jour(fiche.sent_at!.slice(0, 10))} par {CANAUX[fiche.delivery_channel ?? ""] ?? fiche.delivery_channel}
            {fiche.delivery_address ? ` à ${fiche.delivery_address}` : ""}.
          </p>
          {fiche.deliveries && fiche.deliveries.length > 1 && (
            <ul className="mb-0 mt-2 list-none p-0 text-xs text-encre-douce">
              {fiche.deliveries.map((d, i) => (
                <li key={i}>
                  {CANAUX[d.channel ?? ""] ?? d.channel} · {d.address} : {LIVRAISON[d.status ?? ""] ?? d.status}
                </li>
              ))}
            </ul>
          )}
          {echec && <p className="mb-0 mt-2 text-xs text-ton-erreur">{echec}</p>}
        </div>
      ) : (
        <p className="m-0 text-encre-douce">Pas encore envoyée.</p>
      )}

      {fiche.delivery_error && (
        <div className="rounded-lg bg-tuile-rose px-3 py-2 text-xs text-ton-erreur" data-testid="erreur-envoi">
          <p className="m-0 font-bold">Dernière erreur d'envoi</p>
          <p className="m-0 whitespace-pre-line">{fiche.delivery_error}</p>
        </div>
      )}

      {fiche.send_blockers.length > 0 && (
        <ul className="m-0 list-disc pl-5 text-xs text-warning-800" data-testid="bloquants-envoi">
          {fiche.send_blockers.map((b) => (
            <li key={b}>{b}</li>
          ))}
        </ul>
      )}

      {demande === "envoyer" ? (
        <ConfirmationEnLigne
          texte={texteEnvoi}
          libelle={envoyee && !manuel ? "Renvoyer" : "Envoyer"}
          envoi={envoi}
          onConfirmer={() => faire("envoyer", fiche.direct_email ? "Facture envoyée par courriel." : "Facture envoyée.")}
          onAnnuler={annuler}
          testId="confirmer-envoi"
        />
      ) : (
        <div className="flex flex-wrap items-center gap-2">
          <button type="button" aria-disabled={!a.deliver || undefined} onClick={a.deliver ? demander("envoyer") : undefined} className={principal}>
            {envoyee && !manuel ? "Renvoyer" : "Envoyer au client"}
          </button>
          {a.mark_sent && (
            <button ref={declencheur} type="button" aria-expanded={formulaire} onClick={() => setFormulaire((o) => !o)} className={secondaire}>
              {manuel ? "Changer la date" : "Marquer comme envoyée"}
            </button>
          )}
          {a.refresh_delivery && (
            <button type="button" onClick={() => faire("actualiser-envoi", "Suivi de livraison actualisé.")} className={`${secondaire} border-0 text-encre-douce`}>
              Actualiser le suivi
            </button>
          )}
        </div>
      )}

      {formulaire && a.mark_sent && (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            faire("marquer-envoyee", `Facture marquée comme envoyée le ${jour(date)}.`, { sent_on: date });
            setFormulaire(false);
          }}
          className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3"
          data-testid="marquer-envoyee"
        >
          <p className="m-0 text-xs text-encre-douce">Tu l'as envoyée au client par un autre moyen (ton courriel, en main propre) : note-le ici, rien ne part.</p>
          <label className="flex flex-col gap-1 text-xs font-bold text-texte-discret">
            Date d'envoi
            <input
              type="date"
              required
              value={date}
              min={fiche.issue_date ?? undefined}
              max={aujourdhuiLocal()}
              onChange={(e) => setDate(e.target.value)}
              className={`min-h-11 rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
            />
          </label>
          <div className="flex gap-2">
            <button type="submit" className={principal}>
              Marquer envoyée
            </button>
            <button type="button" onClick={() => setFormulaire(false)} className={secondaire}>
              Annuler
            </button>
          </div>
        </form>
      )}

      {a.unmark_sent &&
        (demande === "retirer-mention" ? (
          <ConfirmationEnLigne
            texte="Retirer la mention « envoyée » ? La facture redevient « pas encore envoyée »."
            libelle="Retirer la mention"
            envoi={envoi}
            onConfirmer={() => faire("demarquer-envoyee", "Mention « envoyée » retirée.")}
            onAnnuler={annuler}
            testId="confirmer-retrait"
          />
        ) : (
          <button type="button" onClick={demander("retirer-mention")} className={`inline-flex min-h-11 items-center self-start text-xs font-bold text-encre-douce underline ${focus}`}>
            Retirer la mention « envoyée »
          </button>
        ))}

      <Link to="/administration/invoice-templates" className={`inline-flex min-h-11 items-center self-start text-xs ${lien}`}>
        Le message des factures envoyées par courriel
      </Link>
    </section>
  );
}
