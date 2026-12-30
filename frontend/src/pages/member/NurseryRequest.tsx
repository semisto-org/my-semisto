import { useEffect, useId, useRef, useState, type FormEvent, type Ref } from "react";
import { ApiError } from "../../api/client";
import { useNurseryRequest, type Nursery } from "../../api/nursery";
import { useAlertText } from "../../lib/announce";
import { Avatar } from "../../ui/Avatar";
import { Button, FOCUS } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { CLASSES_FIELD as CLASSES_FIELD_CLASS } from "../../ui/Fields";
import { TextLink } from "../../ui/Navigation";
import { useToast } from "../../ui/Feedback";

const MESSAGE_MAX = 3000;
const QUANTITY_MAX = 999;

// How to reach the nursery: its address, and the grower's directory page when
// they chose to be in the directory.
export function NurseryContact({ contact }: { contact: NonNullable<Nursery["contact"]> }) {
  const m = contact.member;
  return (
    <Card titre="Contact" data-testid="nursery-contact">
      {m && (
        <div className="mb-3 flex items-center gap-3">
          <Avatar name={m.name} src={m.avatar_url} size={44} />
          <div className="min-w-0">
            <p className="m-0 text-courant font-bold text-encre">{m.name}</p>
            <TextLink to={`/member/directory/${m.id}`} className="text-secondaire">
              Voir sa carte dans l'annuaire
            </TextLink>
          </div>
        </div>
      )}
      <a href={`mailto:${contact.email}`} className={`text-courant font-bold text-prune underline underline-offset-2 [overflow-wrap:anywhere] hover:text-encre ${FOCUS}`}>
        {contact.email}
      </a>
    </Card>
  );
}

type Props = {
  ref: Ref<HTMLElement>;
  chosen: ReadonlyMap<string, number>;
  remove: (label: string) => void;
  setQuantity: (label: string, quantity: number) => void;
  clear: () => void;
  replyTo: string;
};

export function NurseryRequestForm({ ref, chosen, remove, setQuantity, clear, replyTo }: Props) {
  const send = useNurseryRequest();
  const toast = useToast();
  const [message, setMessage] = useState("");
  const [alert, setAlert, alertKey] = useAlertText();
  const alertRef = useRef<HTMLParagraphElement>(null);
  const messageRef = useRef<HTMLTextAreaElement>(null);
  const messageId = useId();
  useEffect(() => {
    if (alertKey) alertRef.current?.focus();
  }, [alertKey]);

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (send.isPending) return;
    setAlert(null);
    if (chosen.size === 0 && !message.trim()) return setAlert("Coche au moins un plant ou écris un message.");
    send.mutate(
      { message, plants: [...chosen].map(([label, quantity]) => `${quantity} × ${label}`) },
      {
        onSuccess: ({ notice }) => {
          setMessage("");
          clear();
          toast(notice);
        },
        onError: (x) => {
          const detail = x instanceof ApiError ? (x.details.error as { message?: string } | undefined)?.message : undefined;
          setAlert(detail ?? "Ta demande n'est pas partie. Réessaie dans un instant.");
        },
      },
    );
  };

  return (
    <section ref={ref} tabIndex={-1} aria-label="Faire une demande" className="scroll-mt-4 focus:outline-none" data-testid="nursery-request">
      <Card titre="Faire une demande" as="article">
        <form noValidate onSubmit={submit} className="flex flex-col gap-4">
          {alert && (
            <p key={alertKey} ref={alertRef} tabIndex={-1} role="alert" className="m-0 rounded-champ bg-tuile-rose px-3 py-2 text-secondaire font-bold text-ton-erreur focus:outline-none">
              {alert}
            </p>
          )}
          {chosen.size === 0 ? (
            <p className="m-0 text-secondaire text-texte-discret">Les plants que tu coches dans la liste s'ajoutent ici.</p>
          ) : (
            <ul aria-label="Plants choisis" className="m-0 flex list-none flex-col gap-2 p-0">
              {[...chosen].map(([label, quantity]) => (
                <li key={label} className="flex items-center gap-2">
                  <input
                    type="number"
                    inputMode="numeric"
                    min={1}
                    max={QUANTITY_MAX}
                    value={quantity || ""}
                    onChange={(e) => setQuantity(label, Math.min(QUANTITY_MAX, Math.max(0, Math.trunc(Number(e.target.value)))))}
                    onBlur={() => quantity < 1 && setQuantity(label, 1)}
                    aria-label={`Quantité : ${label}`}
                    className={`${CLASSES_FIELD_CLASS} max-w-16 flex-none tabular-nums`}
                  />
                  <span className="min-w-0 flex-1 text-secondaire text-encre [overflow-wrap:anywhere]">{label}</span>
                  <button
                    type="button"
                    onClick={() => {
                      remove(label);
                      messageRef.current?.focus({ preventScroll: true });
                    }}
                    aria-label={`Retirer ${label}`}
                    className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full text-texte-discret hover:bg-canevas hover:text-encre md:h-8 md:w-8 ${FOCUS}`}
                  >
                    <span aria-hidden="true">×</span>
                  </button>
                </li>
              ))}
            </ul>
          )}
          <div className="flex flex-col gap-1.5">
            <label htmlFor={messageId} className="text-libelle font-black text-encre">
              Ton message
            </label>
            <textarea
              id={messageId}
              ref={messageRef}
              rows={4}
              maxLength={MESSAGE_MAX}
              value={message}
              onChange={(e) => setMessage(e.target.value)}
              placeholder="Une question, une date de passage…"
              className={`${CLASSES_FIELD_CLASS} h-auto py-2.5 md:h-auto`}
            />
          </div>
          <p className="m-0 text-secondaire text-texte-discret [overflow-wrap:anywhere]">La réponse arrivera à {replyTo}.</p>
          <Button type="submit" variant="primary" aria-disabled={send.isPending || undefined} className="self-start">
            {send.isPending ? "Envoi…" : "Envoyer ma demande"}
          </Button>
        </form>
      </Card>
    </section>
  );
}
