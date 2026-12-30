import { useEffect, useId, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useNavigate, useParams } from "react-router";
import { useGesteReglages, useReglages, type GesteReglages, type PageReglages, type Personne } from "../../api/academyReglages";
import { ApiError } from "../../api/client";
import { useMe } from "../../api/me";
import { EnteteSession, euros, Lien } from "./EnteteSession";
import { FilSession } from "./Presences";

// L'onglet « Réglages » d'une session Academy, d'après l'écran v1
// `/projects/:id/training/edit` (« Réglages de la formation ») : la session (nom,
// dates), le type et le lieu, les détails (statut, inscription, places,
// drapeaux, animateurs, accès My Semisto, checklist, note, album, bilan),
// « Appliquer le gabarit » et « Supprimer la session ». Chaque bloc s'enregistre
// à son bouton, jamais au changement d'un champ. Le prix et ses autres tarifs se
// règlent sur l'écran « Prix », par un lien.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const principal = `${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaire = `${bouton} border border-encre/20 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-70`;
const carte = "rounded-[22px] bg-white p-5 shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`;
const zone = `w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-[15px] font-normal text-encre ${focus}`;
const aide = "m-0 text-xs font-normal text-texte-discret";
const lien = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;

// Ce que la v1 dit après chaque geste (`flash.academio_activities`, `flash.projects.trashed`).
const MIS_A_JOUR = "Activité mise à jour.";
const GABARIT_APPLIQUE = "Gabarit du type appliqué à l'activité.";
const GABARIT_RIEN = "Rien à appliquer (checklist et animateurs déjà renseignés, ou aucun type).";

export function messageEchec(e: unknown, g?: GesteReglages): string {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu ne fais que lire cette session : ses réglages ne se changent pas d'ici.";
    if (e.code === "admins_only") return "Seul·e un·e admin du hub peut supprimer une session.";
    if (e.code === "has_participants") {
      const n = Number((e.details as { error?: { count?: number } }).error?.count ?? 0);
      return `Cette session a ${n} ${n > 1 ? "inscrit·es" : "inscrit·e"} : elle ne peut pas être supprimée. Passe son statut à « Annulée » à la place.`;
    }
    if (e.code === "invalid") {
      const messages = (e.details as { error?: { messages?: string[] } }).error?.messages ?? [];
      const debut = g?.geste === "supprimer" ? "Pas supprimée" : "Pas enregistré";
      return messages.length ? `${debut} : ${messages.join(", ")}.` : `${debut} : ${g?.geste === "supprimer" ? "la session a refusé de partir" : "un champ n'est pas valide"}.`;
    }
    if (e.status === 404) return "Cette session est introuvable, ou tu n'y as pas accès.";
  }
  return "Ça n'a pas marché. Réessaie dans un instant.";
}

export function Reglages() {
  const { id } = useParams();
  const page = useReglages(id);
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <FilSession id={id} nom={page.data?.entete.session.nom} page="Réglages" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des réglages…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les réglages.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <EnteteSession entete={page.data.entete} actif="reglages" />
          <Contenu page={page.data} />
        </>
      )}
    </div>
  );
}

// `bloc` : l'id du titre du bloc qui agit. Son refus s'affiche dans le bloc,
// près du bouton (sinon, au téléphone, il tomberait hors de l'écran), et le
// focus y revient si le bouton du geste a disparu.
type Agir = (g: GesteReglages, succes: string | ((reponse: unknown) => string), bloc: string) => void;
type Erreur = { cle: string; message: string } | null;
// La clé d'un refus : le bloc, ou « gabarit » pour le bouton d'en-tête des détails.
const cleErreur = (g: GesteReglages, bloc: string) => (g.geste === "gabarit" ? "gabarit" : bloc);

function Contenu({ page }: { page: PageReglages }) {
  const geste = useGesteReglages(page.projet_id);
  const navigate = useNavigate();
  const me = useMe();
  const [annonce, setAnnonce] = useState("");
  const [erreur, setErreur] = useState<Erreur>(null);
  const minuteur = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(minuteur.current), []);

  // Le geste réussi, la page se relit et son bouton peut disparaître APRÈS la
  // fin du geste (« Appliquer le gabarit ») : la cible est gardée, puis posée
  // au rendu suivant si le focus est tombé sur la page. Elle se lâche une fois
  // la relecture rendue, que le focus ait dû bouger ou non.
  const cible = useRef<{ id: string; page: PageReglages } | null>(null);
  const [tour, setTour] = useState(0);
  useEffect(() => {
    const c = cible.current;
    if (!c) return;
    const actif = document.activeElement;
    const perdu = !actif || actif === document.body || !actif.isConnected;
    if (perdu) document.getElementById(c.id)?.focus();
    if (perdu || page !== c.page) cible.current = null;
  }, [page, tour]);

  const annoncer = (m: string) => {
    setAnnonce("");
    clearTimeout(minuteur.current);
    minuteur.current = setTimeout(() => setAnnonce(m), 50);
  };

  const agir: Agir = (g, succes, bloc) => {
    if (geste.isPending) return;
    setErreur(null);
    geste.mutate(g, {
      onSuccess: (reponse) => {
        if (g.geste === "supprimer") {
          // Le message de la v1 (`flash.projects.trashed`), annoncé à l'arrivée par le Shell.
          const message = `« ${page.champs.nom} » est à la corbeille du hub. Un admin peut l'en ressortir depuis l'Adminland.`;
          navigate(me.data?.grants.includes("academio") ? "/academy" : "/", { state: { message } });
          return;
        }
        annoncer(typeof succes === "string" ? succes : succes(reponse));
        cible.current = { id: bloc, page };
        setTour((t) => t + 1);
      },
      onError: (e) => {
        setErreur({ cle: cleErreur(g, bloc), message: messageEchec(e, g) });
        const actif = document.activeElement;
        if (!actif || actif === document.body || !actif.isConnected) document.getElementById(bloc)?.focus();
      },
    });
  };
  const refus = (cle: string) => (erreur?.cle === cle ? erreur.message : null);
  const occupe = geste.isPending;

  return (
    <section aria-label="Réglages de la session" className="flex min-w-0 flex-col gap-6">
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <div className="grid gap-6 lg:grid-cols-2">
        <BlocSession page={page} occupe={occupe} agir={agir} refus={refus("reglages-session")} />
        <BlocTypeLieu page={page} occupe={occupe} agir={agir} refus={refus("reglages-type")} />
      </div>
      <BlocPrix page={page} />
      <BlocDetails page={page} occupe={occupe} agir={agir} refus={refus("reglages-details")} refusGabarit={refus("gabarit")} />
      <BlocSuppression page={page} occupe={occupe} agir={agir} refus={refus("reglages-supprimer")} />
    </section>
  );
}

// Le refus d'un geste, dans son bloc, près de son bouton.
function Refus({ message, className = "" }: { message: string | null; className?: string }) {
  if (!message) return null;
  return (
    <p role="alert" className={`m-0 text-sm font-semibold text-alerte ${className}`}>
      {message}
    </p>
  );
}

function Bloc({ id, titre, enTete, children }: { id: string; titre: string; enTete?: ReactNode; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className={`${carte} flex min-w-0 flex-col gap-4`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 id={id} tabIndex={-1} className="m-0 text-lg font-bold text-encre outline-none">
          {titre}
        </h2>
        {enTete}
      </div>
      {children}
    </section>
  );
}

function BlocSession({ page, occupe, agir, refus }: { page: PageReglages; occupe: boolean; agir: Agir; refus: string | null }) {
  const [nom, setNom] = useState(page.champs.nom);
  const [du, setDu] = useState(page.champs.du ?? "");
  const [au, setAu] = useState(page.champs.au ?? "");
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (!occupe) agir({ geste: "session", champs: { name: nom.trim(), starts_on: du, ends_on: au } }, MIS_A_JOUR, "reglages-session");
  };
  return (
    <Bloc id="reglages-session" titre="La session">
      <form onSubmit={envoyer} className="grid gap-3 sm:grid-cols-2">
        <label className={`${etiquette} sm:col-span-2`}>
          Nom
          <input value={nom} onChange={(e) => setNom(e.target.value)} required className={champ} />
        </label>
        <label className={etiquette}>
          Du
          <input type="date" value={du} onChange={(e) => setDu(e.target.value)} className={champ} />
        </label>
        <label className={etiquette}>
          Au
          <input type="date" value={au} onChange={(e) => setAu(e.target.value)} className={champ} />
        </label>
        <div className="flex flex-wrap items-center gap-x-4 sm:col-span-2">
          <button type="submit" aria-disabled={occupe} className={principal}>
            Enregistrer
          </button>
          <Lien url={page.seances_url} className={lien}>
            Gérer les séances
          </Lien>
        </div>
        <Refus message={refus} className="sm:col-span-2" />
      </form>
    </Bloc>
  );
}

function BlocTypeLieu({ page, occupe, agir, refus }: { page: PageReglages; occupe: boolean; agir: Agir; refus: string | null }) {
  const [type, setType] = useState(page.champs.training_type_id ? String(page.champs.training_type_id) : "");
  const [lieu, setLieu] = useState(page.champs.training_location_id ? String(page.champs.training_location_id) : "");
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (!occupe) agir({ geste: "formation", champs: { training_type_id: type, training_location_id: lieu } }, MIS_A_JOUR, "reglages-type");
  };
  return (
    <Bloc id="reglages-type" titre="Type et lieu">
      <form onSubmit={envoyer} className="grid gap-3 sm:grid-cols-2">
        <label className={etiquette}>
          Type d'activité
          <select value={type} onChange={(e) => setType(e.target.value)} className={champ}>
            <option value="">Aucun</option>
            {page.types.map((t) => (
              <option key={t.id} value={t.id}>
                {t.nom}
              </option>
            ))}
          </select>
        </label>
        <label className={etiquette}>
          Lieu de formation
          <select value={lieu} onChange={(e) => setLieu(e.target.value)} className={champ}>
            <option value="">Aucun</option>
            {page.lieux.map((l) => (
              <option key={l.id} value={l.id}>
                {l.nom}
              </option>
            ))}
          </select>
        </label>
        {page.types.length === 0 && page.lieux.length === 0 && (
          <p className={`${aide} sm:col-span-2`}>Ajoute d'abord des types, dans l'onglet « Types », et des lieux, dans Annuaire › Lieux.</p>
        )}
        <div className="sm:col-span-2">
          <button type="submit" aria-disabled={occupe} className={principal}>
            Enregistrer
          </button>
        </div>
        <Refus message={refus} className="sm:col-span-2" />
      </form>
    </Bloc>
  );
}

function BlocPrix({ page }: { page: PageReglages }) {
  const p = page.prix;
  const faits: [string, string][] = [
    ["Prix", p.base_cents !== null ? euros(p.base_cents) : "Pas encore de prix"],
    ["Acompte", p.acompte_cents !== null ? euros(p.acompte_cents) : "Aucun"],
    ["TVA", p.tva !== null ? `${String(p.tva).replace(".", ",")} %` : "Aucune"],
    ["Autres tarifs", String(p.autres_tarifs)],
    ["Packs", String(p.packs)],
  ];
  return (
    <Bloc id="reglages-prix" titre="Prix">
      <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-2 text-sm sm:grid-cols-5">
        {faits.map(([terme, valeur]) => (
          <div key={terme} className="min-w-0">
            <dt className="text-xs font-bold text-texte-discret">{terme}</dt>
            <dd className="m-0 font-semibold tabular-nums text-encre">{valeur}</dd>
          </div>
        ))}
      </dl>
      <p className="m-0">
        <Lien url={p.modifier} className={lien}>
          Régler le prix, les tarifs et les packs
        </Lien>
      </p>
    </Bloc>
  );
}

function BlocDetails({
  page,
  occupe,
  agir,
  refus,
  refusGabarit,
}: {
  page: PageReglages;
  occupe: boolean;
  agir: Agir;
  refus: string | null;
  refusGabarit: string | null;
}) {
  const c = page.champs;
  const [statut, setStatut] = useState(c.academy_status);
  const [mode, setMode] = useState(c.registration_mode);
  const [places, setPlaces] = useState(String(c.max_participants));
  const [drapeaux, setDrapeaux] = useState({
    requires_accommodation: c.requires_accommodation,
    share_participant_directory: c.share_participant_directory,
    documents_sent: c.documents_sent,
    expenses_received: c.expenses_received,
  });
  const [animateurs, setAnimateurs] = useState(c.facilitator_ids);
  const [acces, setAcces] = useState(c.access_contact_ids);
  const [checklist, setChecklist] = useState(c.checklist);
  const [note, setNote] = useState(c.coordinator_note);
  const [album, setAlbum] = useState(c.photo_album_url);
  const [bilan, setBilan] = useState(c.activity_feedback);
  const statutCourant = page.statuts.find((s) => s.cle === c.academy_status)?.libelle ?? c.academy_status;
  const { faits, total } = page.checklist_progression;

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    agir(
      {
        geste: "formation",
        champs: {
          academy_status: statut,
          registration_mode: mode,
          max_participants: places === "" ? 0 : Number(places),
          ...drapeaux,
          facilitator_ids: animateurs,
          access_contact_ids: acces,
          checklist,
          coordinator_note: note,
          photo_album_url: album,
          activity_feedback: bilan,
        },
      },
      MIS_A_JOUR,
      "reglages-details",
    );
  };

  const DRAPEAUX: [keyof typeof drapeaux, string][] = [
    ["requires_accommodation", "Hébergement requis"],
    ["share_participant_directory", "Partager l'annuaire des participants"],
    ["documents_sent", "Documents envoyés"],
    ["expenses_received", "Frais reçus"],
  ];

  return (
    <Bloc
      id="reglages-details"
      titre="Détails de la formation"
      enTete={
        <div className="flex flex-wrap items-center gap-2 text-xs">
          <span className="rounded-full bg-tuile-lavande px-2.5 py-0.5 font-semibold text-prune">
            <span className="sr-only">Statut : </span>
            {statutCourant}
          </span>
          {total > 0 && (
            <span className="rounded-full bg-encre/7 px-2.5 py-0.5 text-encre-douce">
              {faits}/{total} checklist
            </span>
          )}
          {page.gabarit && (
            <button
              type="button"
              aria-disabled={occupe}
              onClick={() => !occupe && agir({ geste: "gabarit" }, (r) => ((r as { applied?: boolean }).applied ? GABARIT_APPLIQUE : GABARIT_RIEN), "reglages-details")}
              className={`${bouton} border border-prune/20 bg-tuile-lavande text-sm text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`}
            >
              Appliquer le gabarit
            </button>
          )}
        </div>
      }
    >
      <Refus message={refusGabarit} />
      <form onSubmit={envoyer} className="flex flex-col gap-5">
        <div className="grid gap-3 sm:grid-cols-3">
          <label className={etiquette}>
            Statut
            <select value={statut} onChange={(e) => setStatut(e.target.value)} className={champ}>
              {page.statuts.map((s) => (
                <option key={s.cle} value={s.cle}>
                  {s.libelle}
                </option>
              ))}
            </select>
          </label>
          <label className={etiquette}>
            Inscription
            <select value={mode} onChange={(e) => setMode(e.target.value)} className={champ}>
              {page.modes.map((m) => (
                <option key={m.cle} value={m.cle}>
                  {m.libelle}
                </option>
              ))}
            </select>
          </label>
          <label className={etiquette}>
            Places
            <input
              type="number"
              min={0}
              inputMode="numeric"
              value={places}
              onChange={(e) => setPlaces(e.target.value)}
              aria-describedby="aide-places"
              className={champ}
            />
            <span id="aide-places" className={aide}>
              0 = illimité
            </span>
          </label>
        </div>

        <fieldset className="m-0 flex flex-wrap gap-x-6 gap-y-1 border-0 p-0">
          <legend className="sr-only">Suivi de la formation</legend>
          {DRAPEAUX.map(([cle, libelle]) => (
            <label key={cle} className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
              <input
                type="checkbox"
                checked={drapeaux[cle]}
                onChange={(e) => setDrapeaux((d) => ({ ...d, [cle]: e.target.checked }))}
                className={`h-5 w-5 accent-prune ${focus}`}
              />
              {libelle}
            </label>
          ))}
        </fieldset>

        <ChoixPersonnes
          titre="Animateurs"
          aideTexte="Les contacts du Réseau Academy. Un animateur qui a un compte My Semisto y voit l'activité et peut y déposer des documents."
          proposables={page.animateurs_proposables}
          choisis={animateurs}
          onChange={setAnimateurs}
        />
        <ChoixPersonnes
          titre="Accès My Semisto"
          aideTexte="Ces personnes voient l'activité dans My Semisto comme un participant (en plus des inscrits) : l'organisateur, le formateur…"
          proposables={page.acces_proposables}
          choisis={acces}
          onChange={setAcces}
        />

        <div className="grid gap-3 sm:grid-cols-2">
          <label className={etiquette}>
            Checklist
            <textarea rows={4} value={checklist} onChange={(e) => setChecklist(e.target.value)} aria-describedby="aide-checklist" className={`${zone} font-mono text-sm`} />
            <span id="aide-checklist" className={aide}>
              Une tâche par ligne
            </span>
          </label>
          <label className={etiquette}>
            Note du coordinateur
            <textarea rows={4} value={note} onChange={(e) => setNote(e.target.value)} className={zone} />
          </label>
          <label className={etiquette}>
            Album photo (URL)
            <input type="url" inputMode="url" placeholder="https://…" value={album} onChange={(e) => setAlbum(e.target.value)} className={champ} />
          </label>
          <label className={etiquette}>
            Bilan
            <textarea rows={2} value={bilan} onChange={(e) => setBilan(e.target.value)} className={zone} />
          </label>
        </div>

        <div>
          <button type="submit" aria-disabled={occupe} className={principal}>
            Enregistrer les détails
          </button>
        </div>
        <Refus message={refus} />
      </form>
    </Bloc>
  );
}

// Le sélecteur multi-personnes de la v1 (jetons + filtre) : les choisi·es en
// jetons qu'on retire, et un champ qui cherche parmi les personnes proposées.
// Rien ne part avant « Enregistrer les détails ».
const sansAccents = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
const VISIBLES = 8;

export function ChoixPersonnes({
  titre,
  aideTexte,
  proposables,
  choisis,
  onChange,
}: {
  titre: string;
  aideTexte: string;
  proposables: Personne[];
  choisis: number[];
  onChange: (ids: number[]) => void;
}) {
  const id = useId();
  const [texte, setTexte] = useState("");
  const [annonce, setAnnonce] = useState("");
  const champRef = useRef<HTMLInputElement>(null);
  const parId = useMemo(() => new Map(proposables.map((p) => [p.id, p])), [proposables]);
  const cherche = sansAccents(texte.trim());
  const trouves = cherche ? proposables.filter((p) => !choisis.includes(p.id) && sansAccents(p.nom).includes(cherche)) : [];

  // Vider puis remplir : la même phrase deux fois de suite se redit.
  const annoncerChoix = (m: string) => {
    setAnnonce("");
    window.setTimeout(() => setAnnonce(m), 50);
  };
  const ajouter = (p: Personne) => {
    onChange([...choisis, p.id]);
    setTexte("");
    setAnnonce(`${p.nom} ajouté·e.`);
    champRef.current?.focus();
  };
  const retirer = (pid: number) => {
    onChange(choisis.filter((x) => x !== pid));
    setAnnonce(`${parId.get(pid)?.nom ?? "Personne"} retiré·e.`);
    champRef.current?.focus();
  };

  return (
    <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0" aria-describedby={`${id}-aide`}>
      <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">{titre}</legend>
      {choisis.length > 0 ? (
        <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
          {choisis.map((pid) => {
            const nom = parId.get(pid)?.nom ?? `Contact ${pid}`;
            return (
              <li key={pid} className="inline-flex max-w-full items-center gap-1 rounded-full bg-tuile-lavande pl-3 text-sm text-encre">
                <span className="min-w-0 [overflow-wrap:anywhere]">{nom}</span>
                <button
                  type="button"
                  onClick={() => retirer(pid)}
                  aria-label={`Retirer ${nom}`}
                  className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full text-texte-discret hover:text-alerte ${focus}`}
                >
                  <span aria-hidden="true">×</span>
                </button>
              </li>
            );
          })}
        </ul>
      ) : (
        <p className="m-0 text-sm text-texte-discret">Personne pour l'instant.</p>
      )}
      <label className={etiquette}>
        <span className="sr-only">{titre} : </span>Ajouter quelqu'un
        <input
          ref={champRef}
          type="search"
          value={texte}
          onChange={(e) => setTexte(e.target.value)}
          onKeyDown={(e) => {
            // Un premier Échap vide la recherche et s'arrête là : il ne doit pas
            // refermer le formulaire qui porte le choix (ex. corriger une sous-tâche).
            if (e.key === "Escape" && texte) {
              e.preventDefault();
              e.stopPropagation();
              setTexte("");
              return;
            }
            if (e.key === "Enter") {
              e.preventDefault();
              if (!cherche) return;
              if (trouves.length === 1 && trouves[0]) ajouter(trouves[0]);
              else annoncerChoix(trouves.length === 0 ? "Personne ne correspond." : `${trouves.length} personnes correspondent : choisis dans la liste.`);
            }
          }}
          placeholder="Tape un nom"
          autoComplete="off"
          className={`${champ} sm:max-w-md`}
        />
      </label>
      {cherche && (
        <div className="flex flex-col gap-1">
          {trouves.length === 0 ? (
            <p className="m-0 text-sm text-texte-discret">Personne ne correspond.</p>
          ) : (
            <ul aria-label={`Résultats pour ${titre}`} className="m-0 flex list-none flex-wrap gap-2 p-0">
              {trouves.slice(0, VISIBLES).map((p) => (
                <li key={p.id}>
                  <button
                    type="button"
                    onClick={() => ajouter(p)}
                    aria-label={`Ajouter ${p.nom}`}
                    className={`${bouton} border border-dashed border-encre/20 bg-white text-sm font-semibold text-encre`}
                  >
                    + {p.nom}
                  </button>
                </li>
              ))}
            </ul>
          )}
          {trouves.length > VISIBLES && <p className={aide}>{trouves.length - VISIBLES} autres : précise la recherche.</p>}
        </div>
      )}
      <p id={`${id}-aide`} className={aide}>
        {aideTexte}
      </p>
      <p role="status" className="sr-only">
        {annonce}
      </p>
    </fieldset>
  );
}

function BlocSuppression({ page, occupe, agir, refus }: { page: PageReglages; occupe: boolean; agir: Agir; refus: string | null }) {
  const s = page.suppression;
  const nom = page.champs.nom;
  const [confirmer, setConfirmer] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (confirmer) question.current?.focus();
  }, [confirmer]);

  return (
    <section aria-labelledby="reglages-supprimer" className={`${carte} flex flex-col gap-3 border border-alerte/20`}>
      <h2 id="reglages-supprimer" tabIndex={-1} className="m-0 text-lg font-bold text-encre outline-none">
        Supprimer la session
      </h2>
      <p className="m-0 text-sm text-texte-discret">
        Pour une session créée en double ou par erreur. Elle part à la corbeille du hub, d'où un admin peut la restaurer pendant {s.jours} jours.
      </p>
      {!s.admin ? (
        <p className="m-0 text-sm text-encre-douce">Seul·e un·e admin du hub peut supprimer une session.</p>
      ) : !s.possible ? (
        <p className="m-0 text-sm font-semibold text-encre">
          Cette session a {s.inscrits} {s.inscrits > 1 ? "inscrit·es" : "inscrit·e"} : elle ne peut pas être supprimée. Passe son statut à « Annulée » à la place.
        </p>
      ) : confirmer ? (
        <div className="flex flex-col gap-3 rounded-xl bg-tuile-rose p-4">
          <p ref={question} tabIndex={-1} className="m-0 text-sm font-semibold text-ton-erreur outline-none">
            Supprimer « {nom} » ? La session, ses séances, ses tâches et ses documents quittent My Semisto pour toute l'équipe. Un admin pourra la restaurer depuis
            l'Adminland pendant {s.jours} jours, puis elle sera supprimée pour de bon.
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={occupe}
              onClick={() => !occupe && agir({ geste: "supprimer" }, "", "reglages-supprimer")}
              className={`${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:cursor-wait aria-disabled:opacity-70`}
            >
              Oui, supprimer la session
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirmer(false);
                requestAnimationFrame(() => declencheur.current?.focus());
              }}
              className={secondaire}
            >
              Annuler
            </button>
          </div>
          <Refus message={refus} />
        </div>
      ) : (
        <div>
          <button ref={declencheur} type="button" onClick={() => setConfirmer(true)} className={`${bouton} border-2 border-alerte bg-white text-alerte`}>
            Supprimer la session
          </button>
        </div>
      )}
    </section>
  );
}
