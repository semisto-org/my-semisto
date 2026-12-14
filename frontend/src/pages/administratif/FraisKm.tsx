import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, type Colonnes } from "../../api/administratif";
import {
  corriger,
  corrigerCellule,
  payer,
  refuser,
  supprimer,
  useFraisKm,
  useNoteKm,
  valider,
  type FicheNoteKm,
  type LigneNoteKm,
  type ListeFraisKm,
} from "../../api/administratifFraisKm";
import { ApiError } from "../../api/client";
import { lireMontant, versSaisie } from "../../lib/montantSaisi";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { CelluleEditable, type Editeur, type Valeur } from "./CelluleEditable";
import { Journal } from "./PiecesCommunes";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "./Tiroir";

// v2 (A12) : les Frais kilométriques d'Administratif (v1
// `administratio/mileage_claims`). Les onglets de statut comptés sur
// l'exercice, le tableau aux colonnes choisies par la personne et ses totaux
// sur tout le filtre, et la note dans le tiroir (`?piece=`, un lien qui se
// partage). Dans le tiroir : valider ou refuser (un admin du hub, pas sa
// propre note sauf hub à admin unique), marquer payée (un admin, note
// approuvée), corriger (un admin, ou l'auteur tant que la note est à valider).
// Les gardes sont celles du serveur : le tiroir n'offre que ce qu'il permet.

const lien = `font-bold text-[var(--color-pole-heroes)] underline ${focus}`;

const STATUTS: Record<string, string> = {
  submitted: "bg-tuile-ble/50 text-ton-attention",
  approved: "bg-tuile-lavande text-prune",
  paid: "bg-success-50 text-success-700",
  rejected: "bg-tuile-rose text-ton-erreur",
};
const LIBELLES_STATUT: Record<string, string> = { submitted: "À valider", approved: "Approuvée", paid: "Payée", rejected: "Refusée" };

const versDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
const jour = (iso: string | null) => (iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(versDate(iso)) : null);
const km = (n: number) => `${new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 1 }).format(n)} km`;
// Le tarif est stocké en cents : il s'affiche à deux décimales, sans en inventer.
const tarif = (cents: number) => `${euros(cents)} par km`;
const aujourdhui = () => new Date().toISOString().slice(0, 10);

function avec(params: URLSearchParams, changements: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  // Le geste d'un lien v1 (`geste=corriger`) ne vaut que pour la note qu'il ouvre : aucun autre lien ne le porte.
  p.delete("geste");
  for (const [cle, valeur] of Object.entries(changements)) {
    if (valeur === null || valeur === "") p.delete(cle);
    else p.set(cle, valeur);
  }
  const q = p.toString();
  return `/administratif/frais-km${q ? `?${q}` : ""}`;
}

const messageDe = (e: unknown, defaut: string) => {
  const corps = e instanceof ApiError ? (e.details.error as { code?: string; messages?: string[] } | undefined) : undefined;
  if (corps?.code === "fiscal_year_closed") return "Cet exercice est clôturé : la dépense de remboursement ne peut pas y être écrite.";
  if (corps?.code === "not_decidable") return "Tu ne peux pas décider de cette note.";
  if (corps?.code === "not_editable") return "Cette note ne se corrige plus pour toi.";
  return corps?.messages?.join(" ") || defaut;
};

export function FraisKm() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const client = useQueryClient();
  const lentille = useLentilleAdministratif();
  const requete = useFraisKm(params, lentille === true);
  const piece = Number(params.get("piece")) || null;
  const [annonce, setAnnonce] = useState("");
  // La cellule ouverte : période, trajet ou kilomètres, comme le tableau v1.
  const [edition, setEdition] = useState<{ id: number; champ: string } | null>(null);
  // Après une suppression, le focus va à la rangée voisine (sinon au titre).
  const retourApres = useRef<number | null | undefined>(undefined);
  const cellule: Cellules = {
    edition,
    ouvrir: (id, champ) => setEdition({ id, champ }),
    fermer: () => setEdition(null),
    enregistrer: async (n, champ, colonne, valeur) => {
      setAnnonce("");
      await corrigerCellule(n.id, champ, String(valeur));
      await Promise.all([
        client.invalidateQueries({ queryKey: ["administratif", "frais-km"] }),
        client.invalidateQueries({ queryKey: ["administratif", "note-km", n.id] }),
      ]);
      setAnnonce(`Modification enregistrée (${colonne.toLowerCase()}) pour ${n.reference}.`);
    },
  };

  const poserColonnes = (c: Colonnes) =>
    client.setQueriesData<ListeFraisKm>({ queryKey: ["administratif", "frais-km"] }, (d) => (d ? { ...d, colonnes: c } : d));

  return (
    <CadreAdministratif
      titre="Frais kilométriques"
      ecran="mileage_claims"
      lentille={lentille}
      requete={requete}
      sousTitre={(l) => [l.admin ? "Toutes les notes du hub" : "Tes notes", l.contexte.exercice ? `Exercice ${l.contexte.exercice}` : "Tous les exercices"].join(" · ")}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {requete.isPlaceholderData ? "Mise à jour de la liste…" : ""}
          </p>
          <p role="status" className="sr-only" data-testid="annonce">
            {annonce}
          </p>
          <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce">{l.avis}</p>
          <Onglets liste={l} />
          {l.lignes.length === 0 ? (
            <div className={`${carte} p-6`} data-testid="liste-vide">
              {l.aucune ? (
                <>
                  <h2 className="m-0 text-xl font-black text-encre">Aucune note de frais</h2>
                  <p className="mb-0 mt-2 text-encre-douce">Aucune note de frais kilométrique dans My Semisto : le remboursement suit le circuit habituel.</p>
                </>
              ) : (
                <p className="m-0 text-encre-douce">{l.filtres.status ? "Aucune note avec ce statut sur l'exercice." : "Aucune note sur l'exercice."}</p>
              )}
            </div>
          ) : (
            <>
              {l.tronque && (
                <p className="m-0 rounded-xl bg-tuile-ble/50 px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                  Les {l.plafond.toLocaleString("fr-BE")} notes les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Les totaux portent sur tout le filtre.
                </p>
              )}
              <Tableau<LigneNoteKm>
                legende="Notes de frais kilométriques"
                colonnes={l.colonnes}
                definitions={definitions(l, params, cellule)}
                lignes={l.lignes}
                cle={(n) => n.id}
                courante={piece}
                piedLibelle={`Total · ${l.total === 1 ? "1 note" : `${l.total.toLocaleString("fr-BE")} notes`}`}
                onColonnes={poserColonnes}
                onOuvrir={(n) => naviguer(avec(params, { piece: String(n.id) }))}
              />
            </>
          )}
          {piece !== null && (
            <TiroirNote
              id={piece}
              titre={l.lignes.find((n) => n.id === piece)?.reference ?? null}
              gesteInitial={params.get("geste")}
              onGesteUtilise={() => naviguer(avec(params, {}), { replace: true })}
              onFermer={() => naviguer(avec(params, { piece: null }), { replace: true })}
              onSupprimee={(id, reference) => {
                retourApres.current = voisine(l.lignes, id);
                client.setQueriesData<ListeFraisKm>({ queryKey: ["administratif", "frais-km"] }, (x) =>
                  x ? { ...x, lignes: x.lignes.filter((r) => r.id !== id) } : x,
                );
                client.removeQueries({ queryKey: ["administratif", "note-km", id] });
                void client.invalidateQueries({ queryKey: ["administratif", "frais-km"] });
                void client.invalidateQueries({ queryKey: ["administratif", "accueil"] });
                setAnnonce(`Note ${reference} supprimée.`);
                naviguer(avec(params, { piece: null }), { replace: true });
              }}
              retour={() => {
                const cible = retourApres.current;
                if (cible === undefined) return null;
                retourApres.current = undefined;
                return lienDeRangee(cible);
              }}
            />
          )}
        </div>
      )}
    </CadreAdministratif>
  );
}

// La rangée voisine (la suivante, sinon la précédente) d'une note qui quitte la liste.
function voisine(lignes: LigneNoteKm[], id: number): number | null {
  const i = lignes.findIndex((r) => r.id === id);
  if (i < 0) return null;
  return (lignes[i + 1] ?? lignes[i - 1])?.id ?? null;
}

// Le lien d'ouverture d'une rangée, sinon le titre de l'écran.
function lienDeRangee(id: number | null): HTMLElement | null {
  const lien = id === null ? null : document.querySelector<HTMLElement>(`tr[data-cle="${id}"] [data-ouvre-tiroir]`);
  return lien ?? document.querySelector<HTMLElement>("main h1");
}

function Onglets({ liste }: { liste: ListeFraisKm }) {
  const [params] = useSearchParams();
  return (
    <nav aria-label="Statut des notes" className="-mx-1 overflow-x-auto px-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {liste.onglets.map((o) => {
          const courant = (o.cle ?? null) === (liste.filtres.status ?? null);
          return (
            <li key={o.cle ?? "toutes"} className="flex-none">
              <Link
                to={avec(params, { status: o.cle, piece: null })}
                aria-current={courant ? "page" : undefined}
                className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  courant ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-loam-900/5"
                }`}
              >
                {o.libelle} <span className={`text-xs tabular-nums ${courant ? "text-white/80" : "text-texte-discret"}`}>{o.nombre}</span>
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

function Statut({ cle, libelle }: { cle: string; libelle?: string }) {
  return <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${STATUTS[cle] ?? STATUTS.submitted}`}>{libelle ?? LIBELLES_STATUT[cle] ?? cle}</span>;
}

type Cellules = {
  edition: { id: number; champ: string } | null;
  ouvrir: (id: number, champ: string) => void;
  fermer: () => void;
  enregistrer: (n: LigneNoteKm, champ: string, colonne: string, valeur: Valeur) => Promise<unknown>;
};

const FIGEE = "Note déjà décidée : seul un admin la corrige";
const KM_LIES = "Cette note est liée à une dépense : ses kilomètres et son tarif ne se modifient plus.";

function definitions(liste: ListeFraisKm, params: URLSearchParams, cellule: Cellules): Record<string, DefinitionColonne<LigneNoteKm>> {
  // Une cellule se corrige sur place quand le serveur le permet à la personne
  // (`edit_fields`) ; sinon elle s'affiche, et la fiche dit pourquoi.
  // La cellule figée dit pourquoi au survol (comme la v1) : note décidée, ou kilomètres d'une note liée à sa dépense.
  const editable = (champ: string, affichage: (n: LigneNoteKm) => ReactNode, valeur: (n: LigneNoteKm) => string, editeur: Editeur, figee?: (n: LigneNoteKm) => string) => (n: LigneNoteKm) => {
    if (!n.edit_fields.includes(champ)) return figee ? <span title={figee(n)}>{affichage(n)}</span> : affichage(n);
    const colonne = liste.colonnes.libelles[champ] ?? champ;
    return (
      <CelluleEditable
        colonne={colonne}
        affichage={affichage(n)}
        valeur={valeur(n)}
        editeur={editeur}
        ouvert={cellule.edition?.id === n.id && cellule.edition.champ === champ}
        onOuvrir={() => cellule.ouvrir(n.id, champ)}
        onFermer={cellule.fermer}
        onEnregistrer={(v) => cellule.enregistrer(n, champ, colonne, v)}
      />
    );
  };
  return {
    reference: {
      rendu: (n) => (
        <Link
          to={avec(params, { piece: String(n.id) })}
          data-ouvre-tiroir=""
          className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-loam-300 underline-offset-2 hover:decoration-[var(--color-pole-heroes)] ${focus}`}
        >
          {n.reference}
        </Link>
      ),
    },
    requester: { rendu: (n) => n.requester },
    period: { rendu: editable("period", (n) => n.period, (n) => n.period ?? "", { type: "texte" }, () => FIGEE) },
    journey: {
      rendu: editable("journey", (n) => n.journey && <span title={n.journey}>{n.journey.replace(/\s*\n\s*/g, " · ")}</span>, (n) => n.journey ?? "", { type: "texte" }),
    },
    kilometers: {
      droite: true,
      rendu: editable("kilometers", (n) => km(n.kilometers), (n) => String(n.kilometers).replace(".", ","), { type: "montant" }, (n) => (n.edit_fields.includes("period") ? KM_LIES : FIGEE)),
      total: km(liste.totaux.kilometers),
    },
    rate: { droite: true, rendu: (n) => tarif(n.rate_cents) },
    amount: { droite: true, rendu: (n) => <span className="font-bold text-encre">{euros(n.amount_cents)}</span>, total: euros(liste.totaux.amount) },
    status: { rendu: (n) => <Statut cle={n.status.cle} libelle={n.status.libelle} /> },
    expense: { rendu: (n) => n.expense?.name ?? null },
    created: { rendu: (n) => jour(n.created) },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function TiroirNote({
  id,
  titre,
  gesteInitial,
  onGesteUtilise,
  onFermer,
  onSupprimee,
  retour,
}: {
  id: number;
  titre: string | null;
  gesteInitial: string | null;
  onGesteUtilise: () => void;
  onFermer: () => void;
  onSupprimee: (id: number, reference: string) => void;
  retour: () => HTMLElement | null;
}) {
  const requete = useNoteKm(id);
  const titreId = useId();
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      {requete.data ? (
        <Fiche note={requete.data} titreId={titreId} gesteInitial={gesteInitial} onGesteUtilise={onGesteUtilise} onFermer={onFermer} onSupprimee={onSupprimee} />
      ) : (
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">
            <Fermer onFermer={onFermer} />
          </div>
          <h2 id={titreId} className="m-0 text-lg font-black text-encre">
            {titre ?? "Note de frais"}
          </h2>
          {requete.isError ? (
            <p role="alert" className="m-0">
              Impossible de charger cette note.
            </p>
          ) : (
            <p role="status" className="m-0 text-texte-discret">
              Chargement…
            </p>
          )}
        </div>
      )}
    </Tiroir>
  );
}

function Fermer({ onFermer }: { onFermer: () => void }) {
  return (
    <button type="button" onClick={onFermer} className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-loam-900/5 ${focus}`}>
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
}

type Geste = null | "refuser" | "payer" | "corriger" | "supprimer";

function Fiche({
  note,
  titreId,
  gesteInitial,
  onGesteUtilise,
  onFermer,
  onSupprimee,
}: {
  note: FicheNoteKm;
  titreId: string;
  gesteInitial: string | null;
  onGesteUtilise: () => void;
  onFermer: () => void;
  onSupprimee: (id: number, reference: string) => void;
}) {
  const client = useQueryClient();
  // `?geste=corriger` ou `?geste=payer` (les anciennes pages « Modifier » et « Marquer payée ») ouvre le formulaire du
  // geste, mais seulement si la personne peut le faire : sinon le tiroir s'ouvre sur la note, comme un lien partagé.
  const [geste, setGeste] = useState<Geste>(() =>
    gesteInitial === "corriger" && note.can.edit ? "corriger" : gesteInitial === "payer" && note.can.pay ? "payer" : null,
  );
  // Le geste du lien est pris à l'ouverture : il quitte l'adresse (remplacée, sans nouvelle entrée d'historique),
  // pour que recharger la page ne rouvre pas le formulaire.
  useEffect(() => {
    if (gesteInitial) onGesteUtilise();
    // Une seule fois, à l'ouverture de la fiche.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [annonce, setAnnonce] = useState("");
  const dt = "text-xs text-texte-discret";
  const titre = useRef<HTMLHeadingElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  // Les boutons des gestes, pour y rendre le focus quand leur formulaire se ferme.
  const boutons = useRef<Partial<Record<Exclude<Geste, null> | "approuver", HTMLButtonElement | null>>>({});
  // Le geste dont le formulaire vient de se fermer : après le rendu, le focus
  // va à son bouton s'il est encore là (Annuler, refus), sinon au titre (le
  // geste a abouti et la note a changé). Jamais laissé sur la page.
  const [retour, setRetour] = useState<Exclude<Geste, null> | "approuver" | null>(null);
  useEffect(() => {
    if (geste !== null || retour === null) return;
    const b = boutons.current[retour];
    (b?.isConnected ? b : titre.current)?.focus();
    setRetour(null);
  }, [geste, retour, note]);
  // Chaque refus met le focus sur l'alerte, après le rendu qui la montre.
  const [nbRefus, setNbRefus] = useState(0);
  useEffect(() => {
    if (nbRefus) alerte.current?.focus();
  }, [nbRefus]);
  const refermer = (g: Exclude<Geste, null>) => {
    setGeste(null);
    setRetour(g);
  };
  // Un refus efface l'annonce d'un geste précédent.
  const echec = (message: string) => {
    setAnnonce("");
    setErreur(message);
    setNbRefus((n) => n + 1);
  };
  const basculer = (g: Exclude<Geste, null>) => (geste === g ? refermer(g) : (setErreur(null), setGeste(g)));

  // Après un geste : la note et la liste se relisent, le formulaire se ferme.
  const agir = async (cle: Exclude<Geste, null> | "approuver", action: () => Promise<unknown>, reussite: string, defaut: string) => {
    if (envoi) return false;
    setEnvoi(true);
    setErreur(null);
    try {
      await action();
      await Promise.all([
        client.invalidateQueries({ queryKey: ["administratif", "note-km", note.id] }),
        client.invalidateQueries({ queryKey: ["administratif", "frais-km"] }),
        client.invalidateQueries({ queryKey: ["administratif", "accueil"] }),
        client.invalidateQueries({ queryKey: ["administratif", "depenses"] }),
      ]);
      setGeste(null);
      setRetour(cle);
      setAnnonce(reussite);
      return true;
    } catch (e) {
      echec(messageDe(e, defaut));
      return false;
    } finally {
      setEnvoi(false);
    }
  };

  return (
    <article className="flex flex-col" data-testid="fiche-note-km">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          <Statut cle={note.status} />
          <span>{note.requester_display_name}</span>
          <span className="ml-auto">
            <Fermer onFermer={onFermer} />
          </span>
        </div>
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {note.reference}
        </h2>
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(note.amount_cents)}</p>
        <p className="m-0 mt-0.5 text-xs tabular-nums text-encre-douce">
          {km(note.kilometers)} × {tarif(note.rate_cents)}
        </p>
        <div className="mt-3 flex flex-wrap gap-2">
          {note.can.decide && (
            <>
              <button
                ref={(b) => {
                  boutons.current.approuver = b;
                }}
                type="button"
                aria-disabled={envoi || undefined}
                onClick={() => void agir("approuver", () => valider(note.id), "Note approuvée.", "La note n'a pas pu être approuvée. Réessaie.")}
                className={`${bouton} bg-[var(--color-pole-heroes)] text-white aria-disabled:opacity-60`}
              >
                Approuver
              </button>
              <button
                ref={(b) => {
                  boutons.current.refuser = b;
                }}
                type="button"
                aria-expanded={geste === "refuser"}
                onClick={() => basculer("refuser")}
                className={`${bouton} border border-encre/10 bg-white text-encre`}>
                Refuser
              </button>
            </>
          )}
          {note.can.pay && (
            <button
              ref={(b) => {
                boutons.current.payer = b;
              }}
              type="button"
              aria-expanded={geste === "payer"}
              onClick={() => basculer("payer")}
              className={`${bouton} bg-[var(--color-pole-heroes)] text-white`}>
              Marquer payée
            </button>
          )}
          {note.can.edit && (
            <button
              ref={(b) => {
                boutons.current.corriger = b;
              }}
              type="button"
              aria-expanded={geste === "corriger"}
              onClick={() => basculer("corriger")}
              className={`${bouton} border border-encre/10 bg-white text-encre`}>
              Corriger
            </button>
          )}
          {note.can.delete && (
            <button
              ref={(b) => {
                boutons.current.supprimer = b;
              }}
              type="button"
              aria-expanded={geste === "supprimer"}
              onClick={() => basculer("supprimer")}
              className={`${bouton} border border-danger-200 bg-white text-ton-erreur`}
            >
              Supprimer
            </button>
          )}
        </div>
        <p role="status" className="m-0 mt-2 text-sm text-success-700 empty:hidden">
          {annonce}
        </p>
        {erreur && (
          <p id={`${titreId}-erreur`} ref={alerte} role="alert" tabIndex={-1} className="m-0 mt-2 text-sm font-bold text-ton-erreur focus:outline-none">
            {erreur}
          </p>
        )}
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {geste === "refuser" && (
          <FormRefus envoi={envoi} onAnnuler={() => refermer("refuser")} onEnvoyer={(motif) => agir("refuser", () => refuser(note.id, motif), "Note refusée.", "La note n'a pas pu être refusée. Réessaie.")} />
        )}
        {geste === "payer" && (
          <FormPaiement
            note={note}
            envoi={envoi}
            erreurId={erreur ? `${titreId}-erreur` : null}
            onAnnuler={() => refermer("payer")}
            onEnvoyer={(date) => agir("payer", () => payer(note.id, date), "Note payée : la dépense de remboursement est enregistrée.", "Le paiement n'a pas pu être enregistré. Réessaie.")}
          />
        )}
        {geste === "supprimer" && (
          <FormSuppression
            note={note}
            envoi={envoi}
            onAnnuler={() => refermer("supprimer")}
            onEnvoyer={async (motif) => {
              if (envoi) return;
              setEnvoi(true);
              setErreur(null);
              try {
                await supprimer(note.id, motif);
                onSupprimee(note.id, note.reference);
              } catch (e) {
                echec(messageDe(e, "La note n'a pas pu être supprimée. Réessaie."));
                setEnvoi(false);
              }
            }}
          />
        )}
        {geste === "corriger" && (
          <FormCorrection
            note={note}
            envoi={envoi}
            onAnnuler={() => refermer("corriger")}
            onEnvoyer={(champs) => agir("corriger", () => corriger(note.id, champs), "Note corrigée.", "La correction n'a pas pu être enregistrée. Réessaie.")}
          />
        )}

        <dl className="m-0 grid gap-3 text-sm sm:grid-cols-2">
          <div>
            <dt className={dt}>Période</dt>
            <dd className="m-0 text-encre">{note.period}</dd>
          </div>
          <div>
            <dt className={dt}>Tarif</dt>
            <dd className="m-0 tabular-nums text-encre">{tarif(note.rate_cents)}</dd>
          </div>
          {note.journey && (
            <div className="sm:col-span-2">
              <dt className={dt}>Trajet / motif</dt>
              <dd className="m-0 whitespace-pre-line text-encre">{note.journey}</dd>
            </div>
          )}
          {note.decided_at && (
            <div className="sm:col-span-2">
              <dt className={dt}>Décision</dt>
              <dd className="m-0 text-encre">
                {note.decided_by_name ? `Par ${note.decided_by_name}, le ${jour(note.decided_at)}` : `Automatiquement, le ${jour(note.decided_at)}`}
                {note.decision_reason && <span className="block text-texte-discret">« {note.decision_reason} »</span>}
              </dd>
            </div>
          )}
          {note.paid_on && (
            <div>
              <dt className={dt}>Payée le</dt>
              <dd className="m-0 text-encre">{jour(note.paid_on)}</dd>
            </div>
          )}
          {note.expense && (
            <div className="sm:col-span-2">
              <dt className={dt}>Pièce comptable</dt>
              <dd className="m-0">
                <Link to={`/administratif/depenses?piece=${note.expense.id}`} className={`inline-flex min-h-11 items-center ${lien}`}>
                  {note.expense.name}
                </Link>{" "}
                · <span className="tabular-nums">{euros(note.expense.total_incl_vat_cents)}</span>
              </dd>
            </div>
          )}
        </dl>
        {note.amount_locked && <p className="m-0 text-sm text-encre-douce">Cette note est liée à une dépense : ses kilomètres et son tarif ne se modifient plus.</p>}
        <Journal journal={note.journal} />
      </div>
    </article>
  );
}

const champ = `min-h-11 w-full rounded-xl border border-encre/10 bg-white px-3 text-[15px] text-encre ${focus}`;
const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";

function Boutons({ envoi, libelle, onAnnuler }: { envoi: boolean; libelle: string; onAnnuler: () => void }) {
  return (
    <div className="flex flex-wrap gap-2">
      <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
        {envoi ? "Enregistrement…" : libelle}
      </button>
      <button type="button" onClick={onAnnuler} className={`${bouton} border border-encre/10 bg-white text-encre`}>
        Annuler
      </button>
    </div>
  );
}

function Formulaire({ titre, onSubmit, children }: { titre: string; onSubmit: (e: FormEvent) => void; children: ReactNode }) {
  const ref = useRef<HTMLFormElement>(null);
  // Le formulaire ouvert reçoit le focus sur son premier champ, sinon sur
  // son bouton d'envoi (une simple confirmation).
  useEffect(() => ref.current?.querySelector<HTMLElement>("input, textarea, button[type=submit]")?.focus(), []);
  return (
    <form ref={ref} onSubmit={onSubmit} aria-label={titre} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-fond-vide/60 p-4" noValidate>
      <h3 className="m-0 text-sm font-black text-encre">{titre}</h3>
      {children}
    </form>
  );
}

function FormRefus({ envoi, onAnnuler, onEnvoyer }: { envoi: boolean; onAnnuler: () => void; onEnvoyer: (motif: string) => Promise<boolean> }) {
  const [motif, setMotif] = useState("");
  return (
    <Formulaire
      titre="Refuser la note"
      onSubmit={(e) => {
        e.preventDefault();
        void onEnvoyer(motif.trim());
      }}
    >
      <label className={etiquette}>
        Motif du refus (optionnel)
        <textarea value={motif} onChange={(e) => setMotif(e.target.value)} rows={2} className={`${champ} py-2`} />
      </label>
      <Boutons envoi={envoi} libelle="Refuser la note" onAnnuler={onAnnuler} />
    </Formulaire>
  );
}

function FormPaiement({
  note,
  envoi,
  erreurId,
  onAnnuler,
  onEnvoyer,
}: {
  note: FicheNoteKm;
  envoi: boolean;
  // Le paiement refusé (exercice clôturé, date invalide) : la date est en cause.
  erreurId: string | null;
  onAnnuler: () => void;
  onEnvoyer: (date: string) => Promise<boolean>;
}) {
  const [date, setDate] = useState(aujourdhui);
  return (
    <Formulaire
      titre="Marquer la note payée"
      onSubmit={(e) => {
        e.preventDefault();
        void onEnvoyer(date);
      }}
    >
      <p className="m-0 text-sm text-encre-douce">
        {note.expense ? "La dépense de remboursement déjà prête passe à « payée »" : `Une dépense de remboursement de ${euros(note.amount_cents)} est créée`}, rapprochable du virement bancaire.
      </p>
      <label className={etiquette}>
        Date du paiement
        <input
          type="date"
          required
          value={date}
          onChange={(e) => setDate(e.target.value)}
          aria-invalid={erreurId ? true : undefined}
          aria-describedby={erreurId ?? undefined}
          className={champ}
        />
      </label>
      <Boutons envoi={envoi} libelle="Confirmer le paiement" onAnnuler={onAnnuler} />
    </Formulaire>
  );
}

// La suppression, comme la v1 (`_fiche.html.erb`) : l'auteur retire sa note
// tant qu'elle est à valider, sur simple confirmation ; une fois décidée, un
// admin la supprime avec un motif exigé, gardé au journal des pièces.
function FormSuppression({
  note,
  envoi,
  onAnnuler,
  onEnvoyer,
}: {
  note: FicheNoteKm;
  envoi: boolean;
  onAnnuler: () => void;
  onEnvoyer: (motif: string) => Promise<void>;
}) {
  const id = useId();
  const motifExige = note.status !== "submitted";
  const [motif, setMotif] = useState("");
  const [manque, setManque] = useState(false);
  const champMotif = useRef<HTMLTextAreaElement>(null);
  return (
    <Formulaire
      titre={motifExige ? "Supprimer la note" : "Retirer la note"}
      onSubmit={(e) => {
        e.preventDefault();
        if (motifExige && !motif.trim()) {
          setManque(true);
          champMotif.current?.focus();
          return;
        }
        void onEnvoyer(motifExige ? motif.trim() : "");
      }}
    >
      {motifExige ? (
        <>
          <p className="m-0 text-sm text-encre-douce">La note quitte la liste mais reste au journal des pièces, entière, avec le motif donné ici.</p>
          <label className={etiquette}>
            Motif de la suppression
            <textarea
              ref={champMotif}
              value={motif}
              onChange={(e) => setMotif(e.target.value)}
              rows={2}
              required
              aria-invalid={manque || undefined}
              aria-describedby={manque ? `${id}-motif` : undefined}
              className={`${champ} py-2`}
            />
            {manque && (
              <span id={`${id}-motif`} className="font-normal text-ton-erreur">
                Indique le motif de la suppression : le journal des pièces le garde avec la note.
              </span>
            )}
          </label>
        </>
      ) : (
        <p className="m-0 text-sm text-encre-douce">Retirer cette note de frais ? Elle n'a pas encore été validée.</p>
      )}
      <Boutons envoi={envoi} libelle={motifExige ? "Supprimer définitivement" : "Retirer la note"} onAnnuler={onAnnuler} />
    </Formulaire>
  );
}

// La correction : la période et le trajet, et tant qu'aucune dépense n'est
// liée, les kilomètres et le tarif. Les nombres se lisent comme au serveur
// (une décimale pour les km, deux pour le tarif) : une saisie qui ne se lit
// pas est signalée avant l'envoi, et le serveur la refuserait de toute façon.
function FormCorrection({
  note,
  envoi,
  onAnnuler,
  onEnvoyer,
}: {
  note: FicheNoteKm;
  envoi: boolean;
  onAnnuler: () => void;
  onEnvoyer: (champs: { period?: string; journey?: string; kilometers?: string; rate_euros?: string }) => Promise<boolean>;
}) {
  const id = useId();
  const initial = {
    period: note.period,
    journey: note.journey ?? "",
    kilometers: String(note.kilometers).replace(".", ","),
    rate: versSaisie(note.rate_cents),
  };
  const [v, setV] = useState(initial);
  const [erreurs, setErreurs] = useState<{ period?: string; kilometers?: string; rate?: string }>({});
  const refs = { period: useRef<HTMLInputElement>(null), kilometers: useRef<HTMLInputElement>(null), rate: useRef<HTMLInputElement>(null) };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    const e2: typeof erreurs = {};
    if (!v.period.trim()) e2.period = "Indique la période, par exemple 01-03/2026.";
    if (!note.amount_locked) {
      const k = lireMontant(v.kilometers);
      if (k === null || k <= 0 || k % 10 !== 0) e2.kilometers = "Indique un nombre de kilomètres, une décimale au plus, par exemple 95,5.";
      const t = lireMontant(v.rate);
      if (t === null || t <= 0) e2.rate = "Indique un tarif en euros, deux décimales au plus, par exemple 0,42.";
    }
    setErreurs(e2);
    const premiere = (["period", "kilometers", "rate"] as const).find((c) => e2[c]);
    if (premiere) return refs[premiere].current?.focus();
    // Seuls les champs changés partent.
    const champs: { period?: string; journey?: string; kilometers?: string; rate_euros?: string } = {};
    if (v.period.trim() !== initial.period) champs.period = v.period.trim();
    if (v.journey !== initial.journey) champs.journey = v.journey;
    if (!note.amount_locked && v.kilometers !== initial.kilometers) champs.kilometers = v.kilometers;
    if (!note.amount_locked && v.rate !== initial.rate) champs.rate_euros = v.rate;
    if (Object.keys(champs).length === 0) return onAnnuler();
    void onEnvoyer(champs);
  };

  const aide = (cle: "period" | "kilometers" | "rate") =>
    erreurs[cle] ? (
      <span id={`${id}-${cle}-erreur`} className="font-normal text-ton-erreur">
        {erreurs[cle]}
      </span>
    ) : null;
  const decrit = (cle: "period" | "kilometers" | "rate") => (erreurs[cle] ? `${id}-${cle}-erreur` : undefined);

  return (
    <Formulaire titre="Corriger la note" onSubmit={envoyer}>
      <label className={etiquette}>
        Période
        <input ref={refs.period} value={v.period} onChange={(e) => setV({ ...v, period: e.target.value })} aria-invalid={!!erreurs.period} aria-describedby={decrit("period")} className={champ} />
        {aide("period")}
      </label>
      <label className={etiquette}>
        Trajet / motif
        <textarea value={v.journey} onChange={(e) => setV({ ...v, journey: e.target.value })} rows={3} className={`${champ} py-2`} />
      </label>
      {note.amount_locked ? (
        <p className="m-0 text-sm text-encre-douce">Liée à une dépense : les kilomètres et le tarif ne se modifient plus.</p>
      ) : (
        <div className="grid gap-3 sm:grid-cols-2">
          <label className={etiquette}>
            Kilomètres
            <input
              ref={refs.kilometers}
              inputMode="decimal"
              autoComplete="off"
              value={v.kilometers}
              onChange={(e) => setV({ ...v, kilometers: e.target.value })}
              aria-invalid={!!erreurs.kilometers}
              aria-describedby={decrit("kilometers")}
              className={champ}
            />
            {aide("kilometers")}
          </label>
          <label className={etiquette}>
            Tarif par km (€)
            <input
              ref={refs.rate}
              inputMode="decimal"
              autoComplete="off"
              value={v.rate}
              onChange={(e) => setV({ ...v, rate: e.target.value })}
              aria-invalid={!!erreurs.rate}
              aria-describedby={decrit("rate")}
              className={champ}
            />
            {aide("rate")}
          </label>
        </div>
      )}
      <p className="m-0 text-xs text-texte-discret">Le montant se recalcule tout seul : kilomètres × tarif.</p>
      <Boutons envoi={envoi} libelle="Enregistrer" onAnnuler={onAnnuler} />
    </Formulaire>
  );
}
