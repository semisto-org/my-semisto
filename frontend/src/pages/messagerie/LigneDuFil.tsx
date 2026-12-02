import { useEffect, useLayoutEffect, useRef, useState, type CSSProperties, type FormEvent, type KeyboardEvent, type RefObject } from "react";
import { EditeurRiche, type EditeurHandle } from "./EditeurRiche";
import { texteDe, texteEnHtml } from "./riche";
import { createPortal } from "react-dom";
import { Link } from "react-router";
import { REACTIONS, type Mentionnable, type Message } from "../../api/messagerie";
import { FUSEAU, heure, ilYa } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";

// Un message du fil et ce qu'on peut en faire, comme la bulle et le menu ··· de
// la v1 (campfire_lines/_line, ping_messages/_message) : le repère « Gardé de
// côté », la citation, le corps, les aperçus de liens, les réactions et qui
// les a posées, le résumé du fil sous sa racine ; le menu pose la grille de
// réaction, « Répondre dans le fil », « Répondre », « Garder de côté »,
// « Modifier » et « Supprimer » selon les droits que le serveur a donnés pour
// CE message. Dans le panneau d'un fil (`dansLeFil`), ni résumé ni « Répondre
// dans le fil », comme `en_fil: true` en v1.

const lien = "font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600";
const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold ${focus}`;
// Le corps rendu par le serveur (`chat_rich_body` / `chat_body` de la v1, donc
// assaini) : mise en forme, liens qui s'ouvrent à côté, mentions surlignées.
const corpsRiche =
  "min-w-0 text-[15px] leading-relaxed text-loam-900 [overflow-wrap:anywhere] [&_a]:text-brand-700 [&_a]:underline [&_a[data-mention]]:no-underline [&_blockquote]:my-1 [&_blockquote]:border-l-4 [&_blockquote]:border-loam-200 [&_blockquote]:pl-3 [&_h1]:text-lg [&_h1]:font-bold [&_h2]:text-lg [&_h2]:font-bold [&_h3]:font-bold [&_h4]:font-bold [&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:m-0 [&_pre]:overflow-x-auto [&_pre]:whitespace-pre-wrap [&_pre]:rounded-lg [&_pre]:bg-loam-50 [&_pre]:p-2 [&_ul]:list-disc [&_ul]:pl-6";
const pluriel = (n: number, un: string, plusieurs: string) => `${n} ${n > 1 ? plusieurs : un}`;

export type Actions = {
  reagir: (contenu: string) => void;
  retirer: (reaction: number, contenu: string) => void;
  // Absent : pas de « Répondre » en citant (le panneau d'un fil a son composer).
  repondre?: () => void;
  // Le chemin React du fil d'une racine (ouvrir, résumé, « A répondu dans le fil »).
  lienFil?: (racine: number) => string;
  garder: () => void;
  modifier: (html: string) => Promise<boolean>;
  supprimer: () => void;
  masquer: () => void;
  allerA: (id: number) => boolean;
};

type Props = {
  m: Message;
  v1: string;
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
};

export function LigneDuFil({ m, v1, ecriture, occupe, actions, mentionnables, chargerMentionnables, modifierMaintenant, surEditionOuverte, rendreLeFocus, dansLeFil }: Props) {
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
        {m.garde_id !== null && (
          <p className="m-0 text-xs font-bold text-brand-700">
            <span aria-hidden="true">🔖 </span>Gardé de côté
          </p>
        )}
        {!dansLeFil && m.fil_de && m.fil_racine_id && actions.lienFil && (
          <p className="m-0 text-xs text-loam-600">
            <Link to={actions.lienFil(m.fil_racine_id)} className={`inline-flex min-h-11 items-center ${lien}`}>
              A répondu dans le fil de {m.fil_de}
            </Link>
          </p>
        )}
        {m.reponse_a && <CitationDuMessage citation={m.reponse_a} allerA={actions.allerA} />}
        {edition === null ? (
          m.corps_html && <div className={corpsRiche} dangerouslySetInnerHTML={{ __html: m.corps_html }} />
        ) : (
          <form onSubmit={enregistrer} className="mt-1 flex flex-col gap-2">
            <EditeurRiche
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
              <p role="alert" className="m-0 text-sm font-bold text-humus-700">
                Ta modification n'est pas enregistrée. Réessaie.
              </p>
            )}
            <p className="m-0 flex flex-wrap justify-end gap-2">
              <button type="button" onClick={annuler} className={`${bouton} text-brand-700 underline`}>
                Annuler
              </button>
              <button type="submit" aria-disabled={occupe || videEdition} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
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
                  Retirer l'aperçu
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
        {!dansLeFil && m.reponses > 0 && actions.lienFil && (
          // Le résumé de `_resume_fil` : les derniers répondants, « N réponses »,
          // l'heure de la dernière. Il ouvre le fil.
          <Link
            to={actions.lienFil(m.id)}
            data-resume-fil={m.id}
            aria-label={`${pluriel(m.reponses, "réponse", "réponses")} dans le fil${m.derniere_reponse_at ? `, dernière ${ilYa(m.derniere_reponse_at)}` : ""}`}
            className={`mt-1 inline-flex min-h-11 max-w-full items-center gap-2 rounded-md pr-2 text-sm no-underline hover:bg-loam-900/5 ${focus}`}
          >
            <span aria-hidden="true" className="flex flex-none -space-x-1">
              {m.derniers_repondants.map((p) => (
                <Avatar key={p.id} name={p.name} size={20} />
              ))}
            </span>
            <span className="font-bold text-brand-700 underline">{pluriel(m.reponses, "réponse", "réponses")}</span>
            {m.derniere_reponse_at && <span className="min-w-0 truncate text-xs text-loam-600">dernière {ilYa(m.derniere_reponse_at)}</span>}
          </Link>
        )}
      </div>
      <MenuDuMessage
        m={m}
        nom={nom}
        ecriture={ecriture}
        bouton={menu}
        actions={actions}
        modifier={ouvrirEdition}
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
        className={`mt-0.5 mb-1 flex min-h-11 items-center border-l-2 border-loam-300 pl-2 text-sm text-loam-700 no-underline hover:border-brand-400 ${focus}`}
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

  const item = `flex min-h-11 w-full items-center px-4 text-left text-[15px] text-loam-900 hover:bg-loam-900/5 ${focus}`;
  const auteur = m.mien ? "ton message" : `le message de ${nom}`;

  const contenu = (
    <>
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
          <button type="button" role="menuitem" onClick={choisir(actions.supprimer)} className={`${item} text-humus-700`}>
            Supprimer
          </button>
        )}
      </div>
    </>
  );

  return (
    <div className="flex-none self-start">
      <button
        ref={bouton}
        type="button"
        data-menu-message={m.id}
        aria-haspopup="menu"
        aria-expanded={ouvert}
        aria-label={`Actions sur ${auteur}`}
        onClick={basculer}
        className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-xl leading-none text-loam-600 hover:bg-loam-900/5 ${focus}`}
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
                className="fixed inset-0 z-40 bg-loam-900/30"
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
                  ? "fixed inset-x-0 bottom-0 z-50 rounded-t-2xl border-t border-loam-200 bg-white pb-[max(0.5rem,env(safe-area-inset-bottom))] pt-2 shadow-lg"
                  : "z-50 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-loam-200 bg-white py-1 shadow-lg"
              }
            >
              {contenu}
            </div>
          </>,
          document.body,
        )}
    </div>
  );
}
