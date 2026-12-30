import { useEffect, useRef, useState } from "react";
import { useApiTokens, useRevokeApiToken, type ApiToken } from "../../api/hubSettings";
import { buttonClass, SettingsFrame, cardClass, focus, subtleLink as subtleLinkClass, useHubAdmin } from "./SettingsLayout";
import { Announcement, errorReason, useAnnouncement } from "./SimpleSettings";

// Les jetons API du hub, la vue d'administration (v1 `/hub_settings/api_tokens`) :
// qui détient un jeton sur ce hub, de quoi il est capable, quand il a servi, et
// la révocation, confirmée dans la page. L'émission reste au compte de chacun :
// un jeton n'accorde que les droits de la personne qui l'émet. Admins du hub.

export function ApiTokens() {
  const admin = useHubAdmin();
  const query = useApiTokens(admin === true);
  const [message, announce, alertRef] = useAnnouncement();
  return (
    <SettingsFrame titre="Jetons API" screen="jetons" admin={admin} query={query}>
      {(d) => (
        <>
          <p className="m-0 max-w-2xl text-encre-douce">
            Les jetons qui ouvrent l'API sur ce hub. Chacun n'accorde que les droits de la personne qui l'a émis ; le révoquer coupe tout de suite ce qui s'en
            sert.
          </p>
          <Announcement message={message} alertRef={alertRef} />
          {d.tokens.length === 0 ? (
            <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">Aucun jeton sur ce hub.</p>
          ) : (
            <ul className={`${cardClass} m-0 flex list-none flex-col divide-y divide-encre/10 p-0`} aria-label="Jetons du hub" data-testid="api-tokens-list">
              {d.tokens.map((t) => (
                <TokenRow key={t.id} token={t} announce={announce} />
              ))}
            </ul>
          )}
          <a href={d.issue_url} className={subtleLinkClass}>
            Émettre ton propre jeton, dans ton compte
          </a>
        </>
      )}
    </SettingsFrame>
  );
}

function TokenRow({ token, announce }: { token: ApiToken; announce: (text: string, refused?: boolean) => void }) {
  const [confirming, setConfirming] = useState(false);
  const revoke = useRevokeApiToken();
  const trigger = useRef<HTMLButtonElement>(null);
  const question = useRef<HTMLParagraphElement>(null);
  const state = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    if (confirming) question.current?.focus();
  }, [confirming]);
  const close = () => {
    setConfirming(false);
    window.setTimeout(() => trigger.current?.focus(), 0);
  };
  const active = !token.revoked && !token.expired;

  return (
    <li className="flex flex-col gap-3 px-4 py-3" data-testid="api-token" data-token-id={token.id}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 flex-1">
          <p className="m-0 break-words font-bold text-encre">
            {token.name}
            {token.owner && <span className="font-normal text-encre-douce"> · {token.owner}</span>}
          </p>
          <p className="m-0 mt-1 flex flex-wrap gap-1.5" aria-label="Interfaces ouvertes">
            {token.scopes.map((s) => (
              <span key={s} className="rounded-full bg-encre/5 px-2 py-0.5 text-xs font-semibold text-encre-douce">
                {s}
              </span>
            ))}
          </p>
          <p className="m-0 mt-1 text-sm text-texte-discret">
            {token.last_used} ·{" "}
            <span ref={state} tabIndex={-1} className="focus:outline-none" data-testid="api-token-state">
              {token.revoked ? "Révoqué" : token.expired ? "Expiré" : "Actif"}
            </span>
          </p>
        </div>
        {active && !confirming && (
          <button
            ref={trigger}
            type="button"
            onClick={() => setConfirming(true)}
            className={`${buttonClass} flex-none border border-alerte/40 text-alerte`}
            aria-label={`Révoquer le jeton « ${token.name} »`}
            data-testid="api-token-revoke"
          >
            Révoquer
          </button>
        )}
      </div>
      {confirming && (
        <div
          role="group"
          aria-labelledby={`api-token-${token.id}-question`}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              close();
            }
          }}
          className="rounded-2xl border-2 border-alerte/40 bg-tuile-rose p-4"
          data-testid="api-token-confirmation"
        >
          <p id={`api-token-${token.id}-question`} ref={question} tabIndex={-1} className="m-0 break-words font-bold text-alerte focus:outline-none">
            Révoquer « {token.name} » ? Ce qui s'en sert perd l'accès tout de suite. C'est définitif.
          </p>
          <div className="mt-3 flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={revoke.isPending}
              onClick={() => {
                if (revoke.isPending) return;
                revoke.mutate(token.id, {
                  onSuccess: () => {
                    setConfirming(false);
                    announce(`Jeton « ${token.name} » révoqué.`);
                    window.setTimeout(() => state.current?.focus(), 0);
                  },
                  onError: (x) => {
                    setConfirming(false);
                    announce(errorReason(x, "Le jeton n'a pas été révoqué. Réessaie."), true);
                  },
                });
              }}
              className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}
              data-testid="api-token-confirm"
            >
              {revoke.isPending ? "Révocation…" : "Révoquer le jeton"}
            </button>
            <button type="button" onClick={close} className={`${buttonClass} border border-encre/20 text-encre ${focus}`}>
              Annuler
            </button>
          </div>
        </div>
      )}
    </li>
  );
}
