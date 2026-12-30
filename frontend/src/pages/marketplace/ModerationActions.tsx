import { useEffect, useId, useRef, useState } from "react";
import { Link } from "react-router";
import { useModerate } from "../../api/marketplaceReview";
import { useAlertText } from "../../lib/announce";

// Les gestes du modérateur sur une annonce (v1 `_moderation_actions`) : valider
// (tant qu'elle ne l'est pas), ou la retirer avec un motif que l'auteur reçoit
// par e-mail. Sert la file « À relire » et la page d'une annonce. `onDone` dit
// la phrase du serveur ; l'écran qui l'accueille garde le focus (la carte peut
// disparaître de la file une fois relue). `modifier` : l'adresse du formulaire,
// pour un admin du hub sur la page de l'annonce.

const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune aria-disabled:opacity-60";

export function ModerationActions({ id, validated, modifier: edit, onDone }: { id: number; validated: boolean; modifier?: string; onDone: (notice: string) => void }) {
  const moderate = useModerate(id);
  const [open, setOpen] = useState(false);
  const [reason, setReason] = useState("");
  const [alert, setAlert, alertKey] = useAlertText();
  const [fieldInError, setFieldInError] = useState(false);
  // L'alerte relève du champ seulement pour une erreur du retrait.
  const [removalAlert, setRemovalAlert] = useState(false);
  const reasonId = useId();
  const errorId = useId();
  const zone = useRef<HTMLTextAreaElement>(null);
  const remove = useRef<HTMLButtonElement>(null);
  const error = useRef<HTMLParagraphElement>(null);
  const [renderFocus, setRenderFocus] = useState(0);
  const [focusError, setFocusError] = useState(0);
  useEffect(() => {
    if (focusError) error.current?.focus();
  }, [focusError]);
  useEffect(() => {
    if (renderFocus) remove.current?.focus();
  }, [renderFocus]);

  const refusal = (e: unknown, defaultValue: string) => {
    const detail = (e as { details?: { error?: { message?: string } } }).details?.error?.message;
    return detail ?? defaultValue;
  };

  // `mutateAsync` : la carte quitte la file dès que la relecture arrive, et les
  // rappels de `mutate` ne partent plus une fois le composant démonté.
  const validate = async () => {
    if (moderate.isPending) return;
    setAlert(null);
    setRemovalAlert(false);
    try {
      const r = await moderate.mutateAsync({ geste: "approve" });
      onDone(r.notice);
    } catch (e) {
      setAlert(refusal(e, "L'annonce n'a pas pu être validée. Réessaie."));
      setFocusError((n) => n + 1);
    }
  };

  const send = async () => {
    if (moderate.isPending) return;
    if (!reason.trim()) {
      setFieldInError(true);
      setRemovalAlert(true);
      setAlert("Indique le motif du retrait : l'auteur le recevra.");
      zone.current?.focus();
      return;
    }
    setFieldInError(false);
    setAlert(null);
    setRemovalAlert(true);
    try {
      const r = await moderate.mutateAsync({ geste: "withdraw", motif: reason.trim() });
      onDone(r.notice);
    } catch (e) {
      // 422 reason_required du serveur : le champ est en erreur, comme côté client.
      if ((e as { code?: string }).code === "reason_required") setFieldInError(true);
      setAlert(refusal(e, "L'annonce n'a pas pu être retirée. Réessaie."));
      zone.current?.focus();
    }
  };

  return (
    <div className="flex flex-col gap-3 rounded-2xl border border-encre/10 bg-fond-vide/60 p-4" data-testid="marketplace-moderation">
      <p className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Modération</p>
      <div className="flex flex-wrap items-center gap-2">
        {!validated && (
          <button type="button" aria-disabled={moderate.isPending || undefined} onClick={() => void validate()} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`} data-testid="marketplace-approve">
            {moderate.isPending && !open ? "Validation…" : "Valider l'annonce"}
          </button>
        )}
        {edit && (
          <Link to={edit} className={`${buttonClass} border border-encre/14 bg-white text-encre no-underline`}>
            Modifier l'annonce
          </Link>
        )}
        <button
          ref={remove}
          type="button"
          aria-expanded={open}
          onClick={() => {
            setOpen((o) => !o);
            setAlert(null);
          }}
          className={`${buttonClass} border border-encre/14 bg-white text-encre`}
          data-testid="marketplace-withdraw"
        >
          Retirer l'annonce
        </button>
      </div>
      {open && (
        <form
          noValidate
          className="flex max-w-xl flex-col gap-2"
          onSubmit={(ev) => {
            ev.preventDefault();
            void send();
          }}
        >
          <label htmlFor={reasonId} className="text-sm text-encre">
            Le motif, envoyé à l'auteur
          </label>
          <textarea
            id={reasonId}
            ref={zone}
            rows={3}
            maxLength={2000}
            value={reason}
            onChange={(e) => setReason(e.target.value)}
            placeholder="Ex. Un cours de djembé n'a pas de lien avec la forêt comestible."
            aria-invalid={fieldInError || undefined}
            aria-describedby={alert && removalAlert ? errorId : undefined}
            className="block w-full rounded-xl border border-encre/10 bg-white px-3 py-2 text-encre focus-visible:outline-2 focus-visible:outline-prune aria-[invalid=true]:border-alerte"
            data-testid="marketplace-withdrawal-reason-input"
          />
          <div className="flex flex-wrap gap-2">
            <button type="submit" aria-disabled={moderate.isPending || undefined} className={`${buttonClass} border-2 border-alerte bg-white text-alerte`} data-testid="marketplace-withdraw-submit">
              {moderate.isPending ? "Retrait…" : "Retirer et prévenir l'auteur"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOpen(false);
                setFieldInError(false);
                setAlert(null);
                setRenderFocus((n) => n + 1);
              }}
              className={`${buttonClass} text-encre-douce`}
            >
              Annuler
            </button>
          </div>
        </form>
      )}
      {alert && (
        <p key={alertKey} id={errorId} ref={error} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-alerte focus:outline-none">
          {alert}
        </p>
      )}
    </div>
  );
}
