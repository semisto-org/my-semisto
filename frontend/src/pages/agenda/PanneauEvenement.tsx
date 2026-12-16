import { createContext, useContext, useId, useRef, useState, type MouseEvent } from "react";
import { Link } from "react-router";
import type { Evenement } from "../../api/agenda";
import { useMe } from "../../api/me";
import { useDeleteMeeting, useMeeting, type AgendaPoint, type MeetingPage } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { dateLongue, heure, jourDe } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { AvatarStack } from "../../ui/Avatar";
import { classesBouton, ContenuBouton } from "../../ui/Button";
import { ModaleConfirmation } from "../../ui/ModaleConfirmation";
import { CarteLieu } from "./CarteLieu";
import { lieuAVisiter, lienItineraireTexte } from "../../lib/itineraire";
import { PoleChip, poleFromKey } from "../../ui/PoleChip";
import { Skeleton } from "../../ui/Retours";
import { Tiroir } from "../../ui/Tiroir";

// #381 : un clic (ou Entrée) sur un événement de l'Agenda l'ouvre dans un panneau, sans quitter la semaine.
// Le panneau lit LA PAGE de l'événement (GET /my/meetings/:id) : il ne montre jamais rien que la page ne
// montre pas à la même personne. Un événement sans page (séance vitrine Academy) garde son lien. Le lieu de
// formation du projet, quand il a des coordonnées, s'y montre sur une petite carte (CarteLieu).

// What opened the panel travels with the event: the focus goes back to it on close (Safari and Firefox on macOS do
// not focus a link on a mouse click, so the active element is not enough).
type Ouvrir = (e: Evenement, origine: HTMLElement | null) => void;
const ContexteOuvrir = createContext<Ouvrir | null>(null);
export const FournisseurPanneau = ContexteOuvrir.Provider;

// The click handler of an event link: a plain click (or Enter) opens the panel, a modified click (new tab) keeps
// the link. Undefined outside the Agenda, or for an event without a page.
export function useClicPanneau() {
  const ouvrir = useContext(ContexteOuvrir);
  return (e: Evenement) => {
    if (!ouvrir || !e.openable) return undefined;
    return (clic: MouseEvent<HTMLElement>) => {
      if (clic.button !== 0 || clic.metaKey || clic.ctrlKey || clic.shiftKey || clic.altKey) return;
      clic.preventDefault();
      ouvrir(e, clic.currentTarget);
    };
  };
}

type Scope = "this" | "following" | "all";

const LIGNE = "flex flex-col gap-0.5";
// The sur-titre role of DESIGN.md (11 px, 900, capitals, letter-spaced).
export const ETIQUETTE = "text-sur-titre font-black uppercase tracking-sur-titre text-texte-discret";
// 44 px targets on a phone (the kit button is 38 px).
const CIBLE = "max-md:h-11";

// « mardi 15 décembre, 14:00 à 16:30 »: the hours as the grid and the mockup write them (the event page says
// « 14 h 00 », its own format, left as it is). Weekdays stay lowercase in French.
function quand(e: Evenement): string {
  const jour = dateLongue(e.starts_at);
  if (e.all_day) return e.ends_at && jourDe(e.ends_at) > jourDe(e.starts_at) ? `${jour} au ${dateLongue(e.ends_at)}` : `${jour}, toute la journée`;
  return e.ends_at ? `${jour}, ${heure(e.starts_at)} à ${heure(e.ends_at)}` : `${jour}, ${heure(e.starts_at)}`;
}

export function PanneauEvenement({
  e,
  origine,
  nomDuHub,
  libelleDuPole,
  onFermer,
  onSupprime,
}: {
  e: Evenement;
  origine: HTMLElement | null;
  nomDuHub: (id: number) => string | null;
  libelleDuPole: (cle: string) => string | undefined;
  onFermer: () => void;
  onSupprime: (message: string) => void;
}) {
  const titreId = useId();
  const page = useMeeting(String(e.id), e.hub_id);
  const me = useMe();
  const m = page.data;
  const hub = nomDuHub(e.hub_id);
  // Edit and delete live in this hub's session; elsewhere, « Voir le détail » opens via the recording door.
  const memeHub = me.data?.current_hub?.id === e.hub_id;

  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={() => (origine?.isConnected ? origine : null)}>
      <article className="flex min-h-full flex-col gap-5 p-6" data-testid="panneau-evenement">
        <header className="flex items-start gap-3">
          <div className="flex min-w-0 flex-1 flex-col gap-2">
            <div className="flex flex-wrap items-center gap-2 text-secondaire text-encre-douce">
              <PoleChip pole={poleFromKey(e.pole)} label={libelleDuPole(e.pole)} />
              {hub && <span>{hub}</span>}
            </div>
            <h2 id={titreId} className="text-h2 font-black text-encre">
              {e.cancelled && <span className="sr-only">Annulé : </span>}
              <span className={e.cancelled ? "line-through" : undefined}>{e.title}</span>
            </h2>
            {(e.en_cours || e.reunion_en_cours) && !e.cancelled && (
              <p className="m-0 flex items-center gap-2 text-sm font-semibold text-ton-succes" data-testid="panneau-en-cours">
                <span className="agenda-en-cours-point" aria-hidden="true" />
                En cours
              </p>
            )}
          </div>
          <button type="button" onClick={onFermer} className={`${classesBouton("secondary")} ${CIBLE}`} data-testid="panneau-fermer">
            Fermer
          </button>
        </header>

        <p className="text-courant font-bold text-encre">{quand(e)}</p>

        {page.isPending && <Skeleton label="Chargement de l'événement" />}
        {page.isError && (
          <p role="alert" className="text-courant text-encre">
            L'événement ne s'ouvre pas ici. Sa page dira pourquoi.
          </p>
        )}
        {m && <Contenu m={m} />}

        {m ? (
          <Gestes m={m} e={e} memeHub={memeHub} onSupprime={onSupprime} />
        ) : (
          <footer className="mt-auto flex justify-end border-t border-encre/10 pt-4">
            <VoirLeDetail id={e.id} memeHub={memeHub} />
          </footer>
        )}
      </article>
    </Tiroir>
  );
}

// Same hub: the React event page (`/events/:id`), the route Agenda opens.
// Another hub: `/ouvrir` sets that hub in the session first. The page reads the session hub.
function VoirLeDetail({ id, memeHub }: { id: number; memeHub: boolean }) {
  const className = `${classesBouton("primary")} ${CIBLE}`;
  const contenu = <ContenuBouton variante="primary">Voir le détail</ContenuBouton>;
  if (memeHub) {
    return (
      <Link to={`/events/${id}`} className={className} data-testid="panneau-detail">
        {contenu}
      </Link>
    );
  }
  return (
    <a href={ouvrirRecording(id)} className={className} data-testid="panneau-detail">
      {contenu}
    </a>
  );
}

function Contenu({ m }: { m: MeetingPage }) {
  const lignes = [
    (m.location || m.video_url) && (
      <div key="lieu" className={LIGNE}>
        <dt className={ETIQUETTE}>Lieu</dt>
        <dd className="flex flex-col gap-1">
          {m.location && <span className="break-words">{m.location}</span>}
          {/* Sans lieu de formation (et sa carte), l'itinéraire part du texte saisi. */}
          {!m.training_location && lieuAVisiter(m.location) && (
            <a
              href={lienItineraireTexte(lieuAVisiter(m.location)!)}
              target="_blank"
              rel="noreferrer noopener"
              className="inline-flex items-center self-start font-bold text-prune underline underline-offset-2 max-md:min-h-11"
              data-testid="panneau-itineraire"
            >
              Itinéraire{" "}<span className="sr-only">vers {lieuAVisiter(m.location)} sur Google Maps (nouvel onglet)</span>
            </a>
          )}
          {m.video_url && (
            <a href={m.video_url} target="_blank" rel="noreferrer noopener" className="inline-flex items-center self-start font-bold text-prune underline underline-offset-2 max-md:min-h-11">
              Rejoindre la visio<span className="sr-only"> (nouvel onglet)</span>
            </a>
          )}
        </dd>
      </div>
    ),
    m.organizers.length > 0 && (
      <div key="organisateurs" className={LIGNE}>
        <dt className={ETIQUETTE}>Organisé par</dt>
        <dd>{m.organizers.join(", ")}</dd>
      </div>
    ),
    m.participants.length > 0 && (
      <div key="participants" className={LIGNE}>
        <dt className={ETIQUETTE}>{m.participants.length > 1 ? `${m.participants.length} participants` : "1 participant"}</dt>
        <dd className="flex items-center gap-3">
          <span aria-hidden="true">
            <AvatarStack names={m.participants} max={5} size={28} />
          </span>
          <span className="min-w-0">{m.participants.join(", ")}</span>
        </dd>
      </div>
    ),
  ].filter(Boolean);

  return (
    <>
      {m.cancelled && (
        <p className="rounded-icone bg-fond-vide px-3 py-2 text-courant text-encre">
          Annulé{m.cancelled.by ? ` par ${m.cancelled.by}` : ""}.{m.cancelled.reason ? ` ${m.cancelled.reason}` : ""}
        </p>
      )}

      {lignes.length > 0 && <dl className="flex flex-col gap-4 text-courant text-encre">{lignes}</dl>}

      {/* La carte, seulement depuis le lieu de formation du projet (jamais géocodée) : sans lui, le lieu reste du texte.
          S'il diffère du lieu saisi, la carte montre quand même le lieu de formation, écrit en toutes lettres. */}
      {m.training_location && <CarteLieu lieu={m.training_location} />}

      {m.notes_html && (
        <section aria-labelledby="panneau-notes" className="flex flex-col gap-1">
          <h3 id="panneau-notes" className={ETIQUETTE}>
            Notes
          </h3>
          <RichText html={m.notes_html} level={4} />
        </section>
      )}

      {/* Réunion only: compact read-only ordre du jour from the same meeting page payload. */}
      {m.meeting_mode && <OrdreDuJour points={m.agenda ?? []} />}
    </>
  );
}

function formatMinutes(total: number): string {
  const h = Math.floor(total / 60);
  const m = total % 60;
  if (h === 0) return `${total} min`;
  return m === 0 ? `${h} h` : `${h} h ${String(m).padStart(2, "0")}`;
}

// Compact, read-only agenda for the drawer: titles and durations only, no cover /
// reorder / notes gestures (those stay on the full meeting page).
function OrdreDuJour({ points }: { points: AgendaPoint[] }) {
  return (
    <section aria-labelledby="panneau-ordre-du-jour" className="flex flex-col gap-1" data-testid="panneau-ordre-du-jour">
      <h3 id="panneau-ordre-du-jour" className={ETIQUETTE}>
        Ordre du jour
      </h3>
      {points.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Pas encore d'ordre du jour.</p>
      ) : (
        <ol className="m-0 flex list-none flex-col gap-1 p-0" data-testid="panneau-ordre-du-jour-liste">
          {points.map((p) => {
            const traite = p.state === "covered";
            return (
              <li
                key={p.id}
                className={`flex items-baseline gap-2 text-courant ${p.kind === "pause" ? "italic text-encre-douce" : traite ? "text-texte-discret" : "text-encre"}`}
                data-testid={p.kind === "pause" ? "panneau-ordre-pause" : "panneau-ordre-point"}
              >
                <span className={`min-w-0 flex-1 break-words ${traite && p.kind === "point" ? "line-through" : ""}`}>{p.title}</span>
                {p.duration_minutes != null && (
                  <span className="shrink-0 text-xs tabular-nums text-texte-discret">{formatMinutes(p.duration_minutes)}</span>
                )}
              </li>
            );
          })}
        </ol>
      )}
    </section>
  );
}

// The panel's footer, as in the mockup: Modifier and Supprimer on the left, « Voir le détail » on the right.
function Gestes({ m, e, memeHub, onSupprime }: { m: MeetingPage; e: Evenement; memeHub: boolean; onSupprime: (message: string) => void }) {
  const supprimer = useDeleteMeeting(m.id);
  const bouton = useRef<HTMLButtonElement>(null);
  const [confirmer, setConfirmer] = useState(false);
  const [portee, setPortee] = useState<Scope>("this");
  const [refus, setRefus] = useState<string | null>(null);
  const peutModifier = m.can_write && memeHub;
  const peutSupprimer = Boolean(m.event.can_delete);
  const portees: [Scope, string][] = [
    ["this", "Cet événement"],
    ["following", "Celui-ci et les suivants"],
    ["all", "Toute la série"],
  ];
  const nomPortee = useId();

  const rendreLeFocus = () => requestAnimationFrame(() => bouton.current?.focus());
  const annuler = () => {
    setConfirmer(false);
    rendreLeFocus();
  };
  const supprimerVraiment = () => {
    if (supprimer.isPending) return;
    setRefus(null);
    const scope = m.event.in_series ? portee : "this";
    supprimer.mutate(
      { scope, hubId: e.hub_id },
      {
        onSuccess: () => onSupprime(scope === "all" ? "Série supprimée." : "Événement supprimé."),
        onError: () => {
          setConfirmer(false);
          setRefus("La suppression n'a pas abouti. Rien n'a été supprimé.");
          rendreLeFocus();
        },
      },
    );
  };

  return (
    <footer className="mt-auto flex flex-col gap-3 border-t border-encre/10 pt-4">
      {refus && (
        <p role="alert" className="m-0 text-courant font-bold text-alerte">
          {refus}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        {peutModifier && (
          <Link to={`/events/${m.id}/edit`} className={`${classesBouton("secondary")} ${CIBLE}`} data-testid="panneau-modifier">
            Modifier
          </Link>
        )}
        {peutSupprimer && (
          <button
            ref={bouton}
            type="button"
            className={`${classesBouton("danger")} ${CIBLE}`}
            onClick={() => {
              setRefus(null);
              setPortee("this");
              setConfirmer(true);
            }}
            data-testid="panneau-supprimer"
          >
            Supprimer
          </button>
        )}
        <span className="ml-auto">
          <VoirLeDetail id={e.id} memeHub={memeHub} />
        </span>
      </div>

      {confirmer && (
        <ModaleConfirmation
          titre={m.event.in_series ? "Supprimer quoi ?" : "Supprimer cet événement ?"}
          libelle="Supprimer"
          danger
          envoi={supprimer.isPending}
          onConfirmer={supprimerVraiment}
          onAnnuler={annuler}
          testId="panneau-supprimer-modale"
        >
          {m.event.in_series ? (
            <fieldset className="m-0 flex flex-col gap-1 border-0 p-0">
              <legend className="sr-only">Portée de la suppression</legend>
              {portees.map(([scope, libelle]) => (
                <label key={scope} className="flex min-h-11 items-center gap-3 text-courant text-encre">
                  <input type="radio" name={nomPortee} value={scope} checked={portee === scope} onChange={() => setPortee(scope)} className="size-4 accent-prune" />
                  {libelle}
                </label>
              ))}
            </fieldset>
          ) : (
            <p className="m-0 text-courant text-encre">« {m.title} » sera supprimé.</p>
          )}
        </ModaleConfirmation>
      )}
    </footer>
  );
}
