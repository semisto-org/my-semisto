import { useEffect, useRef, useState } from "react";
import { useReglagesJetons, useRevoquerJeton, type Jeton } from "../../api/hubSimples";
import { bouton, CadreReglages, carte, focus, lienDiscret, useAdminDuHub } from "./CadreReglages";
import { Annonce, raison, useMessage } from "./Simples";

// Les jetons API du hub, la vue d'administration (v1 `/hub_settings/api_tokens`) :
// qui détient un jeton sur ce hub, de quoi il est capable, quand il a servi, et
// la révocation, confirmée dans la page. L'émission reste au compte de chacun :
// un jeton n'accorde que les droits de la personne qui l'émet. Admins du hub.

export function Jetons() {
  const admin = useAdminDuHub();
  const requete = useReglagesJetons(admin === true);
  const [message, dire, alerte] = useMessage();
  return (
    <CadreReglages titre="Jetons API" ecran="jetons" admin={admin} requete={requete}>
      {(d) => (
        <>
          <p className="m-0 max-w-2xl text-loam-700">
            Les jetons qui ouvrent l'API sur ce hub. Chacun n'accorde que les droits de la personne qui l'a émis ; le révoquer coupe tout de suite ce qui s'en
            sert.
          </p>
          <Annonce message={message} alerte={alerte} />
          {d.jetons.length === 0 ? (
            <p className="m-0 rounded-xl border border-dashed border-loam-900/20 px-4 py-6 text-center text-loam-700">Aucun jeton sur ce hub.</p>
          ) : (
            <ul className={`${carte} m-0 flex list-none flex-col divide-y divide-loam-900/10 p-0`} aria-label="Jetons du hub" data-testid="jetons-liste">
              {d.jetons.map((j) => (
                <LigneJeton key={j.id} j={j} dire={dire} />
              ))}
            </ul>
          )}
          <a href={d.emettre_url} className={lienDiscret}>
            Émettre ton propre jeton, dans ton compte
          </a>
        </>
      )}
    </CadreReglages>
  );
}

function LigneJeton({ j, dire }: { j: Jeton; dire: (texte: string, refus?: boolean) => void }) {
  const [confirmer, setConfirmer] = useState(false);
  const revoquer = useRevoquerJeton();
  const declencheur = useRef<HTMLButtonElement>(null);
  const question = useRef<HTMLParagraphElement>(null);
  const etat = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    if (confirmer) question.current?.focus();
  }, [confirmer]);
  const fermer = () => {
    setConfirmer(false);
    window.setTimeout(() => declencheur.current?.focus(), 0);
  };
  const actif = !j.revoque && !j.expire;

  return (
    <li className="flex flex-col gap-3 px-4 py-3" data-testid="jeton" data-jeton-id={j.id}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 flex-1">
          <p className="m-0 break-words font-bold text-loam-900">
            {j.nom}
            {j.personne && <span className="font-normal text-loam-700"> · {j.personne}</span>}
          </p>
          <p className="m-0 mt-1 flex flex-wrap gap-1.5" aria-label="Interfaces ouvertes">
            {j.scopes.map((s) => (
              <span key={s} className="rounded-full bg-loam-900/5 px-2 py-0.5 text-xs font-semibold text-loam-700">
                {s}
              </span>
            ))}
          </p>
          <p className="m-0 mt-1 text-sm text-loam-600">
            {j.dernier_usage} ·{" "}
            <span ref={etat} tabIndex={-1} className="focus:outline-none" data-testid="jeton-etat">
              {j.revoque ? "Révoqué" : j.expire ? "Expiré" : "Actif"}
            </span>
          </p>
        </div>
        {actif && !confirmer && (
          <button
            ref={declencheur}
            type="button"
            onClick={() => setConfirmer(true)}
            className={`${bouton} flex-none border border-danger-500/40 text-danger-700`}
            aria-label={`Révoquer le jeton « ${j.nom} »`}
            data-testid="jeton-revoquer"
          >
            Révoquer
          </button>
        )}
      </div>
      {confirmer && (
        <div
          role="group"
          aria-labelledby={`jeton-${j.id}-question`}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              fermer();
            }
          }}
          className="rounded-2xl border-2 border-danger-500/40 bg-danger-50 p-4"
          data-testid="jeton-confirmation"
        >
          <p id={`jeton-${j.id}-question`} ref={question} tabIndex={-1} className="m-0 break-words font-bold text-danger-700 focus:outline-none">
            Révoquer « {j.nom} » ? Ce qui s'en sert perd l'accès tout de suite. C'est définitif.
          </p>
          <div className="mt-3 flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={revoquer.isPending}
              onClick={() => {
                if (revoquer.isPending) return;
                revoquer.mutate(j.id, {
                  onSuccess: () => {
                    setConfirmer(false);
                    dire(`Jeton « ${j.nom} » révoqué.`);
                    window.setTimeout(() => etat.current?.focus(), 0);
                  },
                  onError: (x) => {
                    setConfirmer(false);
                    dire(raison(x, "Le jeton n'a pas été révoqué. Réessaie."), true);
                  },
                })
              }}
              className={`${bouton} bg-danger-700 text-white aria-disabled:opacity-60`}
              data-testid="jeton-confirmer"
            >
              {revoquer.isPending ? "Révocation…" : "Révoquer le jeton"}
            </button>
            <button type="button" onClick={fermer} className={`${bouton} border border-loam-900/20 text-loam-900 ${focus}`}>
              Annuler
            </button>
          </div>
        </div>
      )}
    </li>
  );
}
