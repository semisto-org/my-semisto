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
const secondaryClass = `inline-flex min-h-11 items-center justify-center rounded-full border-2 border-prune bg-white px-4 text-sm font-bold text-prune aria-disabled:cursor-wait aria-disabled:opacity-70 ${focus}`;

const normalize = (s: string) =>
  s
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

function refusal(e: unknown): string {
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
  const panel = useId();
  const [open, setOpen] = useState(false);
  const [filter, setFilter] = useState("");
  const [error, setError, key] = useAlertText();
  const [focusAlert, setFocusAlert] = useState(0);
  const alert = useRef<HTMLParagraphElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const field = useRef<HTMLInputElement>(null);

  const action = useMutation({
    mutationFn: (g: { follow: boolean; userId?: number }) =>
      api(`/recordings/${recordingId}/subscription`, { method: g.follow ? "POST" : "DELETE", body: g.userId ? { user_id: g.userId } : undefined, hubId }),
    onSettled: () => client.invalidateQueries({ queryKey }),
  });
  const busy = action.isPending;

  useEffect(() => {
    if (focusAlert) alert.current?.focus();
  }, [focusAlert]);

  useEffect(() => {
    if (open) field.current?.focus();
  }, [open]);

  const change = (follow: boolean, say: string, userId?: number) => {
    if (busy) return;
    setError(null);
    action.mutate(
      { follow, userId },
      {
        onSuccess: () => announce(say),
        onError: (e) => {
          setError(refusal(e));
          setFocusAlert((n) => n + 1);
        },
      },
    );
  };

  const searched = normalize(filter.trim());
  const visible = searched ? s.candidates.filter((p) => normalize(p.name).includes(searched)) : s.candidates;
  const managePeople = s.can_subscribe && s.can_manage_people !== false;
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

      {(managePeople || optOut) && (
        <div className="flex flex-wrap items-center gap-2">
          {managePeople && (
            <button
              ref={trigger}
              type="button"
              aria-expanded={open}
              aria-controls={panel}
              onClick={() => {
                setOpen((o) => !o);
                setFilter("");
              }}
              className={secondaryClass}
            >
              Ajouter/retirer des personnes…
            </button>
          )}
          {optOut && (
            <button
              type="button"
              aria-disabled={busy || undefined}
              onClick={() => change(!s.subscribed, s.subscribed ? "Tu ne recevras plus les nouvelles de ce fil." : "Tu recevras les nouvelles de ce fil.")}
              className={secondaryClass}
            >
              {s.subscribed ? "Ne pas me notifier" : "Me notifier"}
            </button>
          )}
        </div>
      )}

      {managePeople && (
        <div
          id={panel}
          hidden={!open}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              setOpen(false);
              trigger.current?.focus();
            }
          }}
          className="flex max-w-md flex-col gap-2 rounded-xl border border-encre/10 bg-white p-3"
        >
          {open && (
            <>
              <label htmlFor={`${panel}-q`} className="text-sm font-bold text-encre-douce">
                Chercher une personne
              </label>
              <input
                ref={field}
                id={`${panel}-q`}
                type="search"
                value={filter}
                onChange={(e) => setFilter(e.target.value)}
                className={`min-h-11 min-w-0 rounded-lg border border-filet-champ bg-white px-3 ${focus}`}
              />
              {visible.length > 0 ? (
                <ul aria-label="Qui est prévenu" className="m-0 flex max-h-80 list-none flex-col gap-0.5 overflow-y-auto p-0">
                  {visible.map((p) => (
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
                          aria-disabled={busy || undefined}
                          onClick={() => change(!p.subscribed, p.subscribed ? `${p.name} ne recevra plus les nouvelles de ce fil.` : `${p.name} recevra les nouvelles de ce fil.`, p.id)}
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

      {error && (
        <p ref={alert} key={key} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte outline-none">
          {error}
        </p>
      )}
    </section>
  );
}
