import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../api/client";
import { useOpenDirect } from "../api/messaging";
import { usePersonRecord } from "../api/personCard";
import { messagingLink } from "../pages/messaging/Thread";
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
const MARGIN = 16;

type Props = { id: number; name: string; hubId: number; className?: string };

export function PersonName({ id, name, hubId, className = "" }: Props) {
  const [open, setOpen] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  const frame = useRef<HTMLSpanElement>(null);
  const panel = useId();

  const close = (renderFocus: boolean) => {
    setOpen(false);
    if (renderFocus) button.current?.focus();
  };

  useEffect(() => {
    if (!open) return;
    const outside = (e: PointerEvent) => {
      if (!frame.current?.contains(e.target as Node)) setOpen(false);
    };
    document.addEventListener("pointerdown", outside);
    return () => document.removeEventListener("pointerdown", outside);
  }, [open]);

  return (
    <span
      ref={frame}
      className="relative inline-block max-w-full align-baseline"
      onKeyDown={(e) => {
        if (e.key === "Escape" && open) {
          e.stopPropagation();
          close(true);
        }
      }}
      onBlur={(e) => {
        if (open && e.relatedTarget && !frame.current?.contains(e.relatedTarget as Node)) setOpen(false);
      }}
    >
      <button
        ref={button}
        type="button"
        aria-expanded={open}
        aria-controls={open ? panel : undefined}
        aria-haspopup="dialog"
        onClick={() => setOpen((o) => !o)}
        className={`cursor-pointer rounded-sm border-0 bg-transparent p-0 text-left font-bold text-inherit underline decoration-encre/30 underline-offset-2 hover:decoration-current focus-visible:outline-2 focus-visible:outline-prune [overflow-wrap:anywhere] ${className}`}
        data-testid="person-name"
      >
        {name}
      </button>
      {open && <RecordView id={id} name={name} hubId={hubId} panel={panel} fermer={() => close(true)} />}
    </span>
  );
}

function RecordView({ id, name, hubId, panel, fermer: close }: { id: number; name: string; hubId: number; panel: string; fermer: () => void }) {
  const query = usePersonRecord(id, hubId, true);
  const f = query.data;
  const title = useRef<HTMLParagraphElement>(null);
  const box = useRef<HTMLDivElement>(null);
  const [offset, setOffset] = useState(0);
  const titleId = `${panel}-titre`;
  const open = useOpenDirect(hubId);
  const navigate = useNavigate();
  const [pingRefusal, setPingRefusal] = useState<string | null>(null);

  // Le panneau reste dans l'écran : décalé vers la gauche s'il dépasse à droite.
  // Le décalage est un `left`, pas un `transform` : Chrome compte la boîte non
  // transformée dans la largeur de la page, qui se mettait à défiler à 320 px.
  useLayoutEffect(() => {
    const r = box.current?.getBoundingClientRect();
    if (!r) return;
    const exceeded = r.right - (document.documentElement.clientWidth - MARGIN);
    if (exceeded > 0) setOffset(-Math.min(exceeded, Math.max(0, r.left - MARGIN)));
  }, []);
  // Ouvert, le focus va au titre de la fiche (le nom), une fois : un
  // rafraîchissement de la fiche ne le reprend pas.
  useEffect(() => {
    title.current?.focus();
  }, []);

  const ping = () => {
    if (open.isPending) return;
    setPingRefusal(null);
    open.mutate(
      { personnes: [id] },
      {
        onSuccess: (c) => navigate(messagingLink("direct", c.id, hubId), { state: { focusTitre: true } }),
        onError: (e) =>
          setPingRefusal(e instanceof ApiError && e.status === 403 ? "Tu ne peux pas écrire à cette personne." : "La conversation n'a pas pu s'ouvrir. Réessaie dans un instant."),
      },
    );
  };

  const me = f?.me ?? false;
  const displayName = f?.display_name ?? name;
  return (
    <div
      ref={box}
      id={panel}
      role="dialog"
      aria-labelledby={titleId}
      data-testid="person-card"
      style={offset ? { left: `${offset}px` } : undefined}
      className="absolute left-0 top-full z-50 mt-2 block w-[18.5rem] max-w-[calc(100vw-2rem)] overflow-hidden rounded-2xl bg-encre text-left text-white shadow-xl ring-1 ring-black/10"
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
              className="absolute inset-x-0 bottom-3 mx-auto w-fit rounded bg-point-miel px-2 text-xs font-extrabold uppercase tracking-wide text-encre"
              data-testid="person-card-away-tag"
            >
              {f.away.title}
            </span>
          )}
        </span>
        {f?.role && <span className="mt-2 rounded-full bg-white/90 px-2.5 py-0.5 text-xs font-bold text-prune">{f.role}</span>}
        <p ref={title} id={titleId} tabIndex={-1} className="m-0 mt-3 text-xl font-bold leading-tight [overflow-wrap:anywhere] focus:outline-none">
          {f?.name ?? name}
        </p>
        {!f && !(query.isError && query.errorUpdateCount > 0) && (
          <p role="status" className="m-0 mt-2 text-sm text-white/80">
            Chargement de la fiche…
          </p>
        )}
        {!f && query.isError && query.errorUpdateCount > 0 && (
          <p role="alert" className="m-0 mt-2 text-sm font-bold text-white">
            {query.error instanceof ApiError && query.error.status === 404 ? "Cette personne n'a pas de fiche dans ce hub." : "La fiche n'a pas pu être chargée."}
          </p>
        )}
        {f && f.groups.length > 0 && <p className="m-0 mt-1 text-sm font-bold text-white/85 [overflow-wrap:anywhere]">{f.groups.join(" · ")}</p>}
        {f?.local_time && <p className="m-0 mt-1 text-sm text-white/80">{f.local_time}</p>}
        {f?.away && (
          <div className="mt-4 w-full rounded-lg border border-dashed border-ton-attention/30 px-3 py-2" data-testid="person-card-away">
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
                onClick={ping}
                aria-disabled={open.isPending || undefined}
                className={`${action} cursor-pointer border-0 bg-white/10 font-bold text-white aria-disabled:opacity-60`}
              >
                Envoyer un message
              </button>
              {pingRefusal && (
                <p role="alert" className="m-0 px-3 py-1 text-center text-sm font-bold text-white">
                  {pingRefusal}
                </p>
              )}
            </li>
          )}
          <li>
            {me ? (
              <Link to="/my/activity" className={action}>
                Ce que j'ai fait récemment
              </Link>
            ) : (
              <Link to={`/people/${f.id}/activity?hub=${hubId}`} className={action}>
                Ce que {displayName} a fait récemment
              </Link>
            )}
          </li>
          <li>
            {me ? (
              <Link to="/my/tasks" className={action}>
                Mes tâches
              </Link>
            ) : (
              <Link to={`/people/${f.id}/tasks?hub=${hubId}`} className={action}>
                Les tâches de {displayName}
              </Link>
            )}
          </li>
          <li>
            <Link to={`/everything/files?person=${f.id}`} className={action}>
              {me ? "Mes fichiers partagés" : `Les fichiers partagés par ${displayName}`}
            </Link>
          </li>
          {me && (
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
      <button type="button" onClick={close} className={`${action} cursor-pointer border-0 border-t border-white/15 bg-transparent`}>
        Fermer
      </button>
    </div>
  );
}
