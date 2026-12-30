import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useLocation, useNavigate, useParams } from "react-router";
import { useApercu, type PageApercu } from "../../api/academyApercu";
import { useGesteReglages, type GesteReglages } from "../../api/academyReglages";
import { ApiError } from "../../api/client";
import { Card } from "../../ui/Card";
import { CardHead, homeCard } from "../accueil/parts";
import { dates, EnteteSession, euros, Lien } from "./EnteteSession";
import { RemainingCard } from "./overview/RemainingCard";
import { SeancesCard } from "./overview/SeancesCard";
import { EmailsCard, Gauges } from "./overview/Side";
import { FilSession } from "./Presences";
import { ChoixPersonnes, messageEchec } from "./Reglages";

// « Vue d'ensemble » d'une session (maquette du 2026-12-30) : ce qu'il reste à faire pour l'étape en cours, les
// prochaines séances, les deux jauges, les infos pratiques et les e-mails qui partiront seuls. « Modifier » ouvre la
// fiche ligne à ligne et la note, écrites par les portes des Réglages : PATCH /projects/:id (nom, dates) et PATCH
// /projects/:id/training (le reste). Une séance s'ajoute et se modifie dans son écran (`/academy/sessions/:id/classes/…`),
// d'où l'on revient ici avec une annonce ; qui ne fait que lire l'ouvre dans la fiche de l'agenda (`/events/:id`).
// Rien ne s'enregistre au changement d'un champ : « Enregistrer » le fait.
// Pas de texte d'intro sur les pages Academy.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const principal = `${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaire = `${bouton} border border-encre/20 bg-white text-encre`;
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`;
const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
const modifier = `inline-flex min-h-11 flex-none items-center rounded-full px-2 text-sm font-bold text-prune underline ${focus}`;

// Le message de la v1 après une écriture de la fiche (`flash.academio_activities.updated`).
const MIS_A_JOUR = "Activité mise à jour.";
const NON_RENSEIGNE = "Non renseigné";

export function Apercu() {
  const { id } = useParams();
  const page = useApercu(id);
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <FilSession id={id} nom={page.data?.entete.session.nom} page="Vue d'ensemble" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la session…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger la session.</p>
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
  const titreSeances = useRef<HTMLSpanElement>(null);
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
      {/* On a phone, one column with the gauges first; the two columns dissolve (`contents`). */}
      <div className="flex flex-col gap-4 lg:grid lg:grid-cols-[minmax(0,1.75fr)_minmax(0,1fr)] lg:items-start lg:gap-5">
        <div className="contents lg:flex lg:min-w-0 lg:flex-col lg:gap-5">
          {!page.lecture && <RemainingCard lines={page.remaining} otherTasks={page.other_tasks} tasksUrl={page.entete.onglets.find((o) => o.cle === "tasks")?.url} />}
          <SeancesCard seances={page.seances} addUrl={page.ajouter_seance} programTo={`/academy/sessions/${page.id}/program`} heading={titreSeances} />
        </div>
        <div className="contents lg:flex lg:min-w-0 lg:flex-col lg:gap-5">
          <Gauges page={page} />
          <Infos page={page} outils={outils} />
          <EmailsCard emails={page.emails_auto} />
        </div>
      </div>
    </>
  );
}

type Outils = { agir: Agir; occupe: boolean; refus: (cle: string) => string | null; oublier: () => void };

function Refus({ message }: { message: string | null }) {
  if (!message) return null;
  return (
    <p role="alert" className="m-0 w-full text-sm font-semibold text-alerte">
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
    <section aria-labelledby="note-titre" data-testid="note" className="border-t border-encre/7 py-3">
      <div className="flex items-center justify-between gap-3">
        <h3 id="note-titre" className="m-0 text-xs font-bold uppercase tracking-[0.08em] text-texte-discret">
          Note du coordinateur
        </h3>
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
        <p className="m-0 mt-2 whitespace-pre-line rounded-xl bg-tuile-ble px-4 py-3 text-sm text-encre ring-1 ring-inset ring-ton-attention/20 [overflow-wrap:anywhere]">{page.note}</p>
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

// ── Les infos pratiques ─────────────────────────────────────────────────────

function Infos({ page, outils }: { page: PageApercu; outils: Outils }) {
  const [edition, setEdition] = useState(false);
  const f = page.fiche;
  const salons = page.entete.session.salons ?? [];
  const prix = page.price;
  const lignes: { libelle: string; valeur: ReactNode; seulementMobile?: boolean }[] = [
    { libelle: "Activité", valeur: page.entete.session.type ? <Lien url={page.entete.session.type.url} className={`text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-encre ${focus}`}>{page.entete.session.type.nom}</Lien> : (f.type?.nom ?? NON_RENSEIGNE) },
    { libelle: "Prix", valeur: prix ? `${euros(prix.cents)}${prix.deposit_cents ? `, acompte ${euros(prix.deposit_cents)}` : ""}` : "Pas encore fixé" },
    { libelle: "Inscriptions", valeur: f.mode_libelle },
    ...(page.note ? [{ libelle: "Note", valeur: <span className="whitespace-pre-line">{page.note}</span> }] : []),
    ...salons.map((salon) => ({
      libelle: "Salon",
      seulementMobile: true,
      valeur: (
        <Lien url={salon.url} className={`text-prune underline underline-offset-2 ${focus}`}>
          {salon.nom}
        </Lien>
      ),
    })),
  ];
  return (
    <Card className={homeCard} aria-labelledby="infos-titre" data-testid="infos">
      <CardHead id="infos-titre" title="Infos pratiques">
        {!page.lecture && (
          <button
            type="button"
            aria-expanded={edition}
            onClick={() => {
              outils.oublier();
              setEdition((x) => !x);
            }}
            className={`inline-flex min-h-11 cursor-pointer items-center border-0 bg-transparent p-0 text-courant font-bold text-prune underline underline-offset-2 hover:text-encre md:min-h-8 ${focus}`}
          >
            {edition ? "Terminer" : "Modifier"} <span className="sr-only">les infos pratiques</span>
          </button>
        )}
      </CardHead>
      {edition ? (
        <>
          <Fiche page={page} outils={outils} />
          <Note page={page} outils={outils} />
          {page.entete.reglages && (
            <p className="m-0 text-courant">
              <Link to={page.entete.reglages.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                Prix, packs, accès et checklist : dans les Réglages.
              </Link>
            </p>
          )}
        </>
      ) : (
        <dl className="m-0 mb-2 flex flex-col gap-2.5 text-courant">
          {lignes.map((l) => (
            <div key={`${l.libelle}-${l.seulementMobile ? "m" : ""}`} className={`grid grid-cols-[6.5rem_minmax(0,1fr)] ${l.seulementMobile ? "md:hidden" : ""}`}>
              <dt className="text-texte-discret">{l.libelle}</dt>
              <dd className="m-0 font-bold text-encre [overflow-wrap:anywhere]">{l.valeur}</dd>
            </div>
          ))}
        </dl>
      )}
    </Card>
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
    <dl className="m-0 border-t border-encre/10" data-testid="fiche">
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
            <span id={`${id}-vide`} className="font-semibold text-alerte">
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
            <span id={`${id}-places-erreur`} className="font-semibold text-alerte">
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
