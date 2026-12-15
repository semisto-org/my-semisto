import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, messageRefus, refusDe, type Option } from "../../api/administratif";
import {
  ajouterAdresse,
  ajouterMembre,
  changerType,
  creerCompte,
  enregistrerChampMembre,
  enregistrerRegistre,
  envoyerRappel,
  marquerPayee,
  rendrePrincipale,
  renvoyerLien,
  retirerAdresse,
  useMembre,
  useMembres,
  type FicheMembre,
  type LigneMembre,
  type ListeMembres,
} from "../../api/administratifMembres";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { champ, etiquette, secondaire } from "./FormulaireDepense";
import { DemandesEffectif, EnvoisGroupes } from "./MembresMasse";
import {
  ChargementFiche,
  Fermer,
  LibelleOuvrant,
  OuvrirDetail,
  avec as avecBase,
  editables,
  jour,
  useTableauPieces,
  type Ecran,
} from "./PiecesCommunes";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "../../ui/Tiroir";

// v2 (A16) : les Membres de l'ASBL (v1 `administratio/members`). Tous les
// membres du hub, filtrés par type et par cotisation comme en v1, le tableau
// aux colonnes choisies par la personne et les cotisations à régler en pied ;
// la date d'adhésion et le domicile se corrigent sur place. La fiche s'ouvre
// dans le tiroir (`?piece=`) : changer le type à une date (une ligne de plus
// au journal, l'histoire ne se réécrit pas : c'est le registre légal de
// l'ASBL), marquer la cotisation payée, envoyer un rappel à CE membre, tenir
// le registre (domicile, sortie datée), créer le compte et gérer ses adresses.
// Au-dessus du tableau (A17, `MembresMasse`) : les demandes « devenir
// effectif » et les envois groupés ; la promotion de contacts et le barème
// ont leur page (`Promouvoir`, `Bareme`).

const ECRAN: Ecran = {
  base: "/administratif/membres",
  singulier: "membre",
  pluriel: "membres",
  Nom: "Membre",
  recherche: "",
  vide: "Ajoute un membre ou promeus des contacts existants pour démarrer le registre.",
  masculin: true,
};
// Le geste d'un lien v1 (`geste=type`) ne vaut que pour la fiche qu'il ouvre : aucun autre lien ne le porte.
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(ECRAN.base, params, { geste: null, ...changements });

const TONS_COTISATION: Record<string, string> = {
  current: "bg-tuile-pousse text-ton-succes",
  offered: "bg-tuile-lavande text-prune",
  pending: "bg-tuile-ble text-ton-attention",
  overdue: "bg-tuile-rose text-ton-erreur",
  none: "bg-encre/7 text-encre-douce",
};
const TONS_TYPE: Record<string, string> = { effectif: "bg-tuile-pousse text-ton-succes" };
const tonType = (cle: string) => TONS_TYPE[cle] ?? "bg-encre/7 text-encre-douce";
const tonCotisation = (cle: string) => TONS_COTISATION[cle] ?? "bg-encre/7 text-encre-douce";

const ADRESSE_FICHE = "ce domicile tient sur plusieurs lignes, corrige-le dans la fiche";

const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};
const membres = (n: number) => (n === 0 ? "aucun membre" : n === 1 ? "1 membre" : `${n.toLocaleString("fr-BE")} membres`);

function Pastille({ ton, children }: { ton: string; children: ReactNode }) {
  return <span className={`inline-block self-start whitespace-nowrap rounded-full px-2 py-0.5 text-xs font-bold ${ton}`}>{children}</span>;
}

export function Membres() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const requete = useMembres(params, lentille === true);
  const nouveau = params.get("piece") === "nouveau";
  const piece = nouveau ? null : Number(params.get("piece")) || null;
  const t = useTableauPieces<LigneMembre>({
    ecran: ECRAN,
    liste: requete.data,
    cle: "membres",
    cleFiche: "membre",
    enregistrerChamp: enregistrerChampMembre,
    nom: (l) => l.member,
  });
  // « Voir tous les membres » disparaît avec la liste vide qu'il remplace : le
  // focus va au filtre « Tous », une fois la navigation posée, jamais au BODY.
  const filtres = useRef<HTMLDivElement>(null);
  const reinitialise = useRef(false);
  const recherche = params.toString();
  useEffect(() => {
    if (!reinitialise.current) return;
    reinitialise.current = false;
    filtres.current?.querySelector<HTMLElement>("nav a")?.focus();
  }, [recherche]);

  return (
    <CadreAdministratif
      titre="Membres"
      ecran="members"
      nonFiltre="exercice"
      lentille={lentille}
      requete={requete}
      sousTitre={(l) => `Adhérents et effectifs de l'ASBL · ${membres(l.total)}`}
      actions={(l) => (
        <>
          <Lien url={l.liens.bareme} className={secondaire}>
            Barème des cotisations
          </Lien>
          {l.admin && (
            <Lien url={l.liens.promouvoir} className={secondaire}>
              Promouvoir des contacts
            </Lien>
          )}
          <Link to={avec(params, { piece: "nouveau" })} className={`${bouton.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouveau membre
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
          <DemandesEffectif liste={l} />
          <EnvoisGroupes liste={l} />
          <div ref={filtres}>
            <Filtres liste={l} />
          </div>
          {l.lignes.length === 0 ? (
            <div className={`${carte} p-6`} data-testid="liste-vide">
              {l.aucun ? (
                <>
                  <h2 className="m-0 text-xl font-black text-encre">Aucun membre pour l'instant</h2>
                  <p className="mb-0 mt-2 text-encre-douce">{ECRAN.vide}</p>
                </>
              ) : (
                <p className="m-0 text-encre-douce">
                  Aucun membre ne correspond à ces filtres.{" "}
                  <Link
                    to={avec(params, { membership_type: null, fee_status: null, piece: null })}
                    onClick={() => (reinitialise.current = true)}
                    className={`inline-flex min-h-11 items-center font-bold text-[var(--color-pole-heroes)] underline ${focus}`}
                  >
                    Voir tous les membres
                  </Link>
                </p>
              )}
            </div>
          ) : (
            <Tableau<LigneMembre>
              legende="Membres"
              colonnes={l.colonnes}
              definitions={definitions(l, params, t.cellule)}
              lignes={l.lignes}
              cle={(d) => d.id}
              courante={piece}
              piedLibelle={`Total · ${membres(l.total)}`}
              onColonnes={t.poserColonnes}
              onOuvrir={(d) => naviguer(avec(params, { piece: String(d.id) }))}
              ouvrir={(d) => <OuvrirDetail to={avec(params, { piece: String(d.id) })} nom={d.member} />}
            />
          )}
          {nouveau && (
            <TiroirNouveauMembre
              liste={l}
              onFermer={t.fermerTiroir}
              retour={t.retour}
              onCree={(id) => naviguer(avec(params, { piece: String(id) }), { replace: true })}
            />
          )}
          {piece !== null && (
            <TiroirMembre
              id={piece}
              liste={l}
              titre={l.lignes.find((d) => d.id === piece)?.member ?? null}
              gesteInitial={params.get("geste")}
              onGesteUtilise={() => naviguer(avec(params, {}), { replace: true })}
              onFermer={t.fermerTiroir}
              retour={t.retour}
            />
          )}
        </div>
      )}
    </CadreAdministratif>
  );
}

// ── Les filtres (v1 : Type et Cotisation, des liens avec leurs comptes) ─────

function Filtres({ liste }: { liste: ListeMembres }) {
  const [params] = useSearchParams();
  const tousTypes = Object.values(liste.compteurs.types).reduce((a, b) => a + b, 0);
  return (
    <div className="flex flex-col gap-2">
      <Filtre
        nom="Type"
        cle="membership_type"
        courant={liste.filtres.membership_type}
        tous={{ libelle: "Tous", nombre: tousTypes }}
        options={liste.options.types.map((o) => ({ ...o, nombre: liste.compteurs.types[o.cle] ?? 0 }))}
        params={params}
      />
      <Filtre
        nom="Cotisation"
        cle="fee_status"
        courant={liste.filtres.fee_status}
        tous={{ libelle: "Toutes", nombre: null }}
        options={liste.options.cotisations.map((o) => ({ ...o, nombre: liste.compteurs.cotisations[o.cle] ?? 0 }))}
        params={params}
      />
    </div>
  );
}

function Filtre({
  nom,
  cle,
  courant,
  tous,
  options,
  params,
}: {
  nom: string;
  cle: string;
  courant: string | null;
  tous: { libelle: string; nombre: number | null };
  options: (Option & { nombre: number })[];
  params: URLSearchParams;
}) {
  const entrees = [{ cle: null as string | null, libelle: tous.libelle, nombre: tous.nombre }, ...options];
  return (
    <nav aria-label={`Filtrer par ${nom.toLowerCase()}`} className="-mx-1 flex min-w-0 items-center gap-2 overflow-x-auto px-1">
      <span className="flex-none text-xs font-bold text-texte-discret">{nom}</span>
      <ul className="m-0 flex list-none gap-1 p-0">
        {entrees.map((o) => {
          const actif = (o.cle ?? null) === (courant ?? null);
          return (
            <li key={o.cle ?? "tous"} className="flex-none">
              <Link
                to={avec(params, { [cle]: o.cle, piece: null })}
                aria-current={actif ? "page" : undefined}
                className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  actif ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {o.libelle}
                {o.nombre !== null && o.nombre > 0 && " "}
                {o.nombre !== null && o.nombre > 0 && <span className={`text-xs tabular-nums ${actif ? "text-white/80" : "text-texte-discret"}`}>{o.nombre}</span>}
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

// ── Le tableau ───────────────────────────────────────────────────────────────

// Le suivi de la cotisation, comme la v1 : la demande envoyée, sinon le dernier
// paiement, et le rappel.
function suivi(f: LigneMembre["fee"]): string[] {
  const lignes: string[] = [];
  if (f.demande_le) lignes.push(`Demande envoyée le ${jour(f.demande_le)}`);
  else if (f.payee_le) lignes.push(`Payée le ${jour(f.payee_le)}`);
  if (f.rappel_le) lignes.push(`Rappel envoyé le ${jour(f.rappel_le)}`);
  return lignes;
}

function definitions(liste: ListeMembres, params: URLSearchParams, cellule: ReturnType<typeof useTableauPieces<LigneMembre>>["cellule"]): Record<string, DefinitionColonne<LigneMembre>> {
  const editable = editables<LigneMembre>(liste.colonnes.libelles, cellule);
  return {
    member: {
      rendu: (d) => (
        <span className="flex min-w-0 flex-col">
          <LibelleOuvrant to={avec(params, { piece: String(d.id) })} nom={d.member} />
          {d.autres_adresses > 0 && (
            <span className="text-xs text-texte-discret">{d.autres_adresses === 1 ? "+ 1 autre adresse" : `+ ${d.autres_adresses} autres adresses`}</span>
          )}
        </span>
      ),
    },
    email: { rendu: (d) => d.email && <span className="block max-w-64 truncate text-encre-douce">{d.email}</span> },
    type: { rendu: (d) => <Pastille ton={tonType(d.type.cle)}>{d.type.libelle}</Pastille> },
    joined_on: { rendu: editable("joined_on", "joined_on", (d) => jour(d.joined_on), (d) => d.valeurs.joined_on ?? "", { type: "date" }) },
    effectif_since: { rendu: (d) => jour(d.effectif_since) },
    fee: {
      rendu: (d) => (
        <span className="flex min-w-0 flex-col gap-0.5">
          <Pastille ton={tonCotisation(d.fee.cle)}>{d.fee.libelle}</Pastille>
          {suivi(d.fee).map((s) => (
            <span key={s} className="whitespace-nowrap text-xs text-texte-discret">
              {s}
            </span>
          ))}
        </span>
      ),
    },
    fee_due: { droite: true, rendu: (d) => (d.fee_due ? <span className="font-bold tabular-nums text-encre">{euros(d.fee_due)}</span> : null), total: euros(liste.totaux.fee_due) },
    account: { rendu: (d) => (d.account ? "Oui" : null) },
    address: {
      rendu: editable(
        "address",
        "address",
        (d) => d.address && <span className="block max-w-72 truncate">{d.address.replace(/\s*\n\s*/g, " · ")}</span>,
        (d) => d.valeurs.address,
        { type: "texte" },
        { figee: (d) => (d.address_multiligne ? ADRESSE_FICHE : null) },
      ),
    },
    left_on: { rendu: (d) => jour(d.left_on) },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function TiroirMembre({
  id,
  liste,
  titre,
  gesteInitial,
  onGesteUtilise,
  onFermer,
  retour,
}: {
  id: number;
  liste: ListeMembres;
  titre: string | null;
  gesteInitial: string | null;
  onGesteUtilise: () => void;
  onFermer: () => void;
  retour: () => HTMLElement | null;
}) {
  const requete = useMembre(id);
  const titreId = useId();
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      {requete.data ? (
        <Fiche key={requete.data.id} membre={requete.data} liste={liste} titreId={titreId} gesteInitial={gesteInitial} onGesteUtilise={onGesteUtilise} onFermer={onFermer} />
      ) : (
        <ChargementFiche titreId={titreId} titre={titre ?? "Membre"} erreur={requete.isError ? "Impossible de charger ce membre." : null} onFermer={onFermer} />
      )}
    </Tiroir>
  );
}

// Ajouter un membre (v1 `members#new`) : nom, e-mail, type d'adhésion et date. Le
// membre global est créé ou retrouvé par son e-mail, puis inscrit au hub ; la
// fiche du nouveau membre s'ouvre ensuite dans le même tiroir.
function TiroirNouveauMembre({
  liste,
  onFermer,
  retour,
  onCree,
}: {
  liste: ListeMembres;
  onFermer: () => void;
  retour: () => HTMLElement | null;
  onCree: (id: number) => void;
}) {
  const client = useQueryClient();
  const titreId = useId();
  const uid = useId();
  const [nom, setNom] = useState("");
  const [email, setEmail] = useState("");
  const [type, setType] = useState(liste.options.types.find((o) => o.cle === "adherent")?.cle ?? liste.options.types[0]?.cle ?? "adherent");
  const [date, setDate] = useState(aujourdhui);
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const premier = useRef<HTMLInputElement>(null);
  useEffect(() => premier.current?.focus(), []);
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);
  const aria = erreur ? { "aria-invalid": true as const, "aria-describedby": `${uid}-erreur` } : {};

  const envoyer = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    if (!nom.trim() || !email.trim()) {
      setErreur("Le nom et l'adresse e-mail sont obligatoires.");
      return;
    }
    setEnvoi(true);
    setErreur(null);
    try {
      const adhesion = await ajouterMembre({ name: nom.trim(), email: email.trim(), membership_type: type, joined_on: date });
      await client.invalidateQueries({ queryKey: ["administratif"] });
      onCree(adhesion.id);
    } catch (err) {
      setEnvoi(false);
      setErreur(messageRefus(refusDe(err), "Le membre n'a pas pu être ajouté. Vérifie l'adresse e-mail et réessaie."));
    }
  };

  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      <div className="flex flex-col">
        <header className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-encre/7 bg-white px-6 pb-3 pt-[max(1rem,env(safe-area-inset-top))]">
          <h2 id={titreId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            Ajouter un membre
          </h2>
          <Fermer onFermer={onFermer} />
        </header>
        <form onSubmit={envoyer} aria-labelledby={titreId} className="flex flex-col gap-4 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" noValidate data-testid="nouveau-membre">
          {erreur && (
            <p ref={alerte} id={`${uid}-erreur`} role="alert" tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-3 py-2 text-sm text-ton-erreur focus:outline-none">
              {erreur}
            </p>
          )}
          <label className={etiquette}>
            Nom
            <input ref={premier} required value={nom} onChange={(e) => setNom(e.target.value)} autoComplete="off" className={`${champ} border-filet-champ`} {...aria} />
          </label>
          <label className={etiquette}>
            Adresse e-mail
            <input type="email" required value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="off" className={`${champ} border-filet-champ`} {...aria} />
          </label>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className={etiquette}>
              Type d'adhésion
              <select value={type} onChange={(e) => setType(e.target.value)} className={`${champ} border-filet-champ`}>
                {liste.options.types.map((o) => (
                  <option key={o.cle} value={o.cle}>
                    {o.libelle}
                  </option>
                ))}
              </select>
            </label>
            <label className={etiquette}>
              Membre depuis le
              <input type="date" value={date} onChange={(e) => setDate(e.target.value)} className={`${champ} border-filet-champ`} />
            </label>
          </div>
          <p className="m-0 text-xs text-texte-discret">Si cette adresse e-mail est déjà connue (un autre hub, un compte), la personne est retrouvée et seule son adhésion à ce hub est créée.</p>
          <Boutons envoi={envoi} libelle="Ajouter le membre" onAnnuler={onFermer} />
        </form>
      </div>
    </Tiroir>
  );
}

type Geste = "type" | "payer" | "rappel" | "registre" | "compte";

function Fiche({
  membre: m,
  liste,
  titreId,
  gesteInitial,
  onGesteUtilise,
  onFermer,
}: {
  membre: FicheMembre;
  liste: ListeMembres;
  titreId: string;
  gesteInitial: string | null;
  onGesteUtilise: () => void;
  onFermer: () => void;
}) {
  const client = useQueryClient();
  // `?geste=type`, `payer`, `registre` ou `adresses` (les anciennes pages « Changer le type », « Marquer payée »,
  // « Domicile et sortie » et « Adresses ») ouvre le formulaire du geste, mais seulement si la fiche l'offre : sans
  // cotisation à régler, « payer » laisse la fiche telle quelle, comme un lien partagé.
  const [geste, setGeste] = useState<Geste | null>(() =>
    gesteInitial === "type" ? "type" : gesteInitial === "registre" ? "registre" : gesteInitial === "payer" && m.a_regler ? "payer" : null,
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
  const titre = useRef<HTMLHeadingElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  // Les boutons des gestes, pour y rendre le focus quand leur formulaire se ferme.
  const boutons = useRef<Partial<Record<Geste, HTMLButtonElement | null>>>({});
  // Le geste dont le formulaire vient de se fermer : après le rendu, le focus
  // va à son bouton s'il est encore là, sinon au titre (le geste a abouti et
  // le bouton a disparu). Jamais laissé sur la page.
  const [retour, setRetour] = useState<Geste | null>(null);
  useEffect(() => {
    if (geste !== null || retour === null) return;
    const b = boutons.current[retour];
    (b?.isConnected ? b : titre.current)?.focus();
    setRetour(null);
  }, [geste, retour, m]);
  const [nbRefus, setNbRefus] = useState(0);
  useEffect(() => {
    if (nbRefus) alerte.current?.focus();
  }, [nbRefus]);
  const refermer = (g: Geste) => {
    setGeste(null);
    setRetour(g);
  };
  // Ouvrir un geste efface l'annonce et l'erreur du précédent.
  const basculer = (g: Geste) => (geste === g ? refermer(g) : (setErreur(null), setAnnonce(""), setGeste(g)));

  const relire = () =>
    Promise.all([
      client.invalidateQueries({ queryKey: ["administratif", "membre", m.id] }),
      client.invalidateQueries({ queryKey: ["administratif", "membres"] }),
      client.invalidateQueries({ queryKey: ["administratif", "accueil"] }),
    ]);

  // Après un geste : la fiche et la liste se relisent, le formulaire se ferme.
  const agir = async (cle: Geste, action: () => Promise<unknown>, reussite: string | ((r: unknown) => string), defaut: string) => {
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    try {
      const r = await action();
      await relire();
      setGeste(null);
      setRetour(cle);
      setAnnonce(typeof reussite === "function" ? reussite(r) : reussite);
    } catch (e) {
      setAnnonce("");
      setErreur(messageRefus(refusDe(e), defaut));
      setNbRefus((n) => n + 1);
    } finally {
      setEnvoi(false);
    }
  };

  const ouvreur = (g: Geste, libelle: string, principal = false) => (
    <button
      ref={(b) => {
        boutons.current[g] = b;
      }}
      type="button"
      aria-expanded={geste === g}
      onClick={() => basculer(g)}
      className={principal ? `${bouton} bg-encre text-white hover:bg-encre-douce` : secondaire}
    >
      {libelle}
    </button>
  );

  const dt = "text-xs text-texte-discret";
  const r = m.a_regler;
  return (
    <article className="flex flex-col" data-testid="fiche-membre">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2">
          <Pastille ton={tonType(m.type.cle)}>{m.type.libelle}</Pastille>
          <Pastille ton={tonCotisation(m.cotisation.cle)}>{m.cotisation.libelle}</Pastille>
          <span className="ml-auto">
            <Fermer onFermer={onFermer} />
          </span>
        </div>
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 mt-1 break-words text-lg font-black text-encre focus:outline-none">
          {m.nom}
        </h2>
        {m.email && <p className="m-0 break-all text-sm text-texte-discret">{m.email}</p>}
        <div className="mt-3 flex flex-wrap gap-2">
          {r && ouvreur("payer", "Marquer payée", true)}
          {ouvreur("type", "Changer le type")}
          {ouvreur("registre", "Domicile et sortie")}
          {r?.rappel_possible && ouvreur("rappel", "Envoyer un rappel")}
          {!m.compte && ouvreur("compte", "Créer le compte")}
        </div>
        <p role="status" className="m-0 mt-2 text-sm text-ton-succes empty:hidden">
          {annonce}
        </p>
        {erreur && (
          <p id={`${titreId}-erreur`} ref={alerte} role="alert" tabIndex={-1} className="m-0 mt-2 text-sm font-bold text-alerte focus:outline-none">
            {erreur}
          </p>
        )}
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {geste === "type" && (
          <FormType
            membre={m}
            types={liste.options.types}
            envoi={envoi}
            erreurId={erreur ? `${titreId}-erreur` : null}
            onAnnuler={() => refermer("type")}
            onEnvoyer={(type, date) => {
              const libelle = liste.options.types.find((o) => o.cle === type)?.libelle ?? type;
              void agir("type", () => changerType(m.id, type, date), `Type changé : ${libelle} à partir du ${jour(date)}.`, "Le type n'a pas pu être changé. Réessaie.");
            }}
          />
        )}
        {geste === "payer" && r && (
          <FormPaiement
            a_regler={r}
            envoi={envoi}
            erreurId={erreur ? `${titreId}-erreur` : null}
            onAnnuler={() => refermer("payer")}
            onEnvoyer={(date) =>
              void agir("payer", () => marquerPayee(m.id, date), "Cotisation marquée payée : le membre reçoit la confirmation par e-mail.", "La cotisation n'a pas pu être marquée payée. Réessaie.")
            }
          />
        )}
        {geste === "rappel" && r && (
          <Confirmation
            titre="Envoyer un rappel"
            envoi={envoi}
            libelle="Envoyer le rappel"
            onAnnuler={() => refermer("rappel")}
            onConfirmer={() =>
              void agir("rappel", () => envoyerRappel(m.id), `Rappel envoyé à ${m.email}.`, "Pas de rappel possible : aucune cotisation à régler, montant nul ou membre sans adresse e-mail.")
            }
          >
            {r.rappel_le
              ? `Un rappel a déjà été envoyé le ${jour(r.rappel_le)}. En renvoyer un à ${m.email} (cotisation de ${euros(r.montant_cents)}) ?`
              : `Envoyer à ${m.email} un e-mail de rappel avec le lien pour régler sa cotisation de ${euros(r.montant_cents)} ?`}
          </Confirmation>
        )}
        {geste === "registre" && (
          <FormRegistre
            membre={m}
            sorties={liste.options.sorties}
            envoi={envoi}
            onAnnuler={() => refermer("registre")}
            onEnvoyer={(registre) => void agir("registre", () => enregistrerRegistre(m.id, registre), "Registre enregistré.", "Le registre n'a pas pu être enregistré. Réessaie.")}
          />
        )}
        {geste === "compte" && (
          <Confirmation
            titre="Créer le compte"
            envoi={envoi}
            libelle="Créer le compte"
            onAnnuler={() => refermer("compte")}
            onConfirmer={() =>
              void agir(
                "compte",
                () => creerCompte(m.id),
                (x) =>
                  (x as { email_sent?: boolean }).email_sent === false
                    ? "Compte créé, en silence : aucun e-mail n'a été envoyé (période calme)."
                    : "Compte créé : la personne reçoit un lien de connexion par e-mail.",
                "Le compte n'a pas pu être créé. Réessaie.",
              )
            }
          >
            {m.compte_en_silence
              ? `Créer un compte My Semisto pour ${m.email} ? Aucun e-mail ne partira : le compte est créé en silence.`
              : `Créer un compte My Semisto pour ${m.email} ? La personne recevra un lien de connexion par e-mail.`}
          </Confirmation>
        )}

        <dl className="m-0 grid gap-3 text-sm sm:grid-cols-2" data-testid="faits-membre">
          <Fait dt={dt} terme="Membre depuis">
            {jour(m.joined_on) ?? "Non renseigné"}
          </Fait>
          <Fait dt={dt} terme="Effectif depuis">
            {jour(m.effectif_since) ?? "Non effectif"}
          </Fait>
          <Fait dt={dt} terme="Compte My Semisto">
            {m.compte ? "Oui" : "Pas de compte"}
          </Fait>
          <Fait dt={dt} terme="Structure">
            {m.structure ?? "Aucune"}
          </Fait>
          <div className="sm:col-span-2">
            <dt className={dt}>Domicile</dt>
            <dd className="m-0 whitespace-pre-line text-encre">{m.registre.address || "Non renseigné"}</dd>
          </div>
          {m.registre.left_on && (
            <div className="sm:col-span-2">
              <dt className={dt}>Date de sortie</dt>
              <dd className="m-0 text-encre">
                {jour(m.registre.left_on)}
                {m.registre.raison && ` · ${m.registre.raison}`}
              </dd>
            </div>
          )}
        </dl>

        <section aria-labelledby={`${titreId}-journal`}>
          <h3 id={`${titreId}-journal`} className="m-0 mb-2 text-sm font-black text-encre">
            Journal des types
          </h3>
          {m.journal_types.length === 0 ? (
            <p className="m-0 text-sm text-texte-discret">Aucun changement de type inscrit.</p>
          ) : (
            <ol className="m-0 flex list-none flex-col gap-1 p-0 text-sm" data-testid="journal-types">
              {m.journal_types.map((c, i) => (
                <li key={`${c.effective_on}-${i}`} className="flex flex-wrap gap-x-2">
                  <span className="font-bold text-encre">{c.type}</span>
                  <span className="text-encre-douce">à partir du {jour(c.effective_on)}</span>
                </li>
              ))}
            </ol>
          )}
        </section>

        <section aria-labelledby={`${titreId}-cotisations`}>
          <h3 id={`${titreId}-cotisations`} className="m-0 mb-2 text-sm font-black text-encre">
            Cotisations
          </h3>
          {m.cotisations.length === 0 ? (
            <p className="m-0 text-sm text-texte-discret">Aucune cotisation enregistrée.</p>
          ) : (
            <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0 text-sm" data-testid="cotisations">
              {m.cotisations.map((f) => (
                <li key={f.id} className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-0.5 py-2">
                  <span className="text-encre">
                    Du {jour(f.du)} au {jour(f.au)}
                  </span>
                  <span className="flex flex-wrap items-baseline gap-x-2">
                    <span className="font-bold tabular-nums text-encre">{euros(f.montant_cents)}</span>
                    <span className="text-encre-douce">
                      {f.statut}
                      {f.payee_le && ` le ${jour(f.payee_le)}`}
                    </span>
                  </span>
                </li>
              ))}
            </ul>
          )}
        </section>

        <Adresses membre={m} titreId={titreId} ouvrir={gesteInitial === "adresses"} />
      </div>
    </article>
  );
}

function Fait({ dt, terme, children }: { dt: string; terme: string; children: ReactNode }) {
  return (
    <div>
      <dt className={dt}>{terme}</dt>
      <dd className="m-0 text-encre">{children}</dd>
    </div>
  );
}

// ── Les formulaires du tiroir ────────────────────────────────────────────────

function Boutons({ envoi, libelle, onAnnuler }: { envoi: boolean; libelle: string; onAnnuler: () => void }) {
  return (
    <div className="flex flex-wrap gap-2">
      <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
        {envoi ? "Enregistrement…" : libelle}
      </button>
      <button type="button" onClick={onAnnuler} className={secondaire}>
        Annuler
      </button>
    </div>
  );
}

function Formulaire({ titre, onSubmit, children }: { titre: string; onSubmit: (e: FormEvent) => void; children: ReactNode }) {
  const ref = useRef<HTMLFormElement>(null);
  // Le formulaire ouvert reçoit le focus sur son premier champ, sinon sur son
  // bouton d'envoi (une simple confirmation).
  useEffect(() => ref.current?.querySelector<HTMLElement>("input, select, textarea, button[type=submit]")?.focus(), []);
  return (
    <form ref={ref} onSubmit={onSubmit} aria-label={titre} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-fond-vide/60 p-4" noValidate>
      <h3 className="m-0 text-sm font-black text-encre">{titre}</h3>
      {children}
    </form>
  );
}

function Confirmation({
  titre,
  libelle,
  envoi,
  onAnnuler,
  onConfirmer,
  children,
}: {
  titre: string;
  libelle: string;
  envoi: boolean;
  onAnnuler: () => void;
  onConfirmer: () => void;
  children: ReactNode;
}) {
  return (
    <Formulaire
      titre={titre}
      onSubmit={(e) => {
        e.preventDefault();
        if (!envoi) onConfirmer();
      }}
    >
      <p className="m-0 text-sm text-encre-douce">{children}</p>
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {envoi ? "Envoi…" : libelle}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </Formulaire>
  );
}

// Le type change à une date : la v1 `edit_type`. Le changement s'ajoute au
// journal ; les lignes précédentes restent, le type à une date passée se relit.
function FormType({
  membre,
  types,
  envoi,
  erreurId,
  onAnnuler,
  onEnvoyer,
}: {
  membre: FicheMembre;
  types: Option[];
  envoi: boolean;
  erreurId: string | null;
  onAnnuler: () => void;
  onEnvoyer: (type: string, date: string) => void;
}) {
  const autre = types.find((o) => o.cle !== membre.type.cle)?.cle ?? membre.type.cle;
  const [type, setType] = useState(autre);
  const [date, setDate] = useState(aujourdhui);
  const aria = erreurId ? { "aria-invalid": true as const, "aria-describedby": erreurId } : {};
  return (
    <Formulaire
      titre="Changer le type"
      onSubmit={(e) => {
        e.preventDefault();
        if (!envoi) onEnvoyer(type, date);
      }}
    >
      <div className="grid gap-3 sm:grid-cols-2">
        <label className={etiquette}>
          Type d'adhésion
          <select value={type} onChange={(e) => setType(e.target.value)} className={`${champ} border-filet-champ`}>
            {types.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
        <label className={etiquette}>
          Date effective
          <input type="date" required value={date} onChange={(e) => setDate(e.target.value)} className={`${champ} border-filet-champ`} {...aria} />
        </label>
      </div>
      <p className="m-0 text-xs text-texte-discret">Le changement s'ajoute au journal des types à cette date ; les lignes déjà inscrites restent.</p>
      <Boutons envoi={envoi} libelle="Changer le type" onAnnuler={onAnnuler} />
    </Formulaire>
  );
}

function FormPaiement({
  a_regler: r,
  envoi,
  erreurId,
  onAnnuler,
  onEnvoyer,
}: {
  a_regler: NonNullable<FicheMembre["a_regler"]>;
  envoi: boolean;
  erreurId: string | null;
  onAnnuler: () => void;
  onEnvoyer: (date: string) => void;
}) {
  const [date, setDate] = useState(aujourdhui);
  return (
    <Formulaire
      titre="Marquer la cotisation payée"
      onSubmit={(e) => {
        e.preventDefault();
        if (!envoi) onEnvoyer(date);
      }}
    >
      <p className="m-0 text-sm text-encre-douce">
        Cotisation de {euros(r.montant_cents)}, période du {jour(r.du)} au {jour(r.au)}.
      </p>
      <label className={etiquette}>
        Payée le
        <input
          type="date"
          required
          value={date}
          onChange={(e) => setDate(e.target.value)}
          aria-invalid={erreurId ? true : undefined}
          aria-describedby={erreurId ?? undefined}
          className={`${champ} border-filet-champ`}
        />
      </label>
      <Boutons envoi={envoi} libelle="Marquer comme payée" onAnnuler={onAnnuler} />
    </Formulaire>
  );
}

// Le registre des membres (v1 `edit_registry`) : le domicile, et la sortie
// datée avec sa décision. Vider la date de sortie efface la décision.
function FormRegistre({
  membre,
  sorties,
  envoi,
  onAnnuler,
  onEnvoyer,
}: {
  membre: FicheMembre;
  sorties: Option[];
  envoi: boolean;
  onAnnuler: () => void;
  onEnvoyer: (registre: { address: string; left_on: string; leave_reason: string }) => void;
}) {
  const id = useId();
  const [v, setV] = useState({ address: membre.registre.address, left_on: membre.registre.left_on ?? "", leave_reason: membre.registre.leave_reason ?? "" });
  const [manque, setManque] = useState(false);
  // Le focus suit le refus APRÈS le rendu : aria-invalid et le message sont
  // déjà là quand le lecteur d'écran arrive sur la décision.
  const [refus, setRefus] = useState(0);
  const decision = useRef<HTMLSelectElement>(null);
  useEffect(() => {
    if (refus) decision.current?.focus();
  }, [refus]);
  return (
    <Formulaire
      titre="Domicile et sortie"
      onSubmit={(e) => {
        e.preventDefault();
        if (envoi) return;
        if (v.left_on && !v.leave_reason) {
          setManque(true);
          setRefus((n) => n + 1);
          return;
        }
        setManque(false);
        onEnvoyer({ address: v.address.trim(), left_on: v.left_on, leave_reason: v.left_on ? v.leave_reason : "" });
      }}
    >
      <label className={etiquette}>
        Domicile
        <textarea
          value={v.address}
          onChange={(e) => setV({ ...v, address: e.target.value })}
          rows={3}
          placeholder={"Rue, numéro\nCode postal et localité"}
          aria-describedby={`${id}-domicile`}
          className={`${champ} border-filet-champ py-2`}
        />
        <span id={`${id}-domicile`} className="font-normal text-texte-discret">
          Le registre des membres garde le domicile de chaque membre effectif (art. 9:3 du Code des sociétés et des associations).
        </span>
      </label>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className={etiquette}>
          Date de sortie
          <input type="date" value={v.left_on} onChange={(e) => setV({ ...v, left_on: e.target.value })} aria-describedby={`${id}-sortie`} className={`${champ} border-filet-champ`} />
        </label>
        <label className={etiquette}>
          Décision
          <select
            ref={decision}
            value={v.leave_reason}
            onChange={(e) => setV({ ...v, leave_reason: e.target.value })}
            aria-invalid={manque || undefined}
            aria-describedby={manque ? `${id}-decision ${id}-sortie` : `${id}-sortie`}
            className={`${champ} border-filet-champ`}
          >
            <option value="">Aucune</option>
            {sorties.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
          <span id={`${id}-decision`} role="alert" className="font-normal text-alerte">
            {manque ? "Indique la décision de sortie : le registre la garde avec sa date." : ""}
          </span>
        </label>
      </div>
      <p id={`${id}-sortie`} className="m-0 text-xs text-texte-discret">
        Laisser vide tant que la personne est membre. La sortie reste inscrite au registre avec sa date.
      </p>
      <Boutons envoi={envoi} libelle="Enregistrer" onAnnuler={onAnnuler} />
    </Formulaire>
  );
}

// ── Les adresses e-mail (v1 `edit_emails`) ───────────────────────────────────

// Une principale où partent les notifications, des secondaires qui ouvrent la
// même porte une fois confirmées depuis leur boîte : une faute de frappe ne
// doit pas donner l'accès à un inconnu.
function Adresses({ membre: m, titreId, ouvrir }: { membre: FicheMembre; titreId: string; ouvrir: boolean }) {
  const client = useQueryClient();
  const uid = useId();
  const [saisie, setSaisie] = useState("");
  const [envoi, setEnvoi] = useState(false);
  const [annonce, setAnnonce] = useState("");
  // Un refus de l'ajout marque le champ ; celui d'un retrait ou d'un renvoi ne
  // dit rien du champ, il s'annonce seulement.
  const [refus, setRefus] = useState<{ texte: string; champ: boolean } | null>(null);
  const [confirmer, setConfirmer] = useState<{ id: number; geste: "retirer" | "principale" } | null>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const champAdresse = useRef<HTMLInputElement>(null);
  const declencheur = useRef<HTMLElement | null>(null);
  // Le lien de l'ancienne page « Adresses » (`?geste=adresses`) amène la personne sur la section : titre visible et focalisé.
  useEffect(() => {
    if (!ouvrir) return;
    titre.current?.scrollIntoView?.({ block: "start" });
    titre.current?.focus();
    // Une seule fois, à l'ouverture de la fiche.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  // Après un geste qui retire le bouton (retrait, principale), le focus va au
  // titre de la section ; une confirmation annulée le rend à son bouton.
  const [focusApres, setFocusApres] = useState<"titre" | "declencheur" | null>(null);
  useEffect(() => {
    if (!focusApres) return;
    const cible = focusApres === "declencheur" && declencheur.current?.isConnected ? declencheur.current : titre.current;
    cible?.focus();
    setFocusApres(null);
  }, [focusApres, m]);

  const appliquer = async (action: () => Promise<FicheMembre>, reussite: string, apres: "titre" | "champ" | null) => {
    if (envoi) return;
    setEnvoi(true);
    setRefus(null);
    try {
      const fiche = await action();
      client.setQueryData(["administratif", "membre", m.id], fiche);
      void client.invalidateQueries({ queryKey: ["administratif", "membres"] });
      setConfirmer(null);
      setAnnonce(reussite);
      if (apres === "titre") setFocusApres("titre");
      if (apres === "champ") champAdresse.current?.focus();
      return true;
    } catch (e) {
      const r = refusDe(e);
      setAnnonce("");
      setRefus({ texte: r.champs?.email?.join(" ") || messageRefus(r, "Le changement n'a pas abouti. Réessaie."), champ: apres === "champ" });
      return false;
    } finally {
      setEnvoi(false);
    }
  };

  const ajouter = async (e: FormEvent) => {
    e.preventDefault();
    const email = saisie.trim();
    if (!email) {
      setRefus({ texte: "Indique l'adresse à ajouter.", champ: true });
      champAdresse.current?.focus();
      return;
    }
    const ok = await appliquer(() => ajouterAdresse(m.id, email), `Lien de confirmation envoyé à ${email}.`, "champ");
    if (ok) setSaisie("");
    else champAdresse.current?.focus();
  };

  const demander = (id: number, geste: "retirer" | "principale", bouton: HTMLElement) => {
    declencheur.current = bouton;
    setRefus(null);
    setConfirmer({ id, geste });
  };

  return (
    <section aria-labelledby={`${titreId}-adresses`} data-testid="adresses">
      <h3 id={`${titreId}-adresses`} ref={titre} tabIndex={-1} className="m-0 mb-2 text-sm font-black text-encre focus:outline-none">
        Adresses e-mail
      </h3>
      <p role="status" className="m-0 mb-2 text-sm text-ton-succes empty:hidden">
        {annonce}
      </p>
      {m.adresses.refus && (
        <p className="m-0 mb-2 text-sm text-encre-douce" data-testid="adresses-refus">
          {m.adresses.refus.message}
        </p>
      )}
      <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0 text-sm">
        {m.adresses.principale && (
          <li className="flex flex-wrap items-center gap-2 py-2">
            <span className="min-w-0 break-all text-encre">{m.adresses.principale}</span>
            <Pastille ton="bg-tuile-lavande text-prune">Principale</Pastille>
          </li>
        )}
        {m.adresses.secondaires.map((a) => (
          <li key={a.id} className="flex flex-col gap-2 py-2">
            <div className="flex flex-wrap items-center gap-2">
              <span className="min-w-0 break-all text-encre">{a.email}</span>
              {a.confirmee ? <Pastille ton="bg-tuile-pousse text-ton-succes">Confirmée</Pastille> : <Pastille ton="bg-tuile-ble text-ton-attention">En attente de confirmation</Pastille>}
            </div>
            {!m.adresses.refus && (
            <div className="flex flex-wrap gap-2">
              {a.confirmee ? (
                <button type="button" aria-expanded={confirmer?.id === a.id && confirmer.geste === "principale"} onClick={(e) => demander(a.id, "principale", e.currentTarget)} className={secondaire}>
                  Rendre principale<span className="sr-only"> : {a.email}</span>
                </button>
              ) : (
                <button
                  type="button"
                  aria-disabled={envoi || undefined}
                  onClick={() => void appliquer(() => renvoyerLien(m.id, a.id), `Lien de confirmation renvoyé à ${a.email}.`, null)}
                  className={`${secondaire} aria-disabled:opacity-60`}
                >
                  Renvoyer le lien<span className="sr-only"> à {a.email}</span>
                </button>
              )}
              <button
                type="button"
                aria-expanded={confirmer?.id === a.id && confirmer.geste === "retirer"}
                onClick={(e) => demander(a.id, "retirer", e.currentTarget)}
                className={`${secondaire} text-ton-erreur`}
              >
                Retirer<span className="sr-only"> {a.email}</span>
              </button>
            </div>
            )}
            {confirmer?.id === a.id && (
              <ConfirmationAdresse
                texte={
                  confirmer.geste === "retirer"
                    ? `Retirer ${a.email} ? Elle ne permettra plus de se connecter.`
                    : `Les notifications partiront désormais à ${a.email}. L'adresse principale actuelle reste une adresse secondaire.`
                }
                libelle={confirmer.geste === "retirer" ? "Retirer l'adresse" : "Rendre principale"}
                envoi={envoi}
                onAnnuler={() => {
                  setConfirmer(null);
                  setFocusApres("declencheur");
                }}
                onConfirmer={() =>
                  void (confirmer.geste === "retirer"
                    ? appliquer(() => retirerAdresse(m.id, a.id), `${a.email} est retirée.`, "titre")
                    : appliquer(() => rendrePrincipale(m.id, a.id), `${a.email} est maintenant l'adresse principale.`, "titre"))
                }
              />
            )}
          </li>
        ))}
      </ul>
      {!m.adresses.refus && (
      <form onSubmit={(e) => void ajouter(e)} className="mt-3 flex flex-col gap-2" noValidate aria-label="Ajouter une adresse e-mail">
        <label className={etiquette}>
          Ajouter une adresse
          <input
            ref={champAdresse}
            type="email"
            autoComplete="off"
            value={saisie}
            onChange={(e) => setSaisie(e.target.value)}
            placeholder="autre.adresse@exemple.org"
            aria-invalid={refus?.champ || undefined}
            aria-describedby={refus?.champ ? `${uid}-refus ${uid}-aide` : `${uid}-aide`}
            className={`${champ} border-filet-champ`}
          />
        </label>
        {refus && (
          <p id={`${uid}-refus`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {refus.texte}
          </p>
        )}
        <p id={`${uid}-aide`} className="m-0 text-xs text-texte-discret">
          Un lien de confirmation part à l'adresse ajoutée ; elle sert dès qu'on l'a suivi.
        </p>
        <div>
          <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            Ajouter l'adresse
          </button>
        </div>
      </form>
      )}
    </section>
  );
}

function ConfirmationAdresse({ texte, libelle, envoi, onAnnuler, onConfirmer }: { texte: string; libelle: string; envoi: boolean; onAnnuler: () => void; onConfirmer: () => void }) {
  const ref = useRef<HTMLButtonElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <div role="group" aria-label={libelle} className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3">
      <p className="m-0 text-sm text-encre-douce">{texte}</p>
      <div className="flex flex-wrap gap-2">
        <button ref={ref} type="button" aria-disabled={envoi || undefined} onClick={() => !envoi && onConfirmer()} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {envoi ? "Envoi…" : libelle}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </div>
  );
}
