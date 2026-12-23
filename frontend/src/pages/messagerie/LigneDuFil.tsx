import { useEffect, useLayoutEffect, useRef, useState, type CSSProperties, type FormEvent, type KeyboardEvent, type RefObject } from "react";
import { EditeurRiche, type EditeurHandle } from "./EditeurRiche";
import { texteDe, texteEnHtml } from "./riche";
import { createPortal } from "react-dom";
import { Link } from "react-router";
import { type Mentionnable, type Message } from "../../api/messagerie";
import { FUSEAU, heure, ilYa } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { FichiersDuMessage, LecteurNoteVocale } from "./Pieces";
import { ChoixReaction, PastillesReactions, REACTIONS_RAPIDES } from "./Reactions";

// Un message du fil et ce qu'on peut en faire, comme la bulle et le menu ··· de
// la v1 (campfire_lines/_line, ping_messages/_message) : le repère « Gardé de
// côté », la citation, le corps, les aperçus de liens, le résumé du fil sous
// sa racine ; le menu pose « Répondre dans le fil », « Répondre », « Garder de
// côté », « Modifier » et « Supprimer » selon les droits que le serveur a
// donnés pour CE message. Dans le panneau d'un fil (`dansLeFil`), ni résumé ni
// « Répondre dans le fil », comme `en_fil: true` en v1.

const lien = "font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune";
const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold ${focus}`;
// Le corps rendu par le serveur (`chat_rich_body` / `chat_body` de la v1, donc
// assaini) : mise en forme, liens qui s'ouvrent à côté, mentions surlignées.
const corpsRiche =
  "min-w-0 text-[15px] leading-relaxed text-encre [overflow-wrap:anywhere] [&_a]:text-prune [&_a]:underline [&_a[data-mention]]:no-underline [&_blockquote]:my-1 [&_blockquote]:border-l-4 [&_blockquote]:border-encre/15 [&_blockquote]:pl-3 [&_h1]:text-lg [&_h1]:font-bold [&_h2]:text-lg [&_h2]:font-bold [&_h3]:font-bold [&_h4]:font-bold [&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:m-0 [&_pre]:overflow-x-auto [&_pre]:whitespace-pre-wrap [&_pre]:rounded-lg [&_pre]:bg-fond-vide [&_pre]:p-2 [&_ul]:list-disc [&_ul]:pl-6";
const raccourci =
  "hidden h-7 w-7 items-center justify-center rounded-md text-[15px] leading-none text-texte-discret no-underline hover:bg-survol-liste hover:text-encre md:inline-flex";
const pluriel = (n: number, un: string, plusieurs: string) => `${n} ${n > 1 ? plusieurs : un}`;

export type Actions = {
  // Absent : pas de « Répondre » en citant (le panneau d'un fil a son composer).
  repondre?: () => void;
  // Le chemin React du fil d'une racine (ouvrir, résumé, « A répondu dans le fil »).
  lienFil?: (racine: number) => string;
  garder: () => void;
  // Poser un emoji en réaction, ou retirer le sien s'il y est déjà.
  reagir?: (emoji: string) => void;
  modifier: (html: string) => Promise<boolean>;
  supprimer: () => void;
  masquer: () => void;
  allerA: (id: number) => boolean;
};

type Props = {
  m: Message;
  ecriture: boolean;
  occupe: boolean;
  actions: Actions;
  mentionnables?: Mentionnable[];
  chargerMentionnables?: () => void;
  // Flèche haut dans le champ d'envoi vide : ouvrir la modification de ce message.
  modifierMaintenant?: boolean;
  surEditionOuverte?: () => void;
  // Vrai si le Fil a repris le focus (édition ouverte par flèche haut).
  rendreLeFocus?: () => boolean;
  dansLeFil?: boolean;
  // Same author a few minutes after the previous message: no avatar nor
  // name line, the time shows in the gutter on hover (Slack-like grouping).
  suite?: boolean;
};

export function LigneDuFil({ m, ecriture, occupe, actions, mentionnables, chargerMentionnables, modifierMaintenant, surEditionOuverte, rendreLeFocus, dansLeFil, suite = false }: Props) {
  const nom = m.auteur?.name ?? "Quelqu'un";
  const [edition, setEdition] = useState<string | null>(null);
  const [echec, setEchec] = useState(false);
  const champ = useRef<EditeurHandle>(null);
  // Le HTML tel que l'éditeur l'a ouvert : inchangé, on n'enregistre rien.
  const depart = useRef<string | null>(null);
  const menu = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (edition === null) return;
    depart.current = champ.current?.html() ?? null;
    champ.current?.focus();
  }, [edition !== null]); // eslint-disable-line react-hooks/exhaustive-deps

  const annuler = () => {
    setEdition(null);
    setEchec(false);
    if (!rendreLeFocus?.()) menu.current?.focus();
  };
  const enregistrer = (e?: FormEvent) => {
    e?.preventDefault();
    const html = champ.current?.html() ?? edition ?? "";
    if (!texteDe(html) || occupe) return;
    if (html === depart.current) return annuler();
    setEchec(false);
    void actions.modifier(html).then((ok) => {
      if (ok) setEdition(null);
      else setEchec(true);
    });
  };
  const [videEdition, setVideEdition] = useState(false);
  const ouvrirEdition = () => {
    setEchec(false);
    setVideEdition(false);
    setEdition(m.corps_edition ?? texteEnHtml(m.corps));
  };
  useEffect(() => {
    if (!modifierMaintenant) return;
    ouvrirEdition();
    surEditionOuverte?.();
  }, [modifierMaintenant]); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <article className={`group/msg relative flex gap-2.5 rounded-ligne px-2 md:gap-3 md:px-3 hover:bg-canevas/70 focus-within:bg-canevas/70 ${suite ? "py-0.5" : "mt-1.5 pb-0.5 pt-1.5"}`}>
      <span className="w-9 flex-none">
        {suite ? (
          <time
            dateTime={m.created_at}
            aria-hidden="true"
            className="hidden pt-[3px] text-right text-[11px] leading-5 text-texte-discret group-hover/msg:block group-focus-within/msg:block"
          >
            {heure(m.created_at)}
          </time>
        ) : (
          <span className="block pt-0.5">
            <Avatar name={nom} size={36} />
          </span>
        )}
      </span>
      <div className="min-w-0 flex-1">
        {/* Phone: the ··· button sits in the top right corner and the text flows
            around this spacer, instead of losing a whole column of width. */}
        <span aria-hidden="true" className="float-right h-8 w-9 md:hidden" />
        {suite ? (
          <p className="sr-only">
            {m.mien ? "Toi" : nom}, {heure(m.created_at)}
          </p>
        ) : (
          <p className="m-0 flex flex-wrap items-baseline gap-x-2">
            <span className="text-courant font-black text-encre">{m.mien ? "Toi" : nom}</span>
            <time
              dateTime={m.created_at}
              className="text-pastille text-texte-discret"
              title={new Intl.DateTimeFormat("fr-BE", { dateStyle: "full", timeStyle: "short", timeZone: FUSEAU }).format(new Date(m.created_at))}
            >
              {heure(m.created_at)}
            </time>
          </p>
        )}
        {m.garde_id !== null && (
          <p className="m-0 inline-flex items-center gap-1 text-pastille font-bold text-prune">
            <Icon name="signets" size={12} />
            Gardé de côté
          </p>
        )}
        {!dansLeFil && m.fil_de && m.fil_racine_id && actions.lienFil && (
          <p className="m-0">
            {/* A small grey label: the reply also went to the conversation, its thread stays one click away. */}
            <Link
              to={actions.lienFil(m.fil_racine_id)}
              aria-label={`A répondu dans le fil de ${m.fil_de}`}
              className={`inline-flex min-h-11 items-center gap-1 text-pastille text-texte-discret no-underline hover:text-prune hover:underline md:min-h-5 ${focus}`}
            >
              <Icon name="fil" size={12} />
              Dans le fil de {m.fil_de}
            </Link>
          </p>
        )}
        {m.reponse_a && <CitationDuMessage citation={m.reponse_a} allerA={actions.allerA} />}
        {edition === null ? (
          m.corps_html && <div className={corpsRiche} dangerouslySetInnerHTML={{ __html: m.corps_html }} />
        ) : (
          <form onSubmit={enregistrer} className="mt-1 flex flex-col gap-2">
            <EditeurRiche
              emojis
              ref={champ}
              id={`modifier-${m.id}`}
              label="Modifier ton message"
              initial={edition}
              onChange={(html) => setVideEdition(!texteDe(html))}
              onEchap={() => {
                annuler();
                return true;
              }}
              mentionnables={mentionnables}
              chargerMentionnables={chargerMentionnables}
            />
            {echec && (
              <p role="alert" className="m-0 text-sm font-bold text-alerte">
                Ta modification n'est pas enregistrée. Réessaie.
              </p>
            )}
            <p className="m-0 flex flex-wrap justify-end gap-2">
              <button type="button" onClick={annuler} className={`${bouton} text-prune underline`}>
                Annuler
              </button>
              <button type="submit" aria-disabled={occupe || videEdition} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
                {occupe ? "Enregistrement…" : "Enregistrer"}
              </button>
            </p>
          </form>
        )}
        {m.note_vocale && <LecteurNoteVocale note={m.note_vocale} />}
        <FichiersDuMessage fichiers={m.fichiers} />
        {m.apercus.map((a) => (
          <div key={a.url} className="mt-2 flex max-w-xl gap-3 border-l-4 border-encre/10 py-0.5 pl-3">
            <div className="min-w-0 flex-1">
              <p className="m-0 truncate text-sm font-semibold text-texte-discret">{a.site}</p>
              <a href={a.url} target="_blank" rel="noopener noreferrer nofollow" className={`block leading-snug [overflow-wrap:anywhere] ${lien}`}>
                {a.titre || a.url}
              </a>
              {a.description && <p className="m-0 mt-0.5 line-clamp-3 text-sm text-encre-douce [overflow-wrap:anywhere]">{a.description}</p>}
              {m.apercu_masquable && ecriture && (
                <button type="button" onClick={actions.masquer} aria-disabled={occupe} className={`${bouton} -ml-4 text-sm text-encre-douce underline`}>
                  Retirer l'aperçu
                </button>
              )}
            </div>
            {a.image && <img src={a.image} alt="" loading="lazy" className="h-16 w-16 flex-none rounded-md border border-encre/10 object-cover sm:h-24 sm:w-32" />}
          </div>
        ))}
        <PastillesReactions m={m} ecriture={ecriture} reagir={actions.reagir} />
        {!dansLeFil && m.reponses > 0 && actions.lienFil && (
          // Le résumé de `_resume_fil` : les derniers répondants, « N réponses »,
          // l'heure de la dernière. Il ouvre le fil.
          <Link
            to={actions.lienFil(m.id)}
            data-resume-fil={m.id}
            aria-label={`${pluriel(m.reponses, "réponse", "réponses")} dans le fil${m.derniere_reponse_at ? `, dernière ${ilYa(m.derniere_reponse_at)}` : ""}`}
            className={`group/fil mt-1 inline-flex min-h-11 max-w-full items-center gap-2 rounded-ligne border border-transparent py-1 pl-1 pr-3 text-pastille no-underline hover:border-encre/10 hover:bg-white md:min-h-8 ${focus}`}
          >
            <span aria-hidden="true" className="flex flex-none -space-x-1">
              {m.derniers_repondants.map((p) => (
                <Avatar key={p.id} name={p.name} size={22} />
              ))}
            </span>
            <span className="flex-none whitespace-nowrap font-black text-prune">{pluriel(m.reponses, "réponse", "réponses")}</span>
            {m.derniere_reponse_at && <span className="min-w-0 truncate text-texte-discret">Dernière réponse {ilYa(m.derniere_reponse_at)}</span>}
            <span aria-hidden="true" className="hidden text-prune group-hover/fil:inline">
              Voir le fil ›
            </span>
          </Link>
        )}
      </div>
      <div className={`absolute right-0 ${suite ? "-top-2" : "top-0"} md:-top-3.5 md:right-3 md:z-10 md:flex md:items-center md:gap-0.5 md:rounded-icone md:border md:border-encre/12 md:bg-white md:p-0.5 md:opacity-0 md:shadow-carte-douce md:group-focus-within/msg:opacity-100 md:group-hover/msg:opacity-100 md:has-[[aria-expanded=true]]:opacity-100`}>
        {/* Mouse shortcuts of the ··· menu: out of the tab order, the menu keeps every gesture for the keyboard. */}
        {ecriture && actions.reagir &&
          ["👍", "❤️"].map((emoji) => (
            <button key={emoji} type="button" tabIndex={-1} title={`Réagir ${emoji}`} aria-label={`Réagir ${emoji}`} onClick={() => actions.reagir?.(emoji)} className={raccourci}>
              {emoji}
            </button>
          ))}
        {ecriture && !dansLeFil && actions.lienFil && (
          <Link to={actions.lienFil(m.fil_racine_id ?? m.id)} state={{ composer: true }} tabIndex={-1} title="Répondre dans le fil" aria-label="Répondre dans le fil" className={raccourci}>
            <Icon name="fil" size={15} />
          </Link>
        )}
        <button type="button" tabIndex={-1} title={m.garde_id !== null ? "Ne plus garder de côté" : "Garder de côté"} aria-label={m.garde_id !== null ? "Ne plus garder de côté" : "Garder de côté"} onClick={actions.garder} className={raccourci}>
          <Icon name="signets" size={15} />
        </button>
        <MenuDuMessage
        m={m}
        nom={nom}
        ecriture={ecriture}
        bouton={menu}
        actions={actions}
        modifier={ouvrirEdition}
        />
      </div>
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
        className={`mt-0.5 mb-1 flex min-h-11 items-center border-l-2 border-encre/20 pl-2 text-sm text-encre-douce no-underline hover:border-prune/50 ${focus}`}
      >
        <span className="min-w-0 [overflow-wrap:anywhere]">
          <span className="font-bold">{citation.auteur ?? "Quelqu'un"}</span> · {citation.extrait}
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

// Le menu ··· : un bouton de 44 px, un menu au clavier (flèches, Début, Fin),
// Échap ou Tab le ferme et rend le focus au bouton. Le menu sort de la zone qui
// défile (portail, position fixe calée sur le bouton, ouvert vers le haut quand
// la place manque dessous) : sinon il y serait rogné, au dernier message surtout.
// Sur un petit écran, c'est une feuille posée en bas de l'écran.
const PETIT_ECRAN = "(max-width: 639px)";
const petitEcran = () => typeof window.matchMedia === "function" && window.matchMedia(PETIT_ECRAN).matches;

function MenuDuMessage({ m, nom, ecriture, bouton, actions, modifier }: PropsMenu) {
  const [ouvert, setOuvert] = useState(false);
  const [choixReaction, setChoixReaction] = useState(false);
  const [feuille, setFeuille] = useState(false);
  const [place, setPlace] = useState<CSSProperties>({ visibility: "hidden" });
  const liste = useRef<HTMLDivElement>(null);
  const items = () => [...(liste.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  // La position se calcule avant que le menu ne se peigne : sous le bouton, ou
  // au-dessus si la place manque, jamais hors de l'écran.
  useLayoutEffect(() => {
    if (!ouvert || feuille) return;
    const caler = () => {
      const b = bouton.current?.getBoundingClientRect();
      const h = liste.current?.offsetHeight ?? 0;
      if (!b) return;
      const marge = 8;
      const dessous = window.innerHeight - b.bottom - marge;
      const top = dessous >= h + 4 || b.top < h + marge ? Math.min(b.bottom + 4, Math.max(marge, window.innerHeight - h - marge)) : b.top - h - 4;
      setPlace({ position: "fixed", top, right: Math.max(marge, window.innerWidth - b.right) });
    };
    caler();
    window.addEventListener("resize", caler);
    return () => window.removeEventListener("resize", caler);
  }, [ouvert, feuille]); // eslint-disable-line react-hooks/exhaustive-deps

  // Le focus va au premier item une fois le menu VISIBLE : un élément en
  // `visibility: hidden` ne prend pas le focus, qui resterait sur le bouton.
  const focusPose = useRef(false);
  useLayoutEffect(() => {
    if (!ouvert) {
      focusPose.current = false;
      return;
    }
    if (focusPose.current || (!feuille && place.visibility === "hidden")) return;
    focusPose.current = true;
    items()[0]?.focus({ preventScroll: true });
  }, [ouvert, feuille, place]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (!ouvert) return;
    // La feuille se ferme par son fond (ci-dessous) : fermer au toucher du
    // document démonterait le fond avant le clic, qui tomberait sur la page.
    const dehors = (e: MouseEvent) => {
      if (feuille) return;
      const cible = e.target as Node;
      if (!liste.current?.contains(cible) && !bouton.current?.contains(cible)) setOuvert(false);
    };
    // Le fil qui défile sous un menu calé sur le bouton le décrocherait : on le ferme.
    const defile = (e: Event) => {
      if (!feuille && !liste.current?.contains(e.target as Node)) setOuvert(false);
    };
    document.addEventListener("mousedown", dehors);
    document.addEventListener("scroll", defile, true);
    return () => {
      document.removeEventListener("mousedown", dehors);
      document.removeEventListener("scroll", defile, true);
    };
  }, [ouvert, feuille]); // eslint-disable-line react-hooks/exhaustive-deps

  const editable = ecriture && m.editable;

  const basculer = () => {
    if (!ouvert) {
      setFeuille(petitEcran());
      setPlace({ visibility: "hidden" });
    }
    setOuvert((o) => !o);
  };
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
    else if (e.key === "Escape" || e.key === "Tab") {
      // Le menu vit en fin de page (portail) : Tab y perdrait le focus.
      e.preventDefault();
      fermer();
    }
  };

  const item = `flex min-h-11 w-full items-center px-4 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`;
  const auteur = m.mien ? "ton message" : `le message de ${nom}`;

  const reagir = ecriture ? actions.reagir : undefined;
  const contenu = (
    <>
      {reagir && (
        // La grille de la v1 (`Boost::QUICK_MENU`) : huit emojis en tête du menu.
        <div role="group" aria-label="Réagir" className="grid grid-cols-4 gap-0.5 border-b border-encre/10 px-2 pb-1">
          {REACTIONS_RAPIDES.map((e) => {
            const pose = m.boosts.some((b) => b.mien && b.contenu === e);
            return (
              <button
                key={e}
                type="button"
                role="menuitem"
                aria-label={pose ? `Retirer ta réaction ${e}` : `Réagir avec ${e}`}
                title={pose ? `Retirer ta réaction ${e}` : `Réagir avec ${e}`}
                onClick={choisir(() => reagir(e))}
                className={`h-11 min-w-11 rounded-lg text-xl hover:bg-survol-liste ${pose ? "bg-tuile-lavande" : ""} ${focus}`}
              >
                {e}
              </button>
            );
          })}
        </div>
      )}
      <div>
        {reagir && (
          <button type="button" role="menuitem" onClick={choisir(() => setChoixReaction(true), false)} className={item}>
            Ajouter une réaction…
          </button>
        )}
        {ecriture && actions.lienFil && (
          <Link to={actions.lienFil(m.fil_racine_id ?? m.id)} state={{ composer: true }} role="menuitem" onClick={() => setOuvert(false)} className={`${item} no-underline`}>
            Répondre dans le fil
          </Link>
        )}
        {ecriture && actions.repondre && (
          <button type="button" role="menuitem" onClick={choisir(actions.repondre, false)} className={item}>
            Répondre
          </button>
        )}
        {/* Une marque à soi, permise même en lecture seule : elle n'écrit rien dans la conversation. */}
        <button type="button" role="menuitem" onClick={choisir(actions.garder)} className={item}>
          {m.garde_id !== null ? "Ne plus garder de côté" : "Garder de côté"}
        </button>
        {editable && (
          <button type="button" role="menuitem" onClick={choisir(modifier, false)} className={item}>
            Modifier
          </button>
        )}
        {m.destroyable && (
          <button type="button" role="menuitem" onClick={choisir(actions.supprimer)} className={`${item} text-alerte`}>
            Supprimer
          </button>
        )}
      </div>
    </>
  );

  return (
    <div className="flex">
      <button
        ref={bouton}
        type="button"
        data-menu-message={m.id}
        aria-haspopup="menu"
        aria-expanded={ouvert}
        aria-label={`Actions sur ${auteur}`}
        onClick={basculer}
        className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste md:h-7 md:w-7 md:rounded-md md:text-base ${focus}`}
      >
        <span aria-hidden="true">···</span>
      </button>
      {ouvert &&
        createPortal(
          <>
            {feuille && (
              <div
                aria-hidden="true"
                data-fond-menu
                // Le toucher est retenu ; le fond se ferme au clic, et le clic
                // ne retombe sur rien dessous.
                onPointerDown={(e) => e.preventDefault()}
                onMouseDown={(e) => e.preventDefault()}
                onClick={(e) => {
                  e.preventDefault();
                  e.stopPropagation();
                  fermer();
                }}
                className="fixed inset-0 z-40 bg-encre/30"
              />
            )}
            <div
              ref={liste}
              role="menu"
              aria-label={`Actions sur ${auteur}`}
              onKeyDown={surTouche}
              data-feuille={feuille || undefined}
              style={feuille ? undefined : place}
              className={
                feuille
                  ? "fixed inset-x-0 bottom-0 z-50 rounded-t-2xl border-t border-encre/10 bg-white pb-[max(0.5rem,env(safe-area-inset-bottom))] pt-2 shadow-lg"
                  : "z-50 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white py-1 shadow-lg"
              }
            >
              {contenu}
            </div>
          </>,
          document.body,
        )}
      {choixReaction && reagir && (
        <ChoixReaction
          ancre={bouton}
          onChoisir={(e) => {
            setChoixReaction(false);
            bouton.current?.focus();
            reagir(e);
          }}
          onFermer={() => {
            setChoixReaction(false);
            bouton.current?.focus();
          }}
        />
      )}
    </div>
  );
}
