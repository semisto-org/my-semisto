import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useEffect, useId, useRef, useState } from "react";
import { api, ApiError } from "../api/client";
import { useAlertText } from "../lib/announce";
import { Avatar } from "../ui/Avatar";

// The subscribers block under a thread, after the v1 `shared/_subscription_block`
// (#740): who will be notified, « Ne pas me notifier / Me notifier » on one's
// own subscription, and « Ajouter/retirer des personnes… », where each row IS
// the gesture (as in v1, ticking acts). Meetings/events hide the people manager
// (`can_manage_people: false`): notified people are the participants. The
// candidates are who can see the recording; a long hub gets a search field.

export type SubscriptionData = {
  sentence: string;
  subscribers: { id: number; name: string }[];
  subscribed: boolean;
  can_subscribe: boolean;
  /** False on meetings when the viewer is a participant/organizer (always notified). */
  can_opt_out?: boolean;
  /** False on meetings/events: notified people are the participants (change them there). */
  can_manage_people?: boolean;
  candidates: { id: number; name: string; subscribed: boolean; locked?: boolean }[];
};

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const secondaire = `inline-flex min-h-11 items-center justify-center rounded-full border-2 border-prune bg-white px-4 text-sm font-bold text-prune aria-disabled:cursor-wait aria-disabled:opacity-70 ${focus}`;

const normaliser = (s: string) =>
  s
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

function refus(e: unknown): string {
  const code = e instanceof ApiError ? e.code : null;
  if (code === "read_only_project") return "Tu ne fais que lire ce projet : les abonnements ne se changent pas d'ici.";
  if (code === "not_subscribable") return "Cette personne ne voit pas ce contenu : elle ne peut pas être abonnée.";
  if (code === "always_notified") return "Les participants de la réunion restent toujours prévenus des commentaires.";
  return "L'abonnement n'a pas pu être changé. Réessaie dans un instant.";
}

export function SubscriptionBlock({
  recordingId,
  s,
  hubId,
  queryKey,
  announce,
}: {
  recordingId: number;
  s: SubscriptionData;
  hubId?: number;
  queryKey: readonly unknown[];
  announce: (text: string) => void;
}) {
  const client = useQueryClient();
  const panneau = useId();
  const [ouvert, setOuvert] = useState(false);
  const [filtre, setFiltre] = useState("");
  const [erreur, setErreur, cle] = useAlertText();
  const [focusAlerte, setFocusAlerte] = useState(0);
  const alerte = useRef<HTMLParagraphElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const champ = useRef<HTMLInputElement>(null);

  const geste = useMutation({
    mutationFn: (g: { follow: boolean; userId?: number }) =>
      api(`/recordings/${recordingId}/subscription`, { method: g.follow ? "POST" : "DELETE", body: g.userId ? { user_id: g.userId } : undefined, hubId }),
    onSettled: () => client.invalidateQueries({ queryKey }),
  });
  const occupe = geste.isPending;

  useEffect(() => {
    if (focusAlerte) alerte.current?.focus();
  }, [focusAlerte]);

  useEffect(() => {
    if (ouvert) champ.current?.focus();
  }, [ouvert]);

  const changer = (follow: boolean, dire: string, userId?: number) => {
    if (occupe) return;
    setErreur(null);
    geste.mutate(
      { follow, userId },
      {
        onSuccess: () => announce(dire),
        onError: (e) => {
          setErreur(refus(e));
          setFocusAlerte((n) => n + 1);
        },
      },
    );
  };

  const cherche = normaliser(filtre.trim());
  const visibles = cherche ? s.candidates.filter((p) => normaliser(p.name).includes(cherche)) : s.candidates;
  const gererPersonnes = s.can_subscribe && s.can_manage_people !== false;
  const optOut = s.can_subscribe && s.can_opt_out !== false;

  return (
    <section aria-label="Abonnés" className="flex flex-col gap-3 border-t border-encre/10 pt-5" data-testid="subscription-block">
      <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-texte-discret">
        {s.subscribers.length > 0 && (
          <ul className="m-0 flex flex-none list-none -space-x-1.5 p-0">
            {s.subscribers.map((p) => (
              <li key={p.id} title={p.name} className="rounded-full ring-2 ring-white">
                <Avatar name={p.name} size={24} />
                <span className="sr-only">{p.name}</span>
              </li>
            ))}
          </ul>
        )}
        <p className="m-0" data-testid="subscription-sentence">
          {s.sentence}
        </p>
      </div>

      {(gererPersonnes || optOut) && (
        <div className="flex flex-wrap items-center gap-2">
          {gererPersonnes && (
            <button
              ref={declencheur}
              type="button"
              aria-expanded={ouvert}
              aria-controls={panneau}
              onClick={() => {
                setOuvert((o) => !o);
                setFiltre("");
              }}
              className={secondaire}
            >
              Ajouter/retirer des personnes…
            </button>
          )}
          {optOut && (
            <button
              type="button"
              aria-disabled={occupe || undefined}
              onClick={() => changer(!s.subscribed, s.subscribed ? "Tu ne recevras plus les nouvelles de ce fil." : "Tu recevras les nouvelles de ce fil.")}
              className={secondaire}
            >
              {s.subscribed ? "Ne pas me notifier" : "Me notifier"}
            </button>
          )}
        </div>
      )}

      {gererPersonnes && (
        <div
          id={panneau}
          hidden={!ouvert}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              setOuvert(false);
              declencheur.current?.focus();
            }
          }}
          className="flex max-w-md flex-col gap-2 rounded-xl border border-encre/10 bg-white p-3"
        >
          {ouvert && (
            <>
              <label htmlFor={`${panneau}-q`} className="text-sm font-bold text-encre-douce">
                Chercher une personne
              </label>
              <input
                ref={champ}
                id={`${panneau}-q`}
                type="search"
                value={filtre}
                onChange={(e) => setFiltre(e.target.value)}
                className={`min-h-11 min-w-0 rounded-lg border border-filet-champ bg-white px-3 ${focus}`}
              />
              {visibles.length > 0 ? (
                <ul aria-label="Qui est prévenu" className="m-0 flex max-h-80 list-none flex-col gap-0.5 overflow-y-auto p-0">
                  {visibles.map((p) => (
                    <li key={p.id}>
                      {p.locked ? (
                        <div
                          aria-disabled="true"
                          title="Participant de la réunion : toujours prévenu"
                          className="flex min-h-11 w-full items-center gap-2 rounded-lg px-2 text-left text-sm text-encre opacity-70"
                          data-testid="subscription-person-locked"
                        >
                          <span aria-hidden="true" className="w-4 flex-none text-center text-encre">
                            ✓
                          </span>
                          <span aria-hidden="true" className="flex-none">
                            <Avatar name={p.name} size={24} />
                          </span>
                          <span className="min-w-0 [overflow-wrap:anywhere]">{p.name}</span>
                        </div>
                      ) : (
                        <button
                          type="button"
                          aria-pressed={p.subscribed}
                          aria-disabled={occupe || undefined}
                          onClick={() => changer(!p.subscribed, p.subscribed ? `${p.name} ne recevra plus les nouvelles de ce fil.` : `${p.name} recevra les nouvelles de ce fil.`, p.id)}
                          className={`flex min-h-11 w-full items-center gap-2 rounded-lg px-2 text-left text-sm text-encre hover:bg-survol-liste ${focus}`}
                        >
                          <span aria-hidden="true" className="w-4 flex-none text-center text-encre">
                            {p.subscribed ? "✓" : ""}
                          </span>
                          <span aria-hidden="true" className="flex-none">
                            <Avatar name={p.name} size={24} />
                          </span>
                          <span className="min-w-0 [overflow-wrap:anywhere]">{p.name}</span>
                        </button>
                      )}
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="m-0 text-sm text-texte-discret">{s.candidates.length === 0 ? "Personne d'autre ne voit ce contenu." : "Personne ne correspond à cette recherche."}</p>
              )}
            </>
          )}
        </div>
      )}

      {erreur && (
        <p ref={alerte} key={cle} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte outline-none">
          {erreur}
        </p>
      )}
    </section>
  );
}
