import { useEffect, useRef, useState } from "react";
import { ApiError } from "../api/client";
import type { Me } from "../api/me";
import { useBasculerBandeau, useQuitterPriseIdentite } from "../api/network";
import { useAlertText } from "../lib/announce";

// ISC-239/240 (#131) : LE BANDEAU PERMANENT DE LA PRISE D'IDENTITÉ, dans l'app
// (v1 `shared/_impersonation_banner`). Tant qu'on agit au nom d'un autre, chaque
// écran le dit : pour qui, dans quel hub, et « Quitter ». Comme en v1 (ISC-1364),
// il se REPLIE en languette sans jamais disparaître, et l'état est celui de la
// session, partagé avec les écrans v1. Quitter demande au serveur de rendre la
// session d'origine, puis l'écran recharge l'adresse qu'il rend.

const pastille =
  "inline-flex min-h-11 flex-none items-center justify-center rounded-full px-4 text-sm font-semibold focus-visible:outline-2 focus-visible:outline-ton-attention";

export function BandeauPriseIdentite({ prise }: { prise: NonNullable<Me["impersonation"]> }) {
  const quitter = useQuitterPriseIdentite();
  const basculer = useBasculerBandeau();
  const [erreur, setErreur, erreurN] = useAlertText();
  const reduire = useRef<HTMLButtonElement>(null);
  const languette = useRef<HTMLButtonElement>(null);
  // Après une bascule, le focus suit le bouton qui remplace celui qu'on vient
  // d'utiliser. On attend l'état que le serveur a rendu (`collapsed`) : la
  // relecture de /me arrive aux composants par le notifyManager de TanStack,
  // en différé, si bien que le rappel de la mutation peut passer AVANT le
  // rendu replié. Poser le focus à ce moment-là le donnait à « Réduire »,
  // aussitôt démonté, et le focus tombait sur BODY.
  const [attendu, setAttendu] = useState<boolean | null>(null);

  useEffect(() => {
    if (attendu === null || prise.collapsed !== attendu) return;
    setAttendu(null);
    (prise.collapsed ? languette : reduire).current?.focus();
  }, [prise.collapsed, attendu]);

  const sortir = () => {
    if (quitter.isPending) return;
    setErreur(null);
    quitter.mutate(undefined, {
      onSuccess: (r) => window.location.assign(r.redirect),
      onError: (err) =>
        // Plus de prise d'identité en cours (fermée ailleurs) : on recharge, il n'y a rien à quitter.
        err instanceof ApiError && err.code === "not_impersonating" ? window.location.assign("/app") : setErreur("La sortie n'a pas abouti : réessaie."),
    });
  };

  const replier = () => {
    if (basculer.isPending) return;
    setErreur(null);
    basculer.mutate(undefined, { onSuccess: (r) => setAttendu(r.collapsed) });
  };

  if (prise.collapsed) {
    return (
      // Dans le flux, au-dessus du contenu : la languette réserve sa hauteur et ne
      // recouvre jamais le titre de la page.
      <aside aria-label="Prise d'identité" className="-mt-6 mb-4 flex justify-center md:-mt-page-haut print:hidden">
        <button
          ref={languette}
          type="button"
          onClick={replier}
          aria-disabled={basculer.isPending || undefined}
          aria-label={`Rouvrir le bandeau de prise d'identité : tu agis en tant que ${prise.target_name}`}
          className="flex min-h-11 max-w-[14rem] items-center gap-1.5 rounded-b-xl border border-t-0 border-ton-attention/30 bg-tuile-ble px-3 text-xs font-bold text-ton-attention focus-visible:outline-2 focus-visible:outline-ton-attention"
          data-testid="prise-identite-languette"
        >
          <span className="truncate">{prise.target_name}</span>
        </button>
      </aside>
    );
  }

  return (
    // Collant à partir de la tablette seulement : sur un téléphone, il prendrait
    // une grande part de l'écran et cacherait l'élément qui reçoit le focus. La marge
    // négative annule celle de <main> : il touche le haut de l'écran, page défilée ou non.
    <aside
      aria-label="Prise d'identité"
      className="static -mx-3 -mt-6 mb-6 border-b border-ton-attention/30 bg-tuile-ble text-ton-attention md:sticky md:top-0 md:z-20 md:mx-0 md:-mt-page-haut md:mb-page-haut md:rounded-b-2xl md:border-x print:hidden"
      data-testid="prise-identite-bandeau"
    >
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2 px-4 py-2 text-sm">
        <p role="status" className="m-0 min-w-0 flex-1">
          Tu agis en tant que <strong>{prise.target_name}</strong> · <span className="font-medium">{prise.hub_name}</span>
        </p>
        <span className="flex flex-none items-center gap-2">
          <button
            ref={reduire}
            type="button"
            onClick={replier}
            aria-disabled={basculer.isPending || undefined}
            title="Réduire le bandeau en languette"
            className={`${pastille} border border-ton-attention/30 bg-tuile-ble text-ton-attention`}
          >
            Réduire
          </button>
          <button
            type="button"
            onClick={sortir}
            aria-disabled={quitter.isPending || undefined}
            className={`${pastille} bg-ton-attention text-white aria-disabled:cursor-wait`}
            data-testid="prise-identite-quitter"
          >
            {quitter.isPending ? "Sortie…" : "Quitter"}
          </button>
        </span>
      </div>
      {erreur && (
        <p key={erreurN} role="alert" className="m-0 px-4 pb-2 text-sm font-semibold text-alerte">
          {erreur}
        </p>
      )}
    </aside>
  );
}
