import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import { RichEditor, type EditorHandle } from "./RichEditor";
import { textOf, textInHtml } from "./rich";
import { Link } from "react-router";
import { type Mentionable, type Message } from "../../api/messaging";
import { TIMEZONE, hour, itYa } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { menuItem as menuItemClass, FloatingMenu } from "./FloatingMenu";
import { MessageFiles, VoiceNoteReader } from "./Records";
import { ReactionChoice, ReactionBadges, REACTIONS_QUICK } from "./Reactions";

// Un message du fil et ce qu'on peut en faire, comme la bulle et le menu ··· de
// la v1 (campfire_lines/_line, ping_messages/_message) : le repère « Gardé de
// côté », la citation, le corps, les aperçus de liens, le résumé du fil sous
// sa racine ; le menu pose « Répondre dans le fil », « Répondre », « Garder de
// côté », « Modifier » et « Supprimer » selon les droits que le serveur a
// donnés pour CE message. Dans le panneau d'un fil (`inThread`), ni résumé ni
// « Répondre dans le fil », comme `en_fil: true` en v1.

const linkClass = "font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune";
const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold ${focus}`;
// Le corps rendu par le serveur (`chat_rich_body` / `chat_body` de la v1, donc
// assaini) : mise en forme, liens qui s'ouvrent à côté, mentions surlignées.
const richBodyClass =
  "min-w-0 text-[15px] leading-relaxed text-encre [overflow-wrap:anywhere] [&_a]:text-prune [&_a]:underline [&_a[data-mention]]:no-underline [&_blockquote]:my-1 [&_blockquote]:border-l-4 [&_blockquote]:border-encre/15 [&_blockquote]:pl-3 [&_h1]:text-lg [&_h1]:font-bold [&_h2]:text-lg [&_h2]:font-bold [&_h3]:font-bold [&_h4]:font-bold [&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:m-0 [&_pre]:overflow-x-auto [&_pre]:whitespace-pre-wrap [&_pre]:rounded-lg [&_pre]:bg-fond-vide [&_pre]:p-2 [&_ul]:list-disc [&_ul]:pl-6";
const shortcutClass =
  "hidden h-7 w-7 items-center justify-center rounded-md text-[15px] leading-none text-texte-discret no-underline hover:bg-survol-liste hover:text-encre md:inline-flex";
const plural = (n: number, a: string, several: string) => `${n} ${n > 1 ? several : a}`;

export type Actions = {
  // Absent : pas de « Répondre » en citant (le panneau d'un fil a son composer).
  repondre?: () => void;
  // Le chemin React du fil d'une racine (ouvrir, résumé, « A répondu dans le fil »).
  threadLink?: (root: number) => string;
  keep: () => void;
  // Poser un emoji en réaction, ou retirer le sien s'il y est déjà.
  react?: (emoji: string) => void;
  modifier: (html: string) => Promise<boolean>;
  supprimer: () => void;
  hide: () => void;
  goA: (id: number) => boolean;
};

type Props = {
  m: Message;
  ecriture: boolean;
  busy: boolean;
  actions: Actions;
  mentionnables?: Mentionable[];
  loadMentionables?: () => void;
  // Flèche haut dans le champ d'envoi vide : ouvrir la modification de ce message.
  editNow?: boolean;
  onOpenEditing?: () => void;
  // Vrai si le Fil a repris le focus (édition ouverte par flèche haut).
  renderFocus?: () => boolean;
  inThread?: boolean;
  // Same author a few minutes after the previous message: no avatar nor
  // name line, the time shows in the gutter on hover (Slack-like grouping).
  suite?: boolean;
};

export function ThreadRow({ m, ecriture: writing, busy, actions, mentionnables: mentionables, loadMentionables, editNow, onOpenEditing, renderFocus, inThread, suite: continuation = false }: Props) {
  const name = m.auteur?.name ?? "Quelqu'un";
  const [editing, setEditing] = useState<string | null>(null);
  const [failure, setFailure] = useState(false);
  const field = useRef<EditorHandle>(null);
  // Le HTML tel que l'éditeur l'a ouvert : inchangé, on n'enregistre rien.
  const departure = useRef<string | null>(null);
  const menu = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (editing === null) return;
    departure.current = field.current?.html() ?? null;
    field.current?.focus();
  }, [editing !== null]); // eslint-disable-line react-hooks/exhaustive-deps

  const cancel = () => {
    setEditing(null);
    setFailure(false);
    if (!renderFocus?.()) menu.current?.focus();
  };
  const save = (e?: FormEvent) => {
    e?.preventDefault();
    const html = field.current?.html() ?? editing ?? "";
    if (!textOf(html) || busy) return;
    if (html === departure.current) return cancel();
    setFailure(false);
    void actions.modifier(html).then((ok) => {
      if (ok) setEditing(null);
      else setFailure(true);
    });
  };
  const [emptyEditing, setEmptyEditing] = useState(false);
  const openEditing = () => {
    setFailure(false);
    setEmptyEditing(false);
    setEditing(m.corps_edition ?? textInHtml(m.corps));
  };
  useEffect(() => {
    if (!editNow) return;
    openEditing();
    onOpenEditing?.();
  }, [editNow]); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <article className={`group/msg relative flex gap-2.5 rounded-ligne px-2 md:gap-3 md:px-3 hover:bg-canevas/70 focus-within:bg-canevas/70 ${continuation ? "py-0.5" : "mt-1.5 pb-0.5 pt-1.5"}`}>
      <span className="w-9 flex-none">
        {continuation ? (
          <time
            dateTime={m.created_at}
            aria-hidden="true"
            className="hidden pt-[3px] text-right text-[11px] leading-5 text-texte-discret group-hover/msg:block group-focus-within/msg:block"
          >
            {hour(m.created_at)}
          </time>
        ) : (
          <span className="block pt-0.5">
            <Avatar name={name} size={36} />
          </span>
        )}
      </span>
      <div className="min-w-0 flex-1">
        {/* Phone: the ··· button sits in the top right corner and the text flows
            around this spacer, instead of losing a whole column of width. */}
        <span aria-hidden="true" className="float-right h-8 w-9 md:hidden" />
        {continuation ? (
          <p className="sr-only">
            {m.mien ? "Toi" : name}, {hour(m.created_at)}
          </p>
        ) : (
          <p className="m-0 flex flex-wrap items-baseline gap-x-2">
            <span className="text-courant font-black text-encre">{m.mien ? "Toi" : name}</span>
            <time
              dateTime={m.created_at}
              className="text-pastille text-texte-discret"
              title={new Intl.DateTimeFormat("fr-BE", { dateStyle: "full", timeStyle: "short", timeZone: TIMEZONE }).format(new Date(m.created_at))}
            >
              {hour(m.created_at)}
            </time>
          </p>
        )}
        {m.garde_id !== null && (
          <p className="m-0 inline-flex items-center gap-1 text-pastille font-bold text-prune">
            <Icon name="bookmarks" size={12} />
            Gardé de côté
          </p>
        )}
        {!inThread && m.fil_de && m.fil_racine_id && actions.threadLink && (
          <p className="m-0">
            {/* A small grey label: the reply also went to the conversation, its thread stays one click away. */}
            <Link
              to={actions.threadLink(m.fil_racine_id)}
              aria-label={`A répondu dans le fil de ${m.fil_de}`}
              className={`inline-flex min-h-11 items-center gap-1 text-pastille text-texte-discret no-underline hover:text-prune hover:underline md:min-h-5 ${focus}`}
            >
              <Icon name="thread" size={12} />
              Dans le fil de {m.fil_de}
            </Link>
          </p>
        )}
        {m.reponse_a && <MessageQuote quote={m.reponse_a} goA={actions.goA} />}
        {editing === null ? (
          m.corps_html && <div className={richBodyClass} dangerouslySetInnerHTML={{ __html: m.corps_html }} />
        ) : (
          <form onSubmit={save} className="mt-1 flex flex-col gap-2">
            <RichEditor
              emojis
              ref={field}
              id={`modifier-${m.id}`}
              label="Modifier ton message"
              initial={editing}
              onChange={(html) => setEmptyEditing(!textOf(html))}
              onEscape={() => {
                cancel();
                return true;
              }}
              mentionnables={mentionables}
              loadMentionables={loadMentionables}
            />
            {failure && (
              <p role="alert" className="m-0 text-sm font-bold text-alerte">
                Ta modification n'est pas enregistrée. Réessaie.
              </p>
            )}
            <p className="m-0 flex flex-wrap justify-end gap-2">
              <button type="button" onClick={cancel} className={`${buttonClass} text-prune underline`}>
                Annuler
              </button>
              <button type="submit" aria-disabled={busy || emptyEditing} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
                {busy ? "Enregistrement…" : "Enregistrer"}
              </button>
            </p>
          </form>
        )}
        {m.note_vocale && <VoiceNoteReader note={m.note_vocale} />}
        <MessageFiles fichiers={m.fichiers} />
        {m.apercus.map((a) => (
          <div key={a.url} className="mt-2 flex max-w-xl gap-3 border-l-4 border-encre/10 py-0.5 pl-3">
            <div className="min-w-0 flex-1">
              <p className="m-0 truncate text-sm font-semibold text-texte-discret">{a.site}</p>
              <a href={a.url} target="_blank" rel="noopener noreferrer nofollow" className={`block leading-snug [overflow-wrap:anywhere] ${linkClass}`}>
                {a.titre || a.url}
              </a>
              {a.description && <p className="m-0 mt-0.5 line-clamp-3 text-sm text-encre-douce [overflow-wrap:anywhere]">{a.description}</p>}
              {m.apercu_masquable && writing && (
                <button type="button" onClick={actions.hide} aria-disabled={busy} className={`${buttonClass} -ml-4 text-sm text-encre-douce underline`}>
                  Retirer l'aperçu
                </button>
              )}
            </div>
            {a.image && <img src={a.image} alt="" loading="lazy" className="h-16 w-16 flex-none rounded-md border border-encre/10 object-cover sm:h-24 sm:w-32" />}
          </div>
        ))}
        <ReactionBadges m={m} ecriture={writing} react={actions.react} />
        {!inThread && m.reponses > 0 && actions.threadLink && (
          // Le résumé de `_resume_fil` : les derniers répondants, « N réponses »,
          // l'heure de la dernière. Il ouvre le fil.
          <Link
            to={actions.threadLink(m.id)}
            data-thread-summary={m.id}
            aria-label={`${plural(m.reponses, "réponse", "réponses")} dans le fil${m.derniere_reponse_at ? `, dernière ${itYa(m.derniere_reponse_at)}` : ""}`}
            className={`group/fil mt-1 inline-flex min-h-11 max-w-full items-center gap-2 rounded-ligne border border-transparent py-1 pl-1 pr-3 text-pastille no-underline hover:border-encre/10 hover:bg-white md:min-h-8 ${focus}`}
          >
            <span aria-hidden="true" className="flex flex-none -space-x-1">
              {m.derniers_repondants.map((p) => (
                <Avatar key={p.id} name={p.name} size={22} />
              ))}
            </span>
            <span className="flex-none whitespace-nowrap font-black text-prune">{plural(m.reponses, "réponse", "réponses")}</span>
            {m.derniere_reponse_at && <span className="min-w-0 truncate text-texte-discret">Dernière réponse {itYa(m.derniere_reponse_at)}</span>}
            <span aria-hidden="true" className="hidden text-prune group-hover/fil:inline">
              Voir le fil ›
            </span>
          </Link>
        )}
      </div>
      <div className={`absolute right-0 ${continuation ? "-top-2" : "top-0"} md:-top-3.5 md:right-3 md:z-10 md:flex md:items-center md:gap-0.5 md:rounded-icone md:border md:border-encre/12 md:bg-white md:p-0.5 md:opacity-0 md:shadow-carte-douce md:group-focus-within/msg:opacity-100 md:group-hover/msg:opacity-100 md:has-[[aria-expanded=true]]:opacity-100`}>
        {/* Mouse shortcuts of the ··· menu: out of the tab order, the menu keeps every gesture for the keyboard. */}
        {writing && actions.react &&
          ["👍", "❤️"].map((emoji) => (
            <button key={emoji} type="button" tabIndex={-1} title={`Réagir ${emoji}`} aria-label={`Réagir ${emoji}`} onClick={() => actions.react?.(emoji)} className={shortcutClass}>
              {emoji}
            </button>
          ))}
        {writing && !inThread && actions.threadLink && (
          <Link to={actions.threadLink(m.fil_racine_id ?? m.id)} state={{ composer: true }} tabIndex={-1} title="Répondre dans le fil" aria-label="Répondre dans le fil" className={shortcutClass}>
            <Icon name="thread" size={15} />
          </Link>
        )}
        <button type="button" tabIndex={-1} title={m.garde_id !== null ? "Ne plus garder de côté" : "Garder de côté"} aria-label={m.garde_id !== null ? "Ne plus garder de côté" : "Garder de côté"} onClick={actions.keep} className={shortcutClass}>
          <Icon name="bookmarks" size={15} />
        </button>
        <MessageMenu
        m={m}
        nom={name}
        ecriture={writing}
        bouton={menu}
        actions={actions}
        modifier={openEditing}
        />
      </div>
    </article>
  );
}

function MessageQuote({ quote, goA }: { quote: NonNullable<Message["reponse_a"]>; goA: (id: number) => boolean }) {
  return (
    <p className="m-0">
      <span className="sr-only">En réponse à </span>
      <a
        href={`#message-${quote.id}`}
        onClick={(e) => {
          // Le message cité n'est peut-être pas chargé : le lien ne mène alors nulle part.
          e.preventDefault();
          goA(quote.id);
        }}
        className={`mt-0.5 mb-1 flex min-h-11 items-center border-l-2 border-encre/20 pl-2 text-sm text-encre-douce no-underline hover:border-prune/50 ${focus}`}
      >
        <span className="min-w-0 [overflow-wrap:anywhere]">
          <span className="font-bold">{quote.auteur ?? "Quelqu'un"}</span> · {quote.extrait}
        </span>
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

function MessageMenu({ m, nom: name, ecriture: writing, bouton: button, actions, modifier: edit }: PropsMenu) {
  const [reactionChoice, setReactionChoice] = useState(false);
  const editable = writing && m.editable;
  const item = menuItemClass;
  const author = m.mien ? "ton message" : `le message de ${name}`;

  const react = writing ? actions.react : undefined;
  const content = (choose: (action: () => void, render?: boolean) => () => void, close: () => void) => (
    <>
      {react && (
        // La grille de la v1 (`Boost::QUICK_MENU`) : huit emojis en tête du menu.
        <div role="group" aria-label="Réagir" className="grid grid-cols-4 gap-0.5 border-b border-encre/10 px-2 pb-1">
          {REACTIONS_QUICK.map((e) => {
            const set = m.boosts.some((b) => b.mien && b.contenu === e);
            return (
              <button
                key={e}
                type="button"
                role="menuitem"
                aria-label={set ? `Retirer ta réaction ${e}` : `Réagir avec ${e}`}
                title={set ? `Retirer ta réaction ${e}` : `Réagir avec ${e}`}
                onClick={choose(() => react(e))}
                className={`h-11 min-w-11 rounded-lg text-xl hover:bg-survol-liste ${set ? "bg-tuile-lavande" : ""} ${focus}`}
              >
                {e}
              </button>
            );
          })}
        </div>
      )}
      <div>
        {react && (
          <button type="button" role="menuitem" onClick={choose(() => setReactionChoice(true), false)} className={item}>
            Ajouter une réaction…
          </button>
        )}
        {writing && actions.threadLink && (
          <Link to={actions.threadLink(m.fil_racine_id ?? m.id)} state={{ composer: true }} role="menuitem" onClick={close} className={`${item} no-underline`}>
            Répondre dans le fil
          </Link>
        )}
        {writing && actions.repondre && (
          <button type="button" role="menuitem" onClick={choose(actions.repondre, false)} className={item}>
            Répondre
          </button>
        )}
        {/* Une marque à soi, permise même en lecture seule : elle n'écrit rien dans la conversation. */}
        <button type="button" role="menuitem" onClick={choose(actions.keep)} className={item}>
          {m.garde_id !== null ? "Ne plus garder de côté" : "Garder de côté"}
        </button>
        {editable && (
          <button type="button" role="menuitem" onClick={choose(edit, false)} className={item}>
            Modifier
          </button>
        )}
        {m.destroyable && (
          <button type="button" role="menuitem" onClick={choose(actions.supprimer)} className={`${item} text-alerte!`}>
            Supprimer
          </button>
        )}
      </div>
    </>
  );

  return (
    <div className="flex">
      <FloatingMenu messageId={m.id} label={`Actions sur ${author}`} bouton={button}>
        {content}
      </FloatingMenu>
      {reactionChoice && react && (
        <ReactionChoice
          ancre={button}
          onChoose={(e) => {
            setReactionChoice(false);
            button.current?.focus();
            react(e);
          }}
          onClose={() => {
            setReactionChoice(false);
            button.current?.focus();
          }}
        />
      )}
    </div>
  );
}
