import { createContext, useContext, useId, useState, type MouseEvent } from "react";
import { Link } from "react-router";
import type { Evenement } from "../../api/agenda";
import { useMe } from "../../api/me";
import { useDeleteMeeting, useMeeting, type MeetingPage } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { dateLongue, heure, jourDe } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { AvatarStack } from "../../ui/Avatar";
import { classesBouton } from "../../ui/Button";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { PoleChip, poleFromKey } from "../../ui/PoleChip";
import { Skeleton } from "../../ui/Retours";
import { Tiroir } from "../administratif/Tiroir";

// #381 : un clic (ou Entrée) sur un événement de l'Agenda l'ouvre dans un panneau, sans quitter la semaine.
// Le panneau lit LA PAGE de l'événement (GET /my/meetings/:id) : il ne montre jamais rien que la page ne
// montre pas à la même personne. Un événement sans page (séance vitrine Academy) garde son lien.

type Ouvrir = (e: Evenement) => void;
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
      ouvrir(e);
    };
  };
}

type Scope = "this" | "following" | "all";

const LIGNE = "flex flex-col gap-0.5";
// 44 px targets on a phone (the kit button is 38 px).
const CIBLE = "max-md:h-11";
const ETIQUETTE = "text-pastille font-bold uppercase tracking-wide text-texte-discret";

function quand(e: Evenement): string {
  const jour = dateLongue(e.starts_at);
  if (e.all_day) return e.ends_at && jourDe(e.ends_at) > jourDe(e.starts_at) ? `${jour} au ${dateLongue(e.ends_at).toLowerCase()}` : `${jour}, toute la journée`;
  return e.ends_at ? `${jour}, ${heure(e.starts_at)} à ${heure(e.ends_at)}` : `${jour}, ${heure(e.starts_at)}`;
}

export function PanneauEvenement({
  e,
  nomDuHub,
  libelleDuPole,
  onFermer,
  onSupprime,
}: {
  e: Evenement;
  nomDuHub: (id: number) => string | null;
  libelleDuPole: (cle: string) => string | undefined;
  onFermer: () => void;
  onSupprime: (message: string) => void;
}) {
  const titreId = useId();
  const page = useMeeting(String(e.id), false, e.hub_id);
  const m = page.data;
  const hub = nomDuHub(e.hub_id);

  return (
    <Tiroir titreId={titreId} onFermer={onFermer}>
      <article className="flex min-h-full flex-col gap-5 p-6" data-testid="panneau-evenement">
        <header className="flex items-start gap-3">
          <div className="flex min-w-0 flex-1 flex-col gap-2">
            <div className="flex flex-wrap items-center gap-2 text-secondaire text-encre-douce">
              <PoleChip pole={poleFromKey(e.pole)} label={libelleDuPole(e.pole)} />
              {hub && <span>{hub}</span>}
            </div>
            <h2 id={titreId} className="text-h2 font-extrabold text-encre">
              {e.cancelled && <span className="sr-only">Annulé : </span>}
              <span className={e.cancelled ? "line-through" : undefined}>{e.title}</span>
            </h2>
          </div>
          <button type="button" onClick={onFermer} className={`${classesBouton("secondary")} ${CIBLE}`} data-testid="panneau-fermer">
            Fermer
          </button>
        </header>

        <p className="text-courant font-bold text-encre">{m?.when_label ?? quand(e)}</p>

        {page.isPending && <Skeleton label="Chargement de l'événement" />}
        {page.isError && (
          <p role="alert" className="text-courant text-encre">
            L'événement ne s'ouvre pas ici. Sa page dira pourquoi.
          </p>
        )}
        {m && <Contenu m={m} e={e} onSupprime={onSupprime} />}

        <footer className="mt-auto flex flex-wrap gap-2 border-t border-encre/10 pt-4">
          <a href={ouvrirRecording(e.id)} className={`${classesBouton("primary")} ${CIBLE}`} data-testid="panneau-detail">
            Voir le détail
          </a>
        </footer>
      </article>
    </Tiroir>
  );
}

function Contenu({ m, e, onSupprime }: { m: MeetingPage; e: Evenement; onSupprime: (message: string) => void }) {
  const me = useMe();
  const supprimer = useDeleteMeeting(m.id);
  const [confirmer, setConfirmer] = useState<Scope | null>(null);
  const [refus, setRefus] = useState<string | null>(null);
  // « Modifier » ouvre l'écran d'édition, qui travaille dans le hub courant : ailleurs, la page de l'événement le propose.
  const memeHub = me.data?.current_hub?.id === e.hub_id;
  const peutModifier = m.can_write && memeHub;
  const peutSupprimer = Boolean(m.event.can_delete);
  const portees: [Scope, string][] = m.event.in_series
    ? [
        ["this", "Supprimer cet événement"],
        ["following", "Supprimer celui-ci et les suivants"],
        ["all", "Supprimer toute la série"],
      ]
    : [["this", "Supprimer"]];

  const supprimerVraiment = (scope: Scope) => {
    if (supprimer.isPending) return;
    setRefus(null);
    supprimer.mutate(
      { scope, hubId: e.hub_id },
      {
        onSuccess: () => onSupprime(scope === "all" ? "Série supprimée." : "Événement supprimé."),
        onError: () => {
          setConfirmer(null);
          setRefus("La suppression n'a pas abouti. Rien n'a été supprimé.");
        },
      },
    );
  };

  return (
    <>
      {m.cancelled && (
        <p className="rounded-icone bg-fond-vide px-3 py-2 text-courant text-encre">
          Annulé{m.cancelled.by ? ` par ${m.cancelled.by}` : ""}.{m.cancelled.reason ? ` ${m.cancelled.reason}` : ""}
        </p>
      )}

      <dl className="flex flex-col gap-4 text-courant text-encre">
        {m.project && (
          <div className={LIGNE}>
            <dt className={ETIQUETTE}>Projet</dt>
            <dd>{m.project.name}</dd>
          </div>
        )}
        {(m.location || m.video_url) && (
          <div className={LIGNE}>
            <dt className={ETIQUETTE}>Lieu</dt>
            <dd className="flex flex-col gap-1">
              {m.location && <span className="break-words">{m.location}</span>}
              {m.video_url && (
                <a href={m.video_url} target="_blank" rel="noreferrer noopener" className="font-bold text-prune underline underline-offset-2">
                  Rejoindre la visio<span className="sr-only"> (nouvel onglet)</span>
                </a>
              )}
            </dd>
          </div>
        )}
        {m.organizers.length > 0 && (
          <div className={LIGNE}>
            <dt className={ETIQUETTE}>Organisé par</dt>
            <dd>{m.organizers.join(", ")}</dd>
          </div>
        )}
        {m.participants.length > 0 && (
          <div className={LIGNE}>
            <dt className={ETIQUETTE}>
              {m.participants.length} {m.participants.length > 1 ? "participants" : "participant"}
            </dt>
            <dd className="flex items-center gap-3">
              <span aria-hidden="true">
                <AvatarStack names={m.participants} max={5} size={28} />
              </span>
              <span className="min-w-0">{m.participants.join(", ")}</span>
            </dd>
          </div>
        )}
      </dl>

      {m.notes_html && (
        <section aria-labelledby="panneau-notes" className="flex flex-col gap-1">
          <h3 id="panneau-notes" className={ETIQUETTE}>
            Notes
          </h3>
          <RichText html={m.notes_html} level={4} />
        </section>
      )}

      <div className="flex flex-wrap items-center gap-2">
        <a href={m.event.ics_url} className={`${classesBouton("secondary")} ${CIBLE}`} data-testid="panneau-ics">
          + Ajouter à mon agenda
        </a>
        {peutModifier && (
          <Link to={`/events/${m.id}/edit`} className={`${classesBouton("secondary")} ${CIBLE}`} data-testid="panneau-modifier">
            Modifier
          </Link>
        )}
        {peutSupprimer &&
          !confirmer &&
          portees.map(([scope, libelle]) => (
            <button key={scope} type="button" className={`${classesBouton("danger")} ${CIBLE}`} onClick={() => setConfirmer(scope)} data-testid={`panneau-supprimer-${scope}`}>
              {libelle}
            </button>
          ))}
      </div>

      {confirmer && (
        <ConfirmationEnLigne
          texte={confirmer === "all" ? "Supprimer toute la série ?" : confirmer === "following" ? "Supprimer cet événement et les suivants ?" : "Supprimer cet événement ?"}
          libelle="Oui, supprimer"
          nommeeParLaQuestion
          danger
          envoi={supprimer.isPending}
          onConfirmer={() => supprimerVraiment(confirmer)}
          onAnnuler={() => setConfirmer(null)}
          testId="panneau-supprimer-confirmer"
        />
      )}
      {refus && (
        <p role="alert" className="text-courant font-bold text-ton-erreur">
          {refus}
        </p>
      )}
    </>
  );
}
