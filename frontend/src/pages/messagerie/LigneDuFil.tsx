import { useEffect, useRef, useState, type FormEvent, type KeyboardEvent, type RefObject } from "react";
import { REACTIONS, type Message } from "../../api/messagerie";
import { FUSEAU, heure } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";

// Un message du fil et ce qu'on peut en faire, comme la bulle et le menu ··· de
// la v1 (campfire_lines/_line, ping_messages/_message) : la citation, le corps,
// les aperçus de liens, les réactions et qui les a posées ; le menu pose la
// grille de réaction, « Répondre », « Modifier » et « Supprimer » selon les
// droits que le serveur a donnés pour CE message.

const lien = "font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600";
const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold ${focus}`;
const pluriel = (n: number, un: string, plusieurs: string) => `${n} ${n > 1 ? plusieurs : un}`;

export type Actions = {
  reagir: (contenu: string) => void;
  retirer: (reaction: number, contenu: string) => void;
  repondre: () => void;
  modifier: (corps: string) => Promise<boolean>;
  supprimer: () => void;
  masquer: () => void;
  allerA: (id: number) => boolean;
};

type Props = { m: Message; v1: string; ecriture: boolean; occupe: boolean; actions: Actions };

export function LigneDuFil({ m, v1, ecriture, occupe, actions }: Props) {
  const nom = m.auteur?.name ?? "Quelqu'un";
  const [edition, setEdition] = useState<string | null>(null);
  const [echec, setEchec] = useState(false);
  const champ = useRef<HTMLTextAreaElement>(null);
  const menu = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (edition !== null) champ.current?.focus();
  }, [edition !== null]); // eslint-disable-line react-hooks/exhaustive-deps

  const annuler = () => {
    setEdition(null);
    setEchec(false);
    menu.current?.focus();
  };
  const enregistrer = (e?: FormEvent) => {
    e?.preventDefault();
    const corps = (edition ?? "").trim();
    if (!corps || occupe) return;
    if (corps === m.corps.trim()) return annuler();
    setEchec(false);
    void actions.modifier(corps).then((ok) => {
      if (ok) setEdition(null);
      else setEchec(true);
    });
  };
  const surTouche = (e: KeyboardEvent<HTMLTextAreaElement>) => {
    if (e.key === "Escape") {
      e.preventDefault();
      annuler();
    }
  };

  return (
    <article className="flex gap-3 py-2">
      <span className="flex-none pt-0.5">
        <Avatar name={nom} size={32} />
      </span>
      <div className="min-w-0 flex-1">
        <p className="m-0 flex flex-wrap items-baseline gap-x-2">
          <span className="font-bold text-loam-900">{m.mien ? "Toi" : nom}</span>
          <time
            dateTime={m.created_at}
            className="text-xs text-loam-600"
            title={new Intl.DateTimeFormat("fr-BE", { dateStyle: "full", timeStyle: "short", timeZone: FUSEAU }).format(new Date(m.created_at))}
          >
            {heure(m.created_at)}
          </time>
        </p>
        {m.fil_de && m.fil_racine_id && (
          <p className="m-0 text-xs text-loam-600">
            <a href={`${v1}?fil=${m.fil_racine_id}`} className={lien}>
              A répondu dans le fil de {m.fil_de}
            </a>
          </p>
        )}
        {m.reponse_a && <CitationDuMessage citation={m.reponse_a} allerA={actions.allerA} />}
        {edition === null ? (
          m.corps && <p className="m-0 whitespace-pre-wrap text-[15px] text-loam-900 [overflow-wrap:anywhere]">{m.corps}</p>
        ) : (
          <form onSubmit={enregistrer} className="mt-1 flex flex-col gap-2">
            <label>
              <span className="sr-only">Modifier ton message</span>
              <textarea
                ref={champ}
                rows={3}
                value={edition}
                onChange={(e) => setEdition(e.target.value)}
                onKeyDown={surTouche}
                className={`block max-h-48 min-h-11 w-full resize-y rounded-lg border border-loam-900/15 bg-white px-3 py-2 text-[15px] text-loam-900 ${focus}`}
              />
            </label>
            {echec && (
              <p role="alert" className="m-0 text-sm font-bold text-humus-700">
                Ta modification n'est pas enregistrée. Réessaie.
              </p>
            )}
            <p className="m-0 flex flex-wrap justify-end gap-2">
              <button type="button" onClick={annuler} className={`${bouton} text-brand-700 underline`}>
                Annuler
              </button>
              <button type="submit" aria-disabled={occupe || !edition.trim()} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
                {occupe ? "Enregistrement…" : "Enregistrer"}
              </button>
            </p>
          </form>
        )}
        {m.pieces && (
          <p className="m-0 text-sm text-loam-700">
            Pièce jointe ou note vocale :{" "}
            <a href={v1} className={lien}>
              à voir dans l'ancienne version
            </a>
          </p>
        )}
        {m.apercus.map((a) => (
          <div key={a.url} className="mt-2 flex max-w-xl gap-3 border-l-4 border-loam-200 py-0.5 pl-3">
            <div className="min-w-0 flex-1">
              <p className="m-0 truncate text-sm font-semibold text-loam-600">{a.site}</p>
              <a href={a.url} target="_blank" rel="noopener noreferrer nofollow" className={`block leading-snug [overflow-wrap:anywhere] ${lien}`}>
                {a.titre || a.url}
              </a>
              {a.description && <p className="m-0 mt-0.5 line-clamp-3 text-sm text-loam-700 [overflow-wrap:anywhere]">{a.description}</p>}
              {m.apercu_masquable && ecriture && (
                <button type="button" onClick={actions.masquer} aria-disabled={occupe} className={`${bouton} -ml-4 text-sm text-loam-700 underline`}>
                  Masquer l'aperçu
                </button>
              )}
            </div>
            {a.image && <img src={a.image} alt="" loading="lazy" className="h-16 w-16 flex-none rounded-md border border-loam-200 object-cover sm:h-24 sm:w-32" />}
          </div>
        ))}
        {m.boosts.length > 0 && (
          <ul aria-label="Réactions" className="m-0 mt-2 flex list-none flex-wrap items-center gap-1 p-0">
            {m.boosts.map((b) => {
              const qui = b.mien ? "toi" : b.auteur.name;
              const contenu = (
                <>
                  <span aria-hidden="true">
                    <Avatar name={b.auteur.name} size={24} />
                  </span>
                  <span aria-hidden="true">{b.contenu}</span>
                </>
              );
              return (
                <li key={b.id}>
                  {b.mien && ecriture ? (
                    <button
                      type="button"
                      onClick={() => actions.retirer(b.id, b.contenu)}
                      aria-disabled={occupe}
                      aria-label={`Retirer ta réaction ${b.contenu}`}
                      title="Retirer ta réaction"
                      className={`inline-flex min-h-11 items-center gap-1 rounded-full bg-loam-900/5 py-0.5 pl-1 pr-3 text-sm text-loam-800 hover:bg-loam-900/10 ${focus}`}
                    >
                      {contenu}
                      <span aria-hidden="true" className="ml-0.5 text-loam-500">
                        ✕
                      </span>
                    </button>
                  ) : (
                    <span
                      role="img"
                      aria-label={`${b.contenu} de ${qui}`}
                      title={`Réaction de ${b.auteur.name}`}
                      className="inline-flex min-h-8 items-center gap-1 rounded-full bg-loam-900/5 py-0.5 pl-1 pr-3 text-sm text-loam-800"
                    >
                      {contenu}
                    </span>
                  )}
                </li>
              );
            })}
          </ul>
        )}
        {m.reponses > 0 && (
          <a href={`${v1}?fil=${m.id}`} className={`inline-flex min-h-11 items-center text-sm ${lien}`}>
            {pluriel(m.reponses, "réponse", "réponses")} dans le fil
          </a>
        )}
      </div>
      <MenuDuMessage
        m={m}
        nom={nom}
        ecriture={ecriture}
        bouton={menu}
        actions={actions}
        modifier={() => {
          setEchec(false);
          setEdition(m.corps);
        }}
      />
    </article>
  );
}

function CitationDuMessage({ citation, allerA }: { citation: NonNullable<Message["reponse_a"]>; allerA: (id: number) => boolean }) {
  return (
    <p className="m-0">
      <span className="sr-only">En réponse à </span>
      <a
        href={`#message-${citation.id}`}
        onClick={(e) => {
          // Le message cité n'est peut-être pas chargé : le lien ne mène alors nulle part.
          e.preventDefault();
          allerA(citation.id);
        }}
        className={`mt-0.5 mb-1 block border-l-2 border-loam-300 pl-2 text-sm text-loam-700 no-underline hover:border-brand-400 ${focus}`}
      >
        <span className="font-bold">{citation.auteur ?? "Quelqu'un"}</span> · <span className="[overflow-wrap:anywhere]">{citation.extrait}</span>
      </a>
    </p>
  );
}

type PropsMenu = {
  m: Message;
  nom: string;
  ecriture: boolean;
  bouton: RefObject<HTMLButtonElement | null>;
  actions: Actions;
  modifier: () => void;
};

// Le menu ··· : un bouton de 44 px, un menu au clavier (flèches, Début, Fin),
// Échap le ferme et rend le focus au bouton.
function MenuDuMessage({ m, nom, ecriture, bouton, actions, modifier }: PropsMenu) {
  const [ouvert, setOuvert] = useState(false);
  const liste = useRef<HTMLDivElement>(null);
  const items = () => [...(liste.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  useEffect(() => {
    if (!ouvert) return;
    items()[0]?.focus();
    const dehors = (e: MouseEvent) => {
      const cible = e.target as Node;
      if (!liste.current?.contains(cible) && !bouton.current?.contains(cible)) setOuvert(false);
    };
    document.addEventListener("mousedown", dehors);
    return () => document.removeEventListener("mousedown", dehors);
  }, [ouvert]); // eslint-disable-line react-hooks/exhaustive-deps

  const editable = ecriture && m.editable;
  if (!ecriture && !m.destroyable) return null;

  const fermer = () => {
    setOuvert(false);
    bouton.current?.focus();
  };
  const choisir = (action: () => void, rendre = true) => () => {
    setOuvert(false);
    if (rendre) bouton.current?.focus();
    action();
  };
  const surTouche = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const aller = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown" || e.key === "ArrowRight") aller(i + 1);
    else if (e.key === "ArrowUp" || e.key === "ArrowLeft") aller(i - 1);
    else if (e.key === "Home") aller(0);
    else if (e.key === "End") aller(l.length - 1);
    else if (e.key === "Escape") {
      e.preventDefault();
      fermer();
    } else if (e.key === "Tab") setOuvert(false);
  };

  const item = `flex min-h-11 w-full items-center px-4 text-left text-[15px] text-loam-900 hover:bg-loam-900/5 ${focus}`;
  const auteur = m.mien ? "ton message" : `le message de ${nom}`;

  return (
    <div className="relative flex-none self-start">
      <button
        ref={bouton}
        type="button"
        data-menu-message={m.id}
        aria-haspopup="menu"
        aria-expanded={ouvert}
        aria-label={`Actions sur ${auteur}`}
        onClick={() => setOuvert((o) => !o)}
        className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-xl leading-none text-loam-600 hover:bg-loam-900/5 ${focus}`}
      >
        <span aria-hidden="true">···</span>
      </button>
      {ouvert && (
        <div
          ref={liste}
          role="menu"
          aria-label={`Actions sur ${auteur}`}
          onKeyDown={surTouche}
          className="absolute right-0 top-full z-20 mt-1 w-64 max-w-[calc(100vw-4rem)] rounded-xl border border-loam-200 bg-white py-1 shadow-lg"
        >
          {ecriture && (
            <div role="group" aria-label="Réagir" className="grid grid-cols-4 gap-1 px-2 pb-2 pt-1">
              {REACTIONS.map((emoji) => (
                <button
                  key={emoji}
                  type="button"
                  role="menuitem"
                  aria-label={`Réagir avec ${emoji}`}
                  title={`Réagir avec ${emoji}`}
                  onClick={choisir(() => actions.reagir(emoji))}
                  className={`flex h-11 w-11 items-center justify-center justify-self-center rounded-full bg-loam-900/5 text-lg leading-none hover:bg-loam-900/10 ${focus}`}
                >
                  {emoji}
                </button>
              ))}
            </div>
          )}
          <div className={ecriture ? "border-t border-loam-100 pt-1" : ""}>
            {ecriture && (
              <button type="button" role="menuitem" onClick={choisir(actions.repondre, false)} className={item}>
                Répondre
              </button>
            )}
            {editable && (
              <button type="button" role="menuitem" onClick={choisir(modifier, false)} className={item}>
                Modifier
              </button>
            )}
            {m.destroyable && (
              <button type="button" role="menuitem" onClick={choisir(actions.supprimer)} className={`${item} text-humus-700`}>
                Supprimer
              </button>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
