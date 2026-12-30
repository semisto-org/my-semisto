import { useEffect, useId, useLayoutEffect, useMemo, useRef, useState, type CSSProperties, type FormEvent, type KeyboardEvent, type ReactNode, type RefObject } from "react";
import { createPortal } from "react-dom";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import {
  useArchiveDirect,
  useCreateChannel,
  useFavorite,
  useManageChannel,
  useManageDirect,
  useOpenDirect,
  usePeople,
  useProjectsForChannel,
  useMute,
  type Conversation,
} from "../../api/messaging";
import { SearchableList } from "../../ui/SearchableList";
import { Icon, type IconName } from "../../ui/Icon";
import { CoverDialog, FileDialog } from "./DirectActions";

// Gérer ses conversations, comme la v1 :
// - « Nouveau message direct » (le sélecteur `pings/_composer`) : choisir une
//   ou plusieurs personnes parmi celles à qui l'on peut écrire, et la
//   conversation qui les réunit déjà se rouvre ;
// - le menu ··· d'une conversation (`messagerie/_entete`, `pings/show`) :
//   mettre en sourdine ou réactiver ; pour un message direct, voir tous ses
//   fichiers, renommer le groupe et poser son image, ajouter quelqu'un,
//   quitter, archiver pour tout le monde ;
// - les favoris (2026-12-23) : l'étoile à côté du nom, et la même chose dans
//   le menu ··· ; un favori monte dans la section « Favoris » de la colonne ;
// - la pastille « En ligne » d'une personne ;
// - les canaux (`messaging_channels`, `campfires#destroy`, `tools#update`) :
//   créer dans un projet dont on est membre, renommer, supprimer.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold ${focus}`;
export const field = `min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`;
const flat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();
const SMALL_SCREEN = "(max-width: 639px)";
const smallScreen = () => typeof window.matchMedia === "function" && window.matchMedia(SMALL_SCREEN).matches;
// Un écran tactile : y poser le focus dans un champ ouvre le clavier, qui
// cache la moitié de la feuille avant qu'on ait rien lu.
const touch = () => typeof window.matchMedia === "function" && window.matchMedia("(pointer: coarse)").matches;
// Attendre que la frappe se pose avant de demander au serveur.
const KEYSTROKE_WAITING = 250;

// ── La pastille « En ligne » ────────────────────────────────────────────────
// `visible` écrit « en ligne » à côté (en-tête d'une conversation à deux) :
// la couleur seule ne dit rien à qui ne la distingue pas.
// The star next to the conversation name: adds it to, or removes it from,
// the « Favoris » section at the top of the list. Not on an archived channel.
export function FavoriteButton({ hubId, c, say }: { hubId: number | null; c: Conversation; say: (sentence: string) => void }) {
  const favorite = useFavorite(hubId);
  if (c.archive) return null;
  const is = Boolean(c.favori);
  const label = is ? "Retirer des favoris" : "Ajouter aux favoris";
  return (
    <button
      type="button"
      aria-pressed={is}
      aria-label="Favori"
      title={label}
      disabled={favorite.isPending}
      onClick={() => toggleFavorite(favorite, c, say)}
      className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune md:h-7 md:w-7 md:rounded-icone ${
        is ? "text-point-miel [&_path]:fill-current" : "text-texte-discret hover:text-encre"
      }`}
    >
      <Icon name="star" size={16} />
    </button>
  );
}

function toggleFavorite(favorite: ReturnType<typeof useFavorite>, c: Conversation, say: (sentence: string) => void) {
  const is = Boolean(c.favori);
  favorite.mutate(
    { lieu: c.lieu, id: c.id, favori: !is },
    {
      onSuccess: () => say(is ? "Retiré des favoris." : "Ajouté aux favoris : tu le retrouves tout en haut de la liste."),
      onError: () => say("Le favori n'a pas pu être changé. Réessaie."),
    },
  );
}

export function OnlineBadge({ enLigne: online, visible = false }: { enLigne: boolean; visible?: boolean }) {
  if (!online) return null;
  const point = <span aria-hidden="true" title="En ligne" className="inline-block h-2 w-2 flex-none rounded-full bg-ton-succes" />;
  if (visible)
    return (
      <span className="inline-flex flex-none items-center gap-1 text-sm font-bold text-ton-succes">
        {point}
        {" en ligne"}
      </span>
    );
  return (
    <span className="inline-flex flex-none items-center">
      {point}
      <span className="sr-only"> (en ligne)</span>
    </span>
  );
}

// ── Une fenêtre de dialogue ─────────────────────────────────────────────────
// Modale en portail (feuille posée en bas sur un petit écran), titre, focus
// au premier champ (au titre sur un écran tactile), Tab piégé, Échap et le
// fond la ferment, et le focus revient à ce qui l'a ouverte, sauf si
// `withoutBack` est levé : celui qui ferme pose alors le focus ailleurs.
export function Dialog({
  titre: title,
  fermer: close,
  retour: back,
  withoutBack,
  children,
}: {
  titre: string;
  fermer: () => void;
  retour?: RefObject<HTMLElement | null>;
  withoutBack?: RefObject<boolean>;
  children: ReactNode;
}) {
  const box = useRef<HTMLDivElement>(null);
  const header = useRef<HTMLHeadingElement>(null);
  const titleId = useId();
  const [sheet] = useState(smallScreen);
  const opener = useRef<HTMLElement | null>(null);
  const [frame, setFrame] = useState<CSSProperties | undefined>(undefined);

  useEffect(() => {
    opener.current = back?.current ?? (document.activeElement as HTMLElement | null);
    // Le premier champ, sinon le titre (un contenu encore en chargement pose
    // son champ lui-même, voir `useFieldToLoading`) ; au doigt, le titre,
    // pour ne pas ouvrir le clavier d'emblée.
    const first = touch() ? header.current : (box.current?.querySelector<HTMLElement>("input, textarea, select") ?? header.current);
    first?.focus({ preventScroll: true });
    const guard = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = guard;
      const o = opener.current;
      if (!withoutBack?.current && o?.isConnected) o.focus({ preventScroll: true });
    };
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // La feuille reste dans la partie visible de l'écran quand le clavier
  // s'ouvre : bornée par `visualViewport`, elle remonte au-dessus de lui.
  useEffect(() => {
    const vv = window.visualViewport;
    if (!sheet || !vv) return;
    const align = () =>
      setFrame({
        maxHeight: Math.round(vv.height * 0.9),
        marginBottom: Math.max(0, Math.round(window.innerHeight - vv.height - vv.offsetTop)),
      });
    align();
    vv.addEventListener("resize", align);
    vv.addEventListener("scroll", align);
    return () => {
      vv.removeEventListener("resize", align);
      vv.removeEventListener("scroll", align);
    };
  }, [sheet]);

  const keyboard = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      close();
    } else if (e.key === "Tab") {
      const taken = [...(box.current?.querySelectorAll<HTMLElement>("input, textarea, select, button, a[href]") ?? [])].filter(
        (x) => !x.hasAttribute("disabled") && x.offsetParent !== null,
      );
      const first = taken[0];
      const last = taken[taken.length - 1];
      if (e.shiftKey && document.activeElement === first) {
        e.preventDefault();
        last?.focus();
      } else if (!e.shiftKey && document.activeElement === last) {
        e.preventDefault();
        first?.focus();
      }
    }
  };

  return createPortal(
    <div
      className={`fixed inset-0 z-[60] flex bg-encre/40 ${sheet ? "items-end" : "items-center justify-center p-4"}`}
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) close();
      }}
    >
      <div
        ref={box}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        onKeyDown={keyboard}
        data-sheet={sheet || undefined}
        style={frame}
        className={`flex max-h-[90dvh] w-full flex-col gap-3 overflow-y-auto bg-white p-4 shadow-2xl ${sheet ? "rounded-t-2xl pb-[max(1rem,env(safe-area-inset-bottom))]" : "max-w-md rounded-2xl"}`}
      >
        <div className="flex items-center gap-2">
          <h2 id={titleId} ref={header} tabIndex={-1} className="m-0 min-w-0 flex-1 text-lg font-black text-encre focus:outline-none">
            {title}
          </h2>
          <button type="button" onClick={close} aria-label="Fermer" title="Fermer" className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste ${focus}`}>
            <span aria-hidden="true">✕</span>
          </button>
        </div>
        {children}
      </div>
    </div>,
    document.body,
  );
}

// Un champ qui n'apparaît qu'une fois des données chargées prend le focus à
// ce moment-là, si le focus est encore sur le titre du dialogue (jamais au
// doigt : le clavier s'ouvrirait).
function useFieldToLoading(ready: boolean, id: string) {
  const done = useRef(false);
  useEffect(() => {
    if (!ready || done.current || touch()) return;
    done.current = true;
    const active = document.activeElement;
    if (active instanceof HTMLElement && active.tagName === "H2" && active.closest('[role="dialog"]')) {
      document.getElementById(id)?.focus({ preventScroll: true });
    }
  }, [ready, id]);
}

// ── Le sélecteur de personnes ──────────────────────────────────────────────
// Un nom filtre la liste à la frappe (accents et casse ignorés) : tout de
// suite sur ce qu'on a, puis au serveur une fois la frappe posée, car la
// liste est plafonnée et un grand hub n'y tient pas en entier. Chaque
// personne est une case à cocher ; les choisies restent en tête, en jetons
// qu'un ✕ retire, et le focus passe alors au jeton voisin.
export function PeopleChoice({
  hubId,
  exclude,
  chosen,
  toggle,
  aSingle = false,
}: {
  hubId: number | null;
  exclude?: ReadonlySet<number>;
  chosen: number[];
  toggle: (id: number, name: string) => void;
  aSingle?: boolean;
}) {
  const [filter, setFilter] = useState("");
  const [request, setRequest] = useState("");
  useEffect(() => {
    // Vider le champ ramène toute la liste sans attendre.
    const t = window.setTimeout(() => setRequest(filter.trim()), filter.trim() ? KEYSTROKE_WAITING : 0);
    return () => window.clearTimeout(t);
  }, [filter]);
  const query = usePeople(hubId, request, true);
  const people = useMemo(() => (query.data ?? []).filter((p) => !exclude?.has(p.id)), [query.data, exclude]);
  // Les noms des choisies survivent à une recherche qui ne les ramène plus.
  const known = useRef(new Map<number, string>());
  for (const p of people) known.current.set(p.id, p.name);
  const nameOf = (id: number) => known.current.get(id) ?? "";

  const listId = useId();
  const reason = flat(filter.trim());
  const visible = reason ? people.filter((p) => flat(p.name).includes(reason)) : people;
  const loading = query.isPending;
  const inRoute = query.isFetching || request !== filter.trim();

  const search = useRef<HTMLInputElement>(null);
  const tokens = useRef<HTMLUListElement>(null);
  const [announcement, setAnnouncement] = useState("");
  // undefined : rien à poser ; null : le champ de recherche ; un id : ce jeton.
  const next = useRef<number | null | undefined>(undefined);
  const remove = (id: number, i: number) => {
    const remainder = chosen.filter((x) => x !== id);
    // Le jeton suivant, sinon le précédent, sinon le champ de recherche.
    next.current = remainder[i] ?? remainder[i - 1] ?? null;
    setAnnouncement(`${nameOf(id)} retiré.`);
    toggle(id, nameOf(id));
  };
  useLayoutEffect(() => {
    if (next.current === undefined) return;
    const target = next.current;
    next.current = undefined;
    if (target === null) search.current?.focus({ preventScroll: true });
    else tokens.current?.querySelector<HTMLElement>(`[data-token="${target}"]`)?.focus({ preventScroll: true });
  }, [chosen]);

  return (
    <div className="flex flex-col gap-2">
      <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
        Chercher une personne
        <input
          ref={search}
          type="search"
          value={filter}
          onChange={(e) => setFilter(e.target.value)}
          placeholder="Un nom…"
          aria-controls={listId}
          autoComplete="off"
          className={`${field} font-normal`}
        />
      </label>
      {!aSingle && chosen.length > 0 && (
        <ul ref={tokens} aria-label="Personnes choisies" className="m-0 flex list-none flex-wrap gap-1 p-0">
          {chosen.map((id, i) => (
            <li key={id}>
              <button
                type="button"
                data-token={id}
                onClick={() => remove(id, i)}
                aria-label={`Retirer ${nameOf(id)}`}
                className={`inline-flex min-h-11 items-center gap-1 rounded-full bg-tuile-lavande px-3 text-sm font-bold text-encre hover:bg-encre/10 ${focus}`}
              >
                {nameOf(id)}
                <span aria-hidden="true">✕</span>
              </button>
            </li>
          ))}
        </ul>
      )}
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <p role="status" className="sr-only">
        {loading || inRoute ? "" : reason ? `${visible.length} personne${visible.length > 1 ? "s" : ""} trouvée${visible.length > 1 ? "s" : ""}.` : ""}
      </p>
      {query.isError && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          Impossible de charger les personnes.
        </p>
      )}
      {loading ? (
        <p className="m-0 text-sm text-texte-discret">Chargement des personnes…</p>
      ) : visible.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">
          {inRoute ? "Recherche…" : !reason ? "Personne à qui écrire pour l'instant." : `Personne ne correspond à « ${filter.trim()} ».`}
        </p>
      ) : (
        <ul id={listId} aria-label="Personnes" aria-busy={inRoute || undefined} className="relative m-0 max-h-[min(18rem,40dvh)] list-none overflow-y-auto rounded-lg border border-encre/10 p-1">
          {visible.map((p) => (
            <li key={p.id}>
              <label className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg px-2 text-[15px] text-encre hover:bg-survol-liste has-[:checked]:bg-tuile-lavande has-[:checked]:font-bold">
                <input
                  type={aSingle ? "radio" : "checkbox"}
                  name={aSingle ? listId : undefined}
                  checked={chosen.includes(p.id)}
                  onChange={() => toggle(p.id, p.name)}
                  className={`h-5 w-5 flex-none accent-prune ${focus}`}
                />
                <span className="min-w-0 flex-1 truncate">{p.name}</span>
                <OnlineBadge enLigne={Boolean(p.en_ligne)} />
              </label>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

// A 29 px icon button with its dark tooltip below (like ui/Button IconButton),
// which keeps a ref so the dialog can give the focus back to it.
function IconButton({ ref, libelle: label, icon, onClick, full = false }: { ref: RefObject<HTMLButtonElement | null>; libelle: string; icon: IconName; onClick: () => void; full?: boolean }) {
  return (
    <button
      ref={ref}
      type="button"
      onClick={onClick}
      aria-haspopup="dialog"
      aria-label={label}
      className={`group relative inline-flex h-[29px] w-[29px] flex-none items-center justify-center rounded-icone transition-colors ${full ? "bg-encre text-white hover:bg-prune" : "text-encre-douce hover:bg-survol-liste hover:text-encre"} ${focus}`}
    >
      <Icon name={icon} size={16} />
      <span aria-hidden="true" className="absolute right-0 top-full z-50 hidden pt-2 group-hover:block group-focus-visible:block">
        <span className="block whitespace-nowrap rounded-md bg-encre px-[9px] py-1.5 text-pastille font-bold leading-tight text-white shadow-infobulle">{label}</span>
      </span>
    </button>
  );
}

// ── Nouveau message direct ────────────────────────────────────────────────
export function NewDirect({ hubId, lien: link, compact = false }: { hubId: number | null; lien: (id: number) => string; compact?: boolean }) {
  const [open, setOpen] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  return (
    <>
      {compact ? (
        <IconButton ref={trigger} libelle="Nouveau message direct" icon="newMessage" onClick={() => setOpen(true)} full />
      ) : (
        <button
          ref={trigger}
          type="button"
          onClick={() => setOpen(true)}
          aria-haspopup="dialog"
          className={`inline-flex min-h-11 items-center gap-1 rounded-lg px-2 text-xs font-bold text-prune hover:bg-survol-liste ${focus}`}
        >
          <span aria-hidden="true" className="text-base leading-none">
            +
          </span>
          Nouveau message direct
        </button>
      )}
      {open && <NewDirectDialog hubId={hubId} lien={link} fermer={() => setOpen(false)} retour={trigger} />}
    </>
  );
}

function NewDirectDialog({ hubId, lien: link, fermer: close, retour: back }: { hubId: number | null; lien: (id: number) => string; fermer: () => void; retour: RefObject<HTMLElement | null> }) {
  const withoutBack = useRef(false);
  const open = useOpenDirect(hubId);
  const navigate = useNavigate();
  const [chosen, setChosen] = useState<number[]>([]);
  const [name, setName] = useState("");
  const [error, setError] = useState<string | null>(null);
  const toggle = (id: number) => {
    setError(null);
    setChosen((c) => (c.includes(id) ? c.filter((x) => x !== id) : [...c, id]));
  };
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (open.isPending) return;
    if (chosen.length === 0) return setError("Choisis au moins une personne à qui écrire.");
    open.mutate(
      { personnes: chosen, nom: chosen.length > 1 ? name.trim() : "" },
      {
        onSuccess: (c) => {
          // Le focus ne revient pas au bouton : la conversation ouverte le
          // prend sur son titre (#fil-titre), une fois chargée.
          withoutBack.current = true;
          close();
          navigate(link(c.id), { state: { focusTitre: true } });
        },
        onError: (err) =>
          setError(err instanceof ApiError && err.code === "users_not_pingable" ? "Tu ne peux pas écrire à l'une de ces personnes." : "La conversation n'a pas pu s'ouvrir. Réessaie."),
      },
    );
  };
  return (
    <Dialog titre="Nouveau message direct" fermer={close} retour={back} withoutBack={withoutBack}>
      <form onSubmit={send} className="flex flex-col gap-3">
        <PeopleChoice hubId={hubId} chosen={chosen} toggle={toggle} />
        {chosen.length > 1 && (
          <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
            Nom du groupe (facultatif)
            <input value={name} onChange={(e) => setName(e.target.value)} maxLength={80} className={`${field} font-normal`} />
          </label>
        )}
        {error && (
          <p role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={close} className={`${buttonClass} text-encre-douce underline`}>
            Annuler
          </button>
          <button type="submit" aria-disabled={open.isPending || chosen.length === 0} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {open.isPending ? "Ouverture…" : "Écrire"}
          </button>
        </div>
      </form>
    </Dialog>
  );
}

// ── Nouveau canal ──────────────────────────────────────────────────────────
// Comme `messaging_channels#new` : le projet (seulement ceux dont on est
// membre), puis le nom ; le canal créé s'ouvre, le focus sur son titre.
export function NewChannel({ hubId, lien: link, compact = false }: { hubId: number | null; lien: (id: number) => string; compact?: boolean }) {
  const [open, setOpen] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  return (
    <>
      {compact ? (
        <IconButton ref={trigger} libelle="Nouveau canal" icon="channel" onClick={() => setOpen(true)} />
      ) : (
        <button
          ref={trigger}
          type="button"
          onClick={() => setOpen(true)}
          aria-haspopup="dialog"
          className={`inline-flex min-h-11 items-center gap-1 rounded-lg px-2 text-xs font-bold text-prune hover:bg-survol-liste ${focus}`}
        >
          <span aria-hidden="true" className="text-base leading-none">
            +
          </span>
          Nouveau canal
        </button>
      )}
      {open && <NewChannelDialog hubId={hubId} lien={link} fermer={() => setOpen(false)} retour={trigger} />}
    </>
  );
}

function NewChannelDialog({ hubId, lien: link, fermer: close, retour: back }: { hubId: number | null; lien: (id: number) => string; fermer: () => void; retour: RefObject<HTMLElement | null> }) {
  const projects = useProjectsForChannel(hubId, true);
  const create = useCreateChannel(hubId);
  const navigate = useNavigate();
  const withoutBack = useRef(false);
  const [project, setProject] = useState("");
  const [name, setName] = useState("");
  const [error, setError] = useState<string | null>(null);
  const list = projects.data?.projets ?? [];
  useFieldToLoading(list.length > 0, "nouveau-canal-projet");
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    if (!project) return setError("Choisis le projet du canal.");
    if (!name.trim()) return setError("Donne un nom au canal.");
    create.mutate(
      { projet: Number(project), nom: name.trim() },
      {
        onSuccess: (c) => {
          withoutBack.current = true;
          close();
          navigate(link(c.id), { state: { focusTitre: true } });
        },
        onError: (err) =>
          setError(
            err instanceof ApiError && err.code === "project_required"
              ? "Choisis le projet du canal."
              : err instanceof ApiError && err.code === "name_required"
                ? "Donne un nom au canal."
                : "Le canal n'a pas pu être créé. Réessaie.",
          ),
      },
    );
  };
  return (
    <Dialog titre="Nouveau canal" fermer={close} retour={back} withoutBack={withoutBack}>
      {projects.isPending ? (
        <p className="m-0 text-sm text-texte-discret">Chargement des projets…</p>
      ) : projects.isError ? (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          Impossible de charger les projets.
        </p>
      ) : list.length === 0 || !projects.data?.offert ? (
        <p className="m-0 text-[15px] text-encre-douce">Tu n'es membre d'aucun projet actif. Pour créer un canal, il faut d'abord faire partie du projet.</p>
      ) : (
        <form onSubmit={send} className="flex flex-col gap-3">
          <div className="flex flex-col gap-1">
            <SearchableList
              etiquette="Projet"
              visibleLabel="text-sm font-bold text-encre-douce"
              inputId="nouveau-canal-projet"
              describedBy="nouveau-canal-projet-aide"
              options={[{ valeur: "", libelle: "Choisir un projet…" }, ...list.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
              valeur={project}
              onChoose={(v) => {
                setError(null);
                setProject(v);
              }}
            />
            <span id="nouveau-canal-projet-aide" className="text-sm font-normal text-texte-discret">
              Seuls les projets dont tu es membre sont proposés.
            </span>
          </div>
          <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
            Nom du canal
            <input
              value={name}
              onChange={(e) => {
                setError(null);
                setName(e.target.value);
              }}
              maxLength={80}
              placeholder="ex. organisation, idées, logistique"
              className={`${field} font-normal`}
            />
          </label>
          {error && (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              {error}
            </p>
          )}
          <div className="flex flex-wrap justify-end gap-2">
            <button type="button" onClick={close} className={`${buttonClass} text-encre-douce underline`}>
              Annuler
            </button>
            <button type="submit" aria-disabled={create.isPending} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
              {create.isPending ? "Création…" : "Créer le canal"}
            </button>
          </div>
        </form>
      )}
    </Dialog>
  );
}

// ── Le menu ··· d'une conversation ────────────────────────────────────────
type Item = { cle: string; libelle: string; agir: () => void; danger?: boolean };

function MenuInPortal({ etiquette: label, items }: { etiquette: string; items: Item[] }) {
  const [open, setOpen] = useState(false);
  const [sheet, setSheet] = useState(false);
  const [place, setPlace] = useState<CSSProperties>({ visibility: "hidden" });
  const trigger = useRef<HTMLButtonElement>(null);
  const list = useRef<HTMLDivElement>(null);
  const entries = () => [...(list.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  useLayoutEffect(() => {
    if (!open || sheet) return;
    const align = () => {
      const b = trigger.current?.getBoundingClientRect();
      const h = list.current?.offsetHeight ?? 0;
      if (!b) return;
      const margin = 8;
      const top = window.innerHeight - b.bottom - margin >= h + 4 ? b.bottom + 4 : Math.max(margin, b.top - h - 4);
      setPlace({ position: "fixed", top, right: Math.max(margin, window.innerWidth - b.right) });
    };
    align();
    window.addEventListener("resize", align);
    return () => window.removeEventListener("resize", align);
  }, [open, sheet]);

  const focusSet = useRef(false);
  useLayoutEffect(() => {
    if (!open) {
      focusSet.current = false;
      return;
    }
    if (focusSet.current || (!sheet && place.visibility === "hidden")) return;
    focusSet.current = true;
    entries()[0]?.focus({ preventScroll: true });
  }, [open, sheet, place]);

  useEffect(() => {
    if (!open || sheet) return;
    const outside = (e: MouseEvent) => {
      const target = e.target as Node;
      if (!list.current?.contains(target) && !trigger.current?.contains(target)) setOpen(false);
    };
    document.addEventListener("mousedown", outside);
    return () => document.removeEventListener("mousedown", outside);
  }, [open, sheet]);

  const close = () => {
    setOpen(false);
    trigger.current?.focus();
  };
  const keyboard = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = entries();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const go = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown") go(i + 1);
    else if (e.key === "ArrowUp") go(i - 1);
    else if (e.key === "Home") go(0);
    else if (e.key === "End") go(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      close();
    }
  };

  const classe = `flex min-h-11 w-full items-center px-4 text-left text-[15px] hover:bg-survol-liste ${focus}`;
  return (
    <>
      <button
        ref={trigger}
        type="button"
        aria-haspopup="menu"
        aria-expanded={open}
        aria-label={label}
        title={label}
        onClick={() => {
          if (!open) {
            setSheet(smallScreen());
            setPlace({ visibility: "hidden" });
          }
          setOpen((o) => !o);
        }}
        className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste md:h-[29px] md:w-[29px] md:rounded-icone md:border md:border-encre/20 md:bg-white md:text-prune md:hover:bg-canevas md:hover:text-encre-douce text-xl leading-none md:text-base ${focus}`}
      >
        <span aria-hidden="true">···</span>
      </button>
      {open &&
        createPortal(
          <>
            {sheet && <div aria-hidden="true" onClick={close} className="fixed inset-0 z-40 bg-encre/30" />}
            <div
              ref={list}
              role="menu"
              aria-label={label}
              onKeyDown={keyboard}
              data-sheet={sheet || undefined}
              style={sheet ? undefined : place}
              className={
                sheet
                  ? "fixed inset-x-0 bottom-0 z-50 rounded-t-2xl border-t border-encre/10 bg-white pb-[max(0.5rem,env(safe-area-inset-bottom))] pt-2 shadow-lg"
                  : "z-50 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white py-1 shadow-lg"
              }
            >
              {items.map((it) => (
                <button
                  key={it.cle}
                  type="button"
                  role="menuitem"
                  onClick={() => {
                    setOpen(false);
                    trigger.current?.focus();
                    it.agir();
                  }}
                  className={`${classe} ${it.danger ? "text-alerte" : "text-encre"}`}
                >
                  {it.libelle}
                </button>
              ))}
            </div>
          </>,
          document.body,
        )}
    </>
  );
}

export function OptionsConversation({
  hubId,
  c,
  say,
  leave,
}: {
  hubId: number | null;
  c: Conversation;
  say: (sentence: string) => void;
  // Revenir à la Messagerie, qui fait l'annonce (la conversation se démonte).
  leave: (announcement: string) => void;
}) {
  const mute = useMute(hubId);
  const favorite = useFavorite(hubId);
  const direct = c.lieu === "direct";
  const manage = useManageDirect(hubId, c.id);
  const channel = useManageChannel(hubId, c.id);
  const archive = useArchiveDirect(hubId, c.id);
  const [dialog, setDialog] = useState<"renommer" | "ajouter" | "renommer-canal" | "couverture" | "fichiers" | null>(null);

  const items: Item[] = [];
  if (!c.archive) {
    items.push({ cle: "favori", libelle: c.favori ? "Retirer des favoris" : "Ajouter aux favoris", agir: () => toggleFavorite(favorite, c, say) });
  }
  // Comme la v1 : pas de sourdine sur le canal d'un projet archivé (on n'y écrit plus).
  if (!c.archive) {
    items.push({
      cle: "sourdine",
      libelle: c.sourdine ? "Réactiver les notifications" : "Mettre en sourdine",
      agir: () =>
        mute.mutate(
          { lieu: c.lieu, id: c.id, muet: !c.sourdine },
          {
            onSuccess: () => say(c.sourdine ? "Notifications réactivées." : "Conversation en sourdine : plus de notification ni de pastille, sauf si l'on te mentionne."),
            onError: () => say("Le réglage n'a pas pu être changé. Réessaie."),
          },
        ),
    });
  }
  if (direct) {
    items.push({ cle: "fichiers", libelle: "Voir tous les fichiers", agir: () => setDialog("fichiers") });
    if (c.groupe) items.push({ cle: "renommer", libelle: "Renommer", agir: () => setDialog("renommer") });
    // v1 (ISC-71) : seul un groupe a une image ; à deux, c'est la personne.
    if (c.groupe) items.push({ cle: "couverture", libelle: "Image de couverture", agir: () => setDialog("couverture") });
    items.push({ cle: "ajouter", libelle: "Ajouter quelqu'un", agir: () => setDialog("ajouter") });
  }
  // Comme la v1 (`pings/show`, `if group?`) : on ne quitte qu'un groupe ; une
  // conversation à deux reste à deux.
  if (direct && c.groupe) {
    items.push({
      cle: "quitter",
      libelle: "Quitter la conversation",
      danger: true,
      agir: () => {
        if (!window.confirm("Quitter cette conversation ?")) return;
        manage.mutate(
          { quoi: "quitter" },
          {
            // L'annonce, c'est la Messagerie qui la fait (`partir` la lui
            // passe) : dite ici, elle partirait avec la conversation démontée.
            onSuccess: () => leave("Tu as quitté cette conversation."),
            onError: () => say("Tu n'as pas pu quitter la conversation. Réessaie."),
          },
        );
      },
    });
  }
  // Archiver (`pings/show`, ISC-73) : pour tout le monde, sans retour ; la
  // confirmation est celle de la v1 (`ui.ping_archive_confirm`).
  if (direct) {
    items.push({
      cle: "archiver",
      libelle: "Archiver",
      danger: true,
      agir: () => {
        if (archive.isPending || !window.confirm("Archiver cette conversation ? Elle sera retirée pour tout le monde et c'est irréversible.")) return;
        archive.mutate(undefined, {
          onSuccess: () => leave("Conversation archivée."),
          onError: () => say("La conversation n'a pas pu être archivée. Réessaie."),
        });
      },
    });
  }
  // Un canal : renommer (membre du projet ou admin du hub) et supprimer
  // (créateur ou admin du hub) ; le serveur dit ce qui m'est permis.
  if (!direct && c.renommable) items.push({ cle: "renommer-canal", libelle: "Renommer le canal", agir: () => setDialog("renommer-canal") });
  if (!direct && c.supprimable) {
    const name = c.nom_du_canal || c.nom;
    items.push({
      cle: "supprimer",
      libelle: "Supprimer le canal",
      danger: true,
      agir: () => {
        if (!window.confirm(`Supprimer le canal « ${name} » ? Il disparaît de la Messagerie pour tout le monde. Il reste dans la corbeille du projet, d'où il peut être restauré.`)) return;
        channel.mutate(
          { quoi: "supprimer" },
          {
            onSuccess: () => leave(`Canal « ${name} » supprimé. Il reste dans la corbeille du projet, d'où il peut être restauré.`),
            onError: () => say("Le canal n'a pas pu être supprimé. Réessaie."),
          },
        );
      },
    });
  }
  if (items.length === 0) return null;

  return (
    <>
      <MenuInPortal etiquette="Options de la conversation" items={items} />
      {dialog === "renommer" && <RenameDialog hubId={hubId} c={c} say={say} fermer={() => setDialog(null)} />}
      {dialog === "ajouter" && <AddDialog hubId={hubId} c={c} say={say} fermer={() => setDialog(null)} />}
      {dialog === "renommer-canal" && <ChannelRenameDialog hubId={hubId} c={c} say={say} fermer={() => setDialog(null)} />}
      {dialog === "couverture" && <CoverDialog hubId={hubId} c={c} say={say} fermer={() => setDialog(null)} />}
      {dialog === "fichiers" && <FileDialog hubId={hubId} c={c} fermer={() => setDialog(null)} />}
    </>
  );
}

function RenameDialog({ hubId, c, say, fermer: close }: { hubId: number | null; c: Conversation; say: (p: string) => void; fermer: () => void }) {
  const manage = useManageDirect(hubId, c.id);
  const [name, setName] = useState(c.nom_du_groupe ?? "");
  const [error, setError] = useState<string | null>(null);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (manage.isPending) return;
    manage.mutate(
      { quoi: "renommer", nom: name.trim() },
      {
        onSuccess: () => {
          say(name.trim() ? `Conversation renommée « ${name.trim()} ».` : "Le nom du groupe est retiré.");
          close();
        },
        onError: () => setError("Le nom n'a pas pu être changé. Réessaie."),
      },
    );
  };
  return (
    <Dialog titre="Renommer la conversation" fermer={close}>
      <form onSubmit={send} className="flex flex-col gap-3">
        <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
          Nom du groupe
          <input value={name} onChange={(e) => setName(e.target.value)} maxLength={80} className={`${field} font-normal`} />
        </label>
        <p className="m-0 text-sm text-texte-discret">Vide, la conversation prend le nom de ses participants.</p>
        {error && (
          <p role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={close} className={`${buttonClass} text-encre-douce underline`}>
            Annuler
          </button>
          <button type="submit" aria-disabled={manage.isPending} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            Renommer
          </button>
        </div>
      </form>
    </Dialog>
  );
}

function ChannelRenameDialog({ hubId, c, say, fermer: close }: { hubId: number | null; c: Conversation; say: (p: string) => void; fermer: () => void }) {
  const channel = useManageChannel(hubId, c.id);
  const [name, setName] = useState(c.nom_du_canal ?? "");
  const [error, setError] = useState<string | null>(null);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (channel.isPending) return;
    if (!name.trim()) return setError("Donne un nom au canal.");
    channel.mutate(
      { quoi: "renommer", nom: name.trim() },
      {
        onSuccess: () => {
          say(`Canal renommé « ${name.trim()} ».`);
          close();
        },
        onError: () => setError("Le nom n'a pas pu être changé. Réessaie."),
      },
    );
  };
  return (
    <Dialog titre="Renommer le canal" fermer={close}>
      <form onSubmit={send} className="flex flex-col gap-3">
        <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
          Nom du canal
          <input value={name} onChange={(e) => setName(e.target.value)} maxLength={80} className={`${field} font-normal`} />
        </label>
        {error && (
          <p role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={close} className={`${buttonClass} text-encre-douce underline`}>
            Annuler
          </button>
          <button type="submit" aria-disabled={channel.isPending} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            Renommer
          </button>
        </div>
      </form>
    </Dialog>
  );
}

function AddDialog({ hubId, c, say, fermer: close }: { hubId: number | null; c: Conversation; say: (p: string) => void; fermer: () => void }) {
  const manage = useManageDirect(hubId, c.id);
  const already = useMemo(() => new Set((c.participants ?? []).map((p) => p.id)), [c.participants]);
  const chosenName = useRef("");
  const [chosen, setChosen] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (manage.isPending) return;
    if (chosen === null) return setError("Choisis la personne à ajouter.");
    const name = chosenName.current;
    manage.mutate(
      { quoi: "ajouter", personne: chosen },
      {
        onSuccess: () => {
          say(`${name} rejoint la conversation.`);
          close();
        },
        onError: (err) => setError(err instanceof ApiError && err.code === "users_not_pingable" ? "Tu ne peux pas ajouter cette personne." : "La personne n'a pas pu être ajoutée. Réessaie."),
      },
    );
  };
  return (
    <Dialog titre="Ajouter quelqu'un" fermer={close}>
      <form onSubmit={send} className="flex flex-col gap-3">
        <PeopleChoice
          hubId={hubId}
          exclude={already}
          chosen={chosen === null ? [] : [chosen]}
          toggle={(id, name) => {
            setError(null);
            chosenName.current = name;
            setChosen(id);
          }}
          aSingle
        />
        {error && (
          <p role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={close} className={`${buttonClass} text-encre-douce underline`}>
            Annuler
          </button>
          <button type="submit" aria-disabled={manage.isPending || chosen === null} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            Ajouter
          </button>
        </div>
      </form>
    </Dialog>
  );
}
