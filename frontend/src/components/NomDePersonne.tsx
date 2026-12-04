import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../api/client";
import { useOuvrirDirect } from "../api/messagerie";
import { useFichePersonne } from "../api/personCard";
import { lienMessagerie } from "../pages/messagerie/Fil";
import { Avatar } from "../ui/Avatar";

// Un nom qui ouvre la fiche de la personne, d'après la v1 (`person_cards`,
// fiche « profil » de Basecamp, 2026-10-06) : avatar, rôle dans le hub, nom,
// groupes, heure locale, absence, puis « Envoyer un message » et les chemins
// vers ce qu'elle fait (ses écrans React « activité » et « tâches », dans le
// hub où on l'a croisée). La fiche est lue dans le hub où on rencontre la
// personne. Panneau non modal : Échap le ferme et rend le focus au nom ; un
// clic ou un focus ailleurs le ferme aussi.

const focus = "focus-visible:outline-2 focus-visible:outline-white";
const action = `flex min-h-11 w-full items-center justify-center rounded-lg px-3 text-center text-sm text-white/90 no-underline hover:bg-white/15 hover:text-white ${focus}`;
const MARGE = 16;

type Props = { id: number; name: string; hubId: number; className?: string };

export function NomDePersonne({ id, name, hubId, className = "" }: Props) {
  const [ouverte, setOuverte] = useState(false);
  const bouton = useRef<HTMLButtonElement>(null);
  const cadre = useRef<HTMLSpanElement>(null);
  const panneau = useId();

  const fermer = (rendreFocus: boolean) => {
    setOuverte(false);
    if (rendreFocus) bouton.current?.focus();
  };

  useEffect(() => {
    if (!ouverte) return;
    const dehors = (e: PointerEvent) => {
      if (!cadre.current?.contains(e.target as Node)) setOuverte(false);
    };
    document.addEventListener("pointerdown", dehors);
    return () => document.removeEventListener("pointerdown", dehors);
  }, [ouverte]);

  return (
    <span
      ref={cadre}
      className="relative inline-block max-w-full align-baseline"
      onKeyDown={(e) => {
        if (e.key === "Escape" && ouverte) {
          e.stopPropagation();
          fermer(true);
        }
      }}
      onBlur={(e) => {
        if (ouverte && e.relatedTarget && !cadre.current?.contains(e.relatedTarget as Node)) setOuverte(false);
      }}
    >
      <button
        ref={bouton}
        type="button"
        aria-expanded={ouverte}
        aria-controls={ouverte ? panneau : undefined}
        aria-haspopup="dialog"
        onClick={() => setOuverte((o) => !o)}
        className={`cursor-pointer rounded-sm border-0 bg-transparent p-0 text-left font-bold text-inherit underline decoration-loam-300 underline-offset-2 hover:decoration-current focus-visible:outline-2 focus-visible:outline-brand-600 [overflow-wrap:anywhere] ${className}`}
        data-testid="person-name"
      >
        {name}
      </button>
      {ouverte && <Fiche id={id} name={name} hubId={hubId} panneau={panneau} fermer={() => fermer(true)} />}
    </span>
  );
}

function Fiche({ id, name, hubId, panneau, fermer }: { id: number; name: string; hubId: number; panneau: string; fermer: () => void }) {
  const requete = useFichePersonne(id, hubId, true);
  const f = requete.data;
  const titre = useRef<HTMLParagraphElement>(null);
  const boite = useRef<HTMLDivElement>(null);
  const [decalage, setDecalage] = useState(0);
  const titreId = `${panneau}-titre`;
  const ouvrir = useOuvrirDirect(hubId);
  const naviguer = useNavigate();
  const [refusPing, setRefusPing] = useState<string | null>(null);

  // Le panneau reste dans l'écran : décalé vers la gauche s'il dépasse à droite.
  // Le décalage est un `left`, pas un `transform` : Chrome compte la boîte non
  // transformée dans la largeur de la page, qui se mettait à défiler à 320 px.
  useLayoutEffect(() => {
    const r = boite.current?.getBoundingClientRect();
    if (!r) return;
    const depasse = r.right - (document.documentElement.clientWidth - MARGE);
    if (depasse > 0) setDecalage(-Math.min(depasse, Math.max(0, r.left - MARGE)));
  }, []);
  // Ouvert, le focus va au titre de la fiche (le nom), une fois : un
  // rafraîchissement de la fiche ne le reprend pas.
  useEffect(() => {
    titre.current?.focus();
  }, []);

  const pinger = () => {
    if (ouvrir.isPending) return;
    setRefusPing(null);
    ouvrir.mutate(
      { personnes: [id] },
      {
        onSuccess: (c) => naviguer(lienMessagerie("direct", c.id, hubId), { state: { focusTitre: true } }),
        onError: (e) =>
          setRefusPing(e instanceof ApiError && e.status === 403 ? "Tu ne peux pas écrire à cette personne." : "La conversation n'a pas pu s'ouvrir. Réessaie dans un instant."),
      },
    );
  };

  const moi = f?.me ?? false;
  const nom = f?.display_name ?? name;
  return (
    <div
      ref={boite}
      id={panneau}
      role="dialog"
      aria-labelledby={titreId}
      data-testid="person-card"
      style={decalage ? { left: `${decalage}px` } : undefined}
      className="absolute left-0 top-full z-50 mt-2 block w-[18.5rem] max-w-[calc(100vw-2rem)] overflow-hidden rounded-2xl bg-brand-600 text-left text-white shadow-xl ring-1 ring-black/10"
    >
      <div className="flex flex-col items-center px-5 pb-4 pt-6 text-center">
        <span aria-hidden="true" className="relative inline-block">
          {f?.avatar_url ? (
            <img src={f.avatar_url} alt="" className="h-24 w-24 rounded-full object-cover ring-2 ring-white/70" data-testid="person-card-avatar" />
          ) : (
            <Avatar name={f?.name ?? name} size={96} />
          )}
          {f?.away?.current && (
            <span
              className="absolute inset-x-0 bottom-3 mx-auto w-fit rounded bg-humus-300 px-2 text-xs font-extrabold uppercase tracking-wide text-loam-900"
              data-testid="person-card-away-tag"
            >
              {f.away.title}
            </span>
          )}
        </span>
        {f?.role && <span className="mt-2 rounded-full bg-white/90 px-2.5 py-0.5 text-xs font-bold text-brand-700">{f.role}</span>}
        <p ref={titre} id={titreId} tabIndex={-1} className="m-0 mt-3 text-xl font-bold leading-tight [overflow-wrap:anywhere] focus:outline-none">
          {f?.name ?? name}
        </p>
        {!f && !(requete.isError && requete.errorUpdateCount > 0) && (
          <p role="status" className="m-0 mt-2 text-sm text-white/80">
            Chargement de la fiche…
          </p>
        )}
        {!f && requete.isError && requete.errorUpdateCount > 0 && (
          <p role="alert" className="m-0 mt-2 text-sm font-bold text-white">
            {requete.error instanceof ApiError && requete.error.status === 404 ? "Cette personne n'a pas de fiche dans ce hub." : "La fiche n'a pas pu être chargée."}
          </p>
        )}
        {f && f.groups.length > 0 && <p className="m-0 mt-1 text-sm font-bold text-white/85 [overflow-wrap:anywhere]">{f.groups.join(" · ")}</p>}
        {f?.local_time && <p className="m-0 mt-1 text-sm text-white/80">{f.local_time}</p>}
        {f?.away && (
          <div className="mt-4 w-full rounded-lg border border-dashed border-humus-300 px-3 py-2" data-testid="person-card-away">
            <p className="m-0 text-sm font-bold">{f.away.title}</p>
            {f.away.dates && <p className="m-0 text-xs text-white/85">{f.away.dates}</p>}
            {f.away.message && <p className="m-0 mt-1 text-xs italic text-white/85 [overflow-wrap:anywhere]">{f.away.message}</p>}
          </div>
        )}
      </div>

      {f && (
        <ul className="m-0 list-none border-t border-white/15 p-2">
          {f.pingable && (
            <li>
              <button
                type="button"
                onClick={pinger}
                aria-disabled={ouvrir.isPending || undefined}
                className={`${action} cursor-pointer border-0 bg-white/10 font-bold text-white aria-disabled:opacity-60`}
              >
                Envoyer un message
              </button>
              {refusPing && (
                <p role="alert" className="m-0 px-3 py-1 text-center text-sm font-bold text-white">
                  {refusPing}
                </p>
              )}
            </li>
          )}
          <li>
            {moi ? (
              <Link to="/my/activity" className={action}>
                Ce que j'ai fait récemment
              </Link>
            ) : (
              <Link to={`/people/${f.id}/activity?hub=${hubId}`} className={action}>
                Ce que {nom} a fait récemment
              </Link>
            )}
          </li>
          <li>
            {moi ? (
              <Link to="/taches" className={action}>
                Mes tâches
              </Link>
            ) : (
              <Link to={`/people/${f.id}/tasks?hub=${hubId}`} className={action}>
                Les tâches de {nom}
              </Link>
            )}
          </li>
          <li>
            <Link to={`/everything/files?person=${f.id}`} className={action}>
              {moi ? "Mes fichiers partagés" : `Les fichiers partagés par ${nom}`}
            </Link>
          </li>
          {moi && (
            <>
              <li className="mt-2 border-t border-white/15 pt-2">
                <Link to="/account" className={action}>
                  Modifier mon profil
                </Link>
              </li>
              <li>
                <Link to="/account/preferences#absence" className={action}>
                  {f.away ? "Modifier mon absence" : "Signaler une absence"}
                </Link>
              </li>
            </>
          )}
        </ul>
      )}
      <button type="button" onClick={fermer} className={`${action} cursor-pointer border-0 border-t border-white/15 bg-transparent`}>
        Fermer
      </button>
    </div>
  );
}
