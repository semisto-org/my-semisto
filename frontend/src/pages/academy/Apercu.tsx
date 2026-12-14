import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode, type RefObject } from "react";
import { Link, useLocation, useNavigate, useParams } from "react-router";
import { useApercu, type PageApercu, type SeanceApercu } from "../../api/academyApercu";
import { useGesteReglages, type GesteReglages } from "../../api/academyReglages";
import { ApiError } from "../../api/client";
import { FUSEAU } from "../../lib/dates";
import { dates, EnteteSession, Lien } from "./EnteteSession";
import { FilSession } from "./Presences";
import { ChoixPersonnes, messageEchec } from "./Reglages";

// L'onglet « Aperçu » d'une session, d'après l'écran v1 `/participant_lists/:id/overview` :
// ce qui partira tout seul, la note du coordinateur, les séances (annulées
// barrées) et la fiche de la session, chaque ligne modifiable sur place. Les
// écritures passent par les portes des Réglages : PATCH /projects/:id (nom,
// dates) et PATCH /projects/:id/training (le reste). Une séance s'ajoute et
// se modifie dans l'écran v2 des séances (`/academy/sessions/:id/seances/…`),
// d'où l'on revient ici avec une annonce ; qui ne fait que lire l'ouvre dans la fiche de l'agenda (`/events/:id`).
// Rien ne s'enregistre au changement d'un champ : « Enregistrer » le fait.
// Pas de texte d'intro sur les pages Academy.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold no-underline ${focus}`;
const principal = `${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaire = `${bouton} border border-encre/20 bg-white text-encre`;
const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`;
const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
const modifier = `inline-flex min-h-11 flex-none items-center rounded-full px-2 text-sm font-bold text-prune underline ${focus}`;
const titreSection = "m-0 flex items-baseline gap-2 text-[19px] font-black text-encre";

// Le message de la v1 après une écriture de la fiche (`flash.academio_activities.updated`).
const MIS_A_JOUR = "Activité mise à jour.";
const NON_RENSEIGNE = "Non renseigné";

export function Apercu() {
  const { id } = useParams();
  const page = useApercu(id);
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-[1280px] flex-col gap-6 pb-10">
      <FilSession id={id} nom={page.data?.entete.session.nom} page="Aperçu" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de l'aperçu…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger l'aperçu.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <EnteteSession entete={page.data.entete} actif="overview" />
          <Contenu page={page.data} />
        </>
      )}
    </div>
  );
}

// Un geste de la page : la ligne (ou la note) qui agit, ce qu'on envoie.
type Agir = (cle: string, g: GesteReglages, apres: () => void) => void;

function Contenu({ page }: { page: PageApercu }) {
  const geste = useGesteReglages(page.projet_id);
  const [annonce, setAnnonce] = useState("");
  const [erreur, setErreur] = useState<{ cle: string; message: string } | null>(null);
  const minuteur = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(minuteur.current), []);
  // De retour d'une séance (ajoutée, modifiée, supprimée) : l'annonce est dite,
  // et le focus va au titre « Séances », jamais au corps de la page.
  // L'annonce se lit UNE fois puis s'efface de l'historique : un rechargement
  // ou un retour arrière ne la redit pas.
  const location = useLocation();
  const navigate = useNavigate();
  const retour = (location.state as { annonce?: string } | null)?.annonce;
  const titreSeances = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (!retour) return;
    setAnnonce(retour);
    titreSeances.current?.focus();
    navigate(location.pathname + location.search, { replace: true, state: null });
  }, [retour, navigate, location.pathname, location.search]);

  const agir: Agir = (cle, g, apres) => {
    if (geste.isPending) return;
    setErreur(null);
    geste.mutate(g, {
      onSuccess: () => {
        // Vider puis remplir : la même phrase deux fois de suite se redit.
        setAnnonce("");
        clearTimeout(minuteur.current);
        minuteur.current = setTimeout(() => setAnnonce(MIS_A_JOUR), 50);
        apres();
      },
      onError: (e) => setErreur({ cle, message: messageEchec(e, g) }),
    });
  };
  const outils = { agir, occupe: geste.isPending, refus: (cle: string) => (erreur?.cle === cle ? erreur.message : null), oublier: () => setErreur(null) };

  return (
    <>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <EmailsAuto page={page} />
      <div className="grid gap-8 lg:grid-cols-[minmax(0,1fr)_22rem]">
        <div className="flex min-w-0 flex-col gap-8">
          <Note page={page} outils={outils} />
          <Seances page={page} titre={titreSeances} />
        </div>
        <Fiche page={page} outils={outils} />
      </div>
    </>
  );
}

type Outils = { agir: Agir; occupe: boolean; refus: (cle: string) => string | null; oublier: () => void };

const jourCourt = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));

function EmailsAuto({ page }: { page: PageApercu }) {
  const e = page.emails_auto;
  return (
    <div className="flex flex-wrap items-center gap-2 text-sm text-texte-discret" data-testid="emails-auto">
      <span className="font-bold text-encre-douce">Partira tout seul :</span>
      {e.prevus.length ? (
        e.prevus.map((m) => (
          <span key={`${m.genre}-${m.date}`} className="rounded-md border border-dashed border-encre/20 px-2 py-0.5 text-xs">
            {m.libelle} · {jourCourt(m.date)}
          </span>
        ))
      ) : (
        <span>Aucun e-mail automatique prévu pour l'instant.</span>
      )}
      <Lien url={e.url} className={`ml-auto inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
        Voir les e-mails
      </Lien>
    </div>
  );
}

function Refus({ message }: { message: string | null }) {
  if (!message) return null;
  return (
    <p role="alert" className="m-0 w-full text-sm font-semibold text-ton-erreur">
      {message}
    </p>
  );
}

// Les boutons d'un petit formulaire : « Enregistrer » reste un vrai bouton
// pendant l'envoi (le focus ne tombe pas), signalé occupé.
function Boutons({ occupe, annuler }: { occupe: boolean; annuler: () => void }) {
  return (
    <div className="flex flex-wrap gap-2">
      <button type="submit" aria-disabled={occupe || undefined} className={principal}>
        {occupe ? "Enregistrement…" : "Enregistrer"}
      </button>
      <button type="button" onClick={annuler} className={secondaire}>
        Annuler
      </button>
    </div>
  );
}

// ── La note du coordinateur ─────────────────────────────────────────────────

function Note({ page, outils }: { page: PageApercu; outils: Outils }) {
  const [ouvert, setOuvert] = useState(false);
  const [texte, setTexte] = useState(page.note);
  const bascule = useRef<HTMLButtonElement>(null);
  const zone = useRef<HTMLTextAreaElement>(null);
  const idForm = useId();

  useEffect(() => {
    if (ouvert) zone.current?.focus();
  }, [ouvert]);

  const fermer = () => {
    setOuvert(false);
    outils.oublier();
    requestAnimationFrame(() => bascule.current?.focus());
  };
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (outils.occupe) return;
    outils.agir("note", { geste: "formation", champs: { coordinator_note: texte } }, fermer);
  };

  return (
    <section aria-labelledby="note-titre" data-testid="note">
      <div className="flex items-center justify-between gap-3">
        <h2 id="note-titre" className={titreSection}>
          Note du coordinateur
        </h2>
        {!page.lecture && (
          <button
            ref={bascule}
            type="button"
            aria-expanded={ouvert}
            aria-controls={idForm}
            onClick={() => {
              if (ouvert) fermer();
              else {
                setTexte(page.note);
                setOuvert(true);
              }
            }}
            className={modifier}
          >
            Modifier{" "}
            <span className="sr-only">la note</span>
          </button>
        )}
      </div>
      {page.note ? (
        <p className="m-0 mt-2 whitespace-pre-line rounded-xl bg-tuile-ble px-4 py-3 text-sm text-encre ring-1 ring-inset ring-ton-attention/20/60 [overflow-wrap:anywhere]">{page.note}</p>
      ) : (
        <p className="m-0 mt-2 text-sm text-texte-discret">Aucune note pour l'instant. Une ligne pour l'équipe : ce qu'il ne faut pas oublier.</p>
      )}
      {ouvert && (
        <form id={idForm} onSubmit={envoyer} className="mt-3 flex flex-col gap-2">
          <label className={etiquette}>
            Note du coordinateur
            <textarea
              ref={zone}
              value={texte}
              onChange={(e) => setTexte(e.target.value)}
              rows={3}
              placeholder="Ce qu'il ne faut pas oublier pour cette session…"
              className={`${champ} py-2`}
            />
          </label>
          <Refus message={outils.refus("note")} />
          <Boutons occupe={outils.occupe} annuler={fermer} />
        </form>
      )}
    </section>
  );
}

// ── Les séances ─────────────────────────────────────────────────────────────

const dateSeance = (iso: string) => {
  const t = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: FUSEAU }).format(new Date(iso));
  return t.charAt(0).toUpperCase() + t.slice(1);
};
const heure = (iso: string) => new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: FUSEAU }).format(new Date(iso));

function Seances({ page, titre }: { page: PageApercu; titre: RefObject<HTMLHeadingElement | null> }) {
  return (
    <section aria-labelledby="seances-titre" className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 ref={titre} tabIndex={-1} id="seances-titre" className={`${titreSection} outline-none`}>
          Séances <span className="text-sm font-bold text-texte-discret">{page.seances.length}</span>
        </h2>
        {page.ajouter_seance && (
          <Lien url={page.ajouter_seance} className={secondaire}>
            Ajouter une séance
          </Lien>
        )}
      </div>
      {page.seances.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Aucune séance pour l'instant. Une séance est une date du Calendrier du projet.</p>
      ) : (
        <ul className={`${carte} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
          {page.seances.map((s) => (
            <li key={s.id}>
              <LigneSeance s={s} />
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function LigneSeance({ s }: { s: SeanceApercu }) {
  return (
    <Lien url={s.url} data-testid="seance" className={`flex min-h-11 items-center justify-between gap-3 px-4 py-3 text-sm text-encre no-underline hover:bg-survol-liste ${focus}`}>
      <span className="min-w-0">
        <span className={`block font-bold [overflow-wrap:anywhere] ${s.annulee ? "text-texte-discret line-through" : ""}`}>{s.titre}</span>
        {s.lieu && <span className="block text-xs text-texte-discret [overflow-wrap:anywhere]">{s.lieu}</span>}
        {s.point_rdv && <span className="block text-xs text-texte-discret [overflow-wrap:anywhere]">{s.point_rdv}</span>}
        {s.annulee ? (
          <span className="mt-0.5 inline-block rounded-full bg-tuile-rose px-2 py-0.5 text-xs font-bold text-ton-erreur">Annulée</span>
        ) : (
          s.logistique && <span className="mt-0.5 inline-block rounded-full bg-feuille-50 px-2 py-0.5 text-xs font-bold text-feuille-700">Logistique</span>
        )}
      </span>
      <span className="flex-none text-right">
        <span className="block text-xs font-bold text-prune">{dateSeance(s.debut)}</span>
        {!s.journee && <span className="block text-xs text-texte-discret">{heure(s.debut)}</span>}
      </span>
    </Lien>
  );
}

// ── La fiche ────────────────────────────────────────────────────────────────

type Ligne = { cle: string; libelle: string; valeur: ReactNode };

function Fiche({ page, outils }: { page: PageApercu; outils: Outils }) {
  const f = page.fiche;
  const [ouverte, setOuverte] = useState<string | null>(null);
  const lignes: Ligne[] = [
    { cle: "nom", libelle: "Nom", valeur: f.nom },
    { cle: "dates", libelle: "Dates", valeur: dates(f.du, f.au) ?? NON_RENSEIGNE },
    {
      cle: "type",
      libelle: "Activité",
      valeur: f.type ? (
        <span className="inline-flex items-center gap-1.5">
          <span aria-hidden="true" className="inline-block h-2 w-2 flex-none rounded-full" style={{ background: f.type.couleur ?? "var(--color-pole-academy)" }} />
          {f.type.nom}
        </span>
      ) : (
        NON_RENSEIGNE
      ),
    },
    { cle: "lieu", libelle: "Lieu", valeur: f.lieu?.nom ?? NON_RENSEIGNE },
    { cle: "places", libelle: "Places", valeur: f.places > 0 ? String(f.places) : "Sans limite" },
    { cle: "inscriptions", libelle: "Inscriptions", valeur: f.mode_libelle },
    { cle: "statut", libelle: "Statut", valeur: f.statut_libelle },
    { cle: "formateurs", libelle: "Formateur·rices", valeur: f.formateurs.length ? f.formateurs.map((p) => p.nom).join(", ") : NON_RENSEIGNE },
  ];

  return (
    <aside aria-labelledby="fiche-titre" className="min-w-0" data-testid="fiche">
      <h2 id="fiche-titre" className={titreSection}>
        La fiche
      </h2>
      <dl className={`${carte} m-0 mt-3 px-4`}>
        {lignes.map((l) => (
          <LigneFiche
            key={l.cle}
            ligne={l}
            page={page}
            outils={outils}
            ouverte={ouverte === l.cle}
            ouvrir={() => {
              outils.oublier();
              setOuverte(l.cle);
            }}
            fermer={() => setOuverte(null)}
          />
        ))}
      </dl>
      {page.entete.reglages && (
        <p className="m-0 mt-2 text-sm">
          <Link to={page.entete.reglages.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Prix, packs, accès et checklist : dans les Réglages.
          </Link>
        </p>
      )}
    </aside>
  );
}

function LigneFiche({
  ligne,
  page,
  outils,
  ouverte,
  ouvrir,
  fermer,
}: {
  ligne: Ligne;
  page: PageApercu;
  outils: Outils;
  ouverte: boolean;
  ouvrir: () => void;
  fermer: () => void;
}) {
  const bascule = useRef<HTMLButtonElement>(null);
  const idForm = useId();
  const rendreFocus = () => {
    fermer();
    outils.oublier();
    requestAnimationFrame(() => bascule.current?.focus());
  };

  return (
    // dl > div ne porte que dt et dd : le bouton et le formulaire vivent dans le dd.
    <div className="border-b border-encre/7 py-3 last:border-0" data-testid={`fiche-${ligne.cle}`}>
      <dt className="text-xs font-bold uppercase tracking-[0.08em] text-texte-discret">{ligne.libelle}</dt>
      <dd className="m-0 mt-0.5">
        <div className="flex items-start justify-between gap-3">
          <span className="min-w-0 text-sm text-encre [overflow-wrap:anywhere]">{ligne.valeur}</span>
          {!page.lecture && page.formulaire && (
            <button
              ref={bascule}
              type="button"
              aria-expanded={ouverte}
              aria-controls={idForm}
              onClick={() => (ouverte ? rendreFocus() : ouvrir())}
              className={`${modifier} -my-2.5`}
            >
              Modifier{" "}
              <span className="sr-only">{`: ${ligne.libelle}`}</span>
            </button>
          )}
        </div>
        {ouverte && page.formulaire && (
          <FormulaireLigne id={idForm} cle={ligne.cle} libelle={ligne.libelle} page={page} outils={outils} annuler={rendreFocus} />
        )}
      </dd>
    </div>
  );
}

function FormulaireLigne({
  id,
  cle,
  libelle,
  page,
  outils,
  annuler,
}: {
  id: string;
  cle: string;
  libelle: string;
  page: PageApercu;
  outils: Outils;
  annuler: () => void;
}) {
  const f = page.fiche;
  const fo = page.formulaire!;
  const [nom, setNom] = useState(f.nom);
  const [du, setDu] = useState(f.du ?? "");
  const [au, setAu] = useState(f.au ?? "");
  const [type, setType] = useState(f.type ? String(f.type.id) : "");
  const [lieu, setLieu] = useState(f.lieu ? String(f.lieu.id) : "");
  const [places, setPlaces] = useState(String(f.places));
  const [mode, setMode] = useState(f.mode);
  const [statut, setStatut] = useState(f.statut);
  const [formateurs, setFormateurs] = useState(f.formateurs.map((p) => p.id));
  const [vide, setVide] = useState(false);
  // « Places » est un champ texte au clavier numérique, et non `type="number"` :
  // en fr-BE, un nombre tapé « 12,5 » y devient 125 sans rien dire.
  const [placesInvalides, setPlacesInvalides] = useState(false);
  const premier = useRef<HTMLElement | null>(null);
  const aide = useId();

  useEffect(() => {
    (premier.current ?? document.getElementById(id)?.querySelector<HTMLElement>("input, select, textarea"))?.focus();
  }, [id]);

  const geste = (): GesteReglages | null => {
    switch (cle) {
      case "nom":
        return { geste: "session", champs: { name: nom.trim() } };
      case "dates":
        return { geste: "session", champs: { starts_on: du, ends_on: au } };
      case "type":
        return { geste: "formation", champs: { training_type_id: type ? Number(type) : null } };
      case "lieu":
        return { geste: "formation", champs: { training_location_id: lieu ? Number(lieu) : null } };
      case "places":
        return { geste: "formation", champs: { max_participants: Number(places.trim() || 0) } };
      case "inscriptions":
        return { geste: "formation", champs: { registration_mode: mode } };
      case "statut":
        return { geste: "formation", champs: { academy_status: statut } };
      case "formateurs":
        return { geste: "formation", champs: { facilitator_ids: formateurs } };
      default:
        return null;
    }
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (outils.occupe) return;
    // Vide vaut 0 (sans limite), comme en v1 ; seul un nombre non entier est refusé.
    if (cle === "places" && !/^\d*$/.test(places.trim())) {
      setPlacesInvalides(true);
      premier.current?.focus();
      return;
    }
    if (cle === "nom" && !nom.trim()) {
      setVide(true);
      premier.current?.focus();
      return;
    }
    const g = geste();
    if (g) outils.agir(cle, g, annuler);
  };

  const choix = (valeur: string, changer: (v: string) => void, options: { valeur: string; libelle: string }[], aucun?: boolean) => (
    <label className={etiquette}>
      {libelle}
      <select ref={(n) => void (premier.current = n)} value={valeur} onChange={(e) => changer(e.target.value)} className={champ}>
        {aucun && <option value="">Aucun</option>}
        {options.map((o) => (
          <option key={o.valeur} value={o.valeur}>
            {o.libelle}
          </option>
        ))}
      </select>
    </label>
  );

  return (
    <form id={id} onSubmit={envoyer} noValidate className="mt-3 flex flex-col gap-3" aria-label={`Modifier : ${libelle}`}>
      {cle === "nom" && (
        <div className={etiquette}>
          <label htmlFor={`${id}-nom`}>Nom</label>
          <input
            id={`${id}-nom`}
            ref={(n) => void (premier.current = n)}
            value={nom}
            onChange={(e) => {
              setNom(e.target.value);
              setVide(false);
            }}
            required
            aria-invalid={vide || undefined}
            aria-describedby={vide ? `${id}-vide` : undefined}
            className={champ}
          />
          {vide && (
            <span id={`${id}-vide`} className="font-semibold text-ton-erreur">
              Donne un nom à la session.
            </span>
          )}
        </div>
      )}
      {cle === "dates" && (
        <div className="grid grid-cols-1 gap-2 min-[360px]:grid-cols-2">
          <label className={etiquette}>
            Début
            <input ref={(n) => void (premier.current = n)} type="date" value={du} onChange={(e) => setDu(e.target.value)} className={champ} />
          </label>
          <label className={etiquette}>
            Fin
            <input type="date" value={au} onChange={(e) => setAu(e.target.value)} className={champ} />
          </label>
        </div>
      )}
      {cle === "type" && choix(type, setType, fo.types.map((t) => ({ valeur: String(t.id), libelle: t.nom })), true)}
      {cle === "lieu" && choix(lieu, setLieu, fo.lieux.map((l) => ({ valeur: String(l.id), libelle: l.nom })), true)}
      {cle === "places" && (
        <div className={etiquette}>
          <label htmlFor={`${id}-places`}>Places</label>
          <input
            id={`${id}-places`}
            ref={(n) => void (premier.current = n)}
            type="text"
            inputMode="numeric"
            autoComplete="off"
            value={places}
            onChange={(e) => {
              setPlaces(e.target.value);
              setPlacesInvalides(false);
            }}
            aria-invalid={placesInvalides || undefined}
            aria-describedby={placesInvalides ? `${aide} ${id}-places-erreur` : aide}
            className={`${champ} max-w-[8rem]`}
          />
          <span id={aide} className="font-normal text-texte-discret">
            0 = sans limite (ou la somme des quotas des tarifs).
          </span>
          {placesInvalides && (
            <span id={`${id}-places-erreur`} className="font-semibold text-ton-erreur">
              Écris un nombre entier de places, sans virgule.
            </span>
          )}
        </div>
      )}
      {cle === "inscriptions" && choix(mode, setMode, fo.modes.map((m) => ({ valeur: m.cle, libelle: m.libelle })))}
      {cle === "statut" && choix(statut, setStatut, fo.statuts.map((s) => ({ valeur: s.cle, libelle: s.libelle })))}
      {cle === "formateurs" && (
        <ChoixPersonnes
          titre="Formateur·rices"
          aideTexte="Les contacts du Réseau Academy. Un animateur qui a un compte My Semisto y voit l'activité et peut y déposer des documents."
          proposables={fo.formateurs_proposables}
          choisis={formateurs}
          onChange={setFormateurs}
        />
      )}
      <Refus message={outils.refus(cle)} />
      <Boutons occupe={outils.occupe} annuler={annuler} />
    </form>
  );
}
