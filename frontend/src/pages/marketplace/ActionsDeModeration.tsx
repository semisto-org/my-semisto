import { useEffect, useId, useRef, useState } from "react";
import { Link } from "react-router";
import { useModerer } from "../../api/marketplaceReview";
import { useAlertText } from "../../lib/announce";

// Les gestes du modérateur sur une annonce (v1 `_moderation_actions`) : valider
// (tant qu'elle ne l'est pas), ou la retirer avec un motif que l'auteur reçoit
// par e-mail. Sert la file « À relire » et la page d'une annonce. `onFait` dit
// la phrase du serveur ; l'écran qui l'accueille garde le focus (la carte peut
// disparaître de la file une fois relue). `modifier` : l'adresse du formulaire,
// pour un admin du hub sur la page de l'annonce.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune aria-disabled:opacity-60";

export function ActionsDeModeration({ id, validated, modifier, onFait }: { id: number; validated: boolean; modifier?: string; onFait: (notice: string) => void }) {
  const moderer = useModerer(id);
  const [ouvert, setOuvert] = useState(false);
  const [motif, setMotif] = useState("");
  const [alerte, setAlerte, cleAlerte] = useAlertText();
  const [champEnErreur, setChampEnErreur] = useState(false);
  // L'alerte relève du champ seulement pour une erreur du retrait.
  const [alerteDuRetrait, setAlerteDuRetrait] = useState(false);
  const idMotif = useId();
  const idErreur = useId();
  const zone = useRef<HTMLTextAreaElement>(null);
  const retirer = useRef<HTMLButtonElement>(null);
  const erreur = useRef<HTMLParagraphElement>(null);
  const [rendreLeFocus, setRendreLeFocus] = useState(0);
  const [focusErreur, setFocusErreur] = useState(0);
  useEffect(() => {
    if (focusErreur) erreur.current?.focus();
  }, [focusErreur]);
  useEffect(() => {
    if (rendreLeFocus) retirer.current?.focus();
  }, [rendreLeFocus]);

  const refus = (e: unknown, defaut: string) => {
    const detail = (e as { details?: { error?: { message?: string } } }).details?.error?.message;
    return detail ?? defaut;
  };

  // `mutateAsync` : la carte quitte la file dès que la relecture arrive, et les
  // rappels de `mutate` ne partent plus une fois le composant démonté.
  const valider = async () => {
    if (moderer.isPending) return;
    setAlerte(null);
    setAlerteDuRetrait(false);
    try {
      const r = await moderer.mutateAsync({ geste: "approve" });
      onFait(r.notice);
    } catch (e) {
      setAlerte(refus(e, "L'annonce n'a pas pu être validée. Réessaie."));
      setFocusErreur((n) => n + 1);
    }
  };

  const envoyer = async () => {
    if (moderer.isPending) return;
    if (!motif.trim()) {
      setChampEnErreur(true);
      setAlerteDuRetrait(true);
      setAlerte("Indique le motif du retrait : l'auteur le recevra.");
      zone.current?.focus();
      return;
    }
    setChampEnErreur(false);
    setAlerte(null);
    setAlerteDuRetrait(true);
    try {
      const r = await moderer.mutateAsync({ geste: "withdraw", motif: motif.trim() });
      onFait(r.notice);
    } catch (e) {
      // 422 reason_required du serveur : le champ est en erreur, comme côté client.
      if ((e as { code?: string }).code === "reason_required") setChampEnErreur(true);
      setAlerte(refus(e, "L'annonce n'a pas pu être retirée. Réessaie."));
      zone.current?.focus();
    }
  };

  return (
    <div className="flex flex-col gap-3 rounded-2xl border border-encre/10 bg-fond-vide/60 p-4" data-testid="marketplace-moderation">
      <p className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Modération</p>
      <div className="flex flex-wrap items-center gap-2">
        {!validated && (
          <button type="button" aria-disabled={moderer.isPending || undefined} onClick={() => void valider()} className={`${bouton} bg-encre text-white hover:bg-encre-douce`} data-testid="marketplace-approve">
            {moderer.isPending && !ouvert ? "Validation…" : "Valider l'annonce"}
          </button>
        )}
        {modifier && (
          <Link to={modifier} className={`${bouton} border border-encre/14 bg-white text-encre no-underline`}>
            Modifier l'annonce
          </Link>
        )}
        <button
          ref={retirer}
          type="button"
          aria-expanded={ouvert}
          onClick={() => {
            setOuvert((o) => !o);
            setAlerte(null);
          }}
          className={`${bouton} border border-encre/14 bg-white text-encre`}
          data-testid="marketplace-withdraw"
        >
          Retirer l'annonce
        </button>
      </div>
      {ouvert && (
        <form
          noValidate
          className="flex max-w-xl flex-col gap-2"
          onSubmit={(ev) => {
            ev.preventDefault();
            void envoyer();
          }}
        >
          <label htmlFor={idMotif} className="text-sm text-encre">
            Le motif, envoyé à l'auteur
          </label>
          <textarea
            id={idMotif}
            ref={zone}
            rows={3}
            maxLength={2000}
            value={motif}
            onChange={(e) => setMotif(e.target.value)}
            placeholder="Ex. Un cours de djembé n'a pas de lien avec la forêt comestible."
            aria-invalid={champEnErreur || undefined}
            aria-describedby={alerte && alerteDuRetrait ? idErreur : undefined}
            className="block w-full rounded-xl border border-encre/10 bg-white px-3 py-2 text-encre focus-visible:outline-2 focus-visible:outline-prune aria-[invalid=true]:border-alerte"
            data-testid="marketplace-withdrawal-reason-input"
          />
          <div className="flex flex-wrap gap-2">
            <button type="submit" aria-disabled={moderer.isPending || undefined} className={`${bouton} border-2 border-alerte bg-white text-alerte`} data-testid="marketplace-withdraw-submit">
              {moderer.isPending ? "Retrait…" : "Retirer et prévenir l'auteur"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOuvert(false);
                setChampEnErreur(false);
                setAlerte(null);
                setRendreLeFocus((n) => n + 1);
              }}
              className={`${bouton} text-encre-douce`}
            >
              Annuler
            </button>
          </div>
        </form>
      )}
      {alerte && (
        <p key={cleAlerte} id={idErreur} ref={erreur} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-alerte focus:outline-none">
          {alerte}
        </p>
      )}
    </div>
  );
}
