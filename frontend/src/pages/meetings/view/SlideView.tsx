import { useEffect, useRef, useState, type ReactNode } from "react";
import { useMoveSlide, useProjectSlides, type AgendaPoint, type MeetingPage, type SlideDeck } from "../../../api/meetings";
import type { Me } from "../../../api/me";
import { focus } from "../../academy/AcademyLayout";
import { refusal, type Feedback } from "../Common";
import { MyNotes, PointNotes } from "./Center";
import { Timer } from "./Timer";
import { firstName } from "./calculations";
import { SlideButton, SlideRender, Key } from "./Slides";
import { Face } from "./Face";

// LA VUE SLIDES (Michael, 2026-12-17) : les slides du point à gauche, sur les
// deux tiers, et à droite, sur toute la hauteur, ce qu'on écrit pendant
// qu'elles défilent : « Notes du point », « Mes notes », « Tâches »,
// « Décisions ». La slide est PARTAGÉE : chacun peut avancer depuis son
// ordinateur, et l'écran projeté suit, parce que celui qui projette n'est pas
// forcément celui qui présente le point.

export type SlideTab = "partage" | "moi" | "taches" | "decisions";

export function urlProjection(m: MeetingPage, point: AgendaPoint) {
  return `/app/meetings/${m.id}/projection?item=${point.id}`;
}

// Ouvre (ou retrouve) la fenêtre de projection. Avec deux écrans et l'accord
// du navigateur, elle s'ouvre directement sur l'autre écran.
async function openProjection(url: string): Promise<Window | null> {
  let place = "popup=yes,width=1280,height=720";
  try {
    const w = window as unknown as { getScreenDetails?: () => Promise<{ screens: { availLeft: number; availTop: number; availWidth: number; availHeight: number }[]; currentScreen: unknown }> };
    if (w.getScreenDetails) {
      const d = await w.getScreenDetails();
      const other = d.screens.find((s) => s !== d.currentScreen);
      if (other) place = `popup=yes,left=${other.availLeft},top=${other.availTop},width=${other.availWidth},height=${other.availHeight}`;
    }
  } catch {
    // Pas d'accès aux écrans : la fenêtre s'ouvre ici, on la glisse sur le projecteur.
  }
  return window.open(url, "semisto-projection", place);
}

export function SlideView({
  m,
  me,
  point,
  deck,
  feedback,
  tab: tab,
  setTab,
  onClose,
  onProcessed,
  onMore5,
  taches: tasks,
  decisions,
}: {
  m: MeetingPage;
  me: Me | undefined;
  point: AgendaPoint;
  deck: SlideDeck;
  feedback: Feedback;
  tab: SlideTab;
  setTab: (o: SlideTab) => void;
  onClose: () => void;
  onProcessed: () => void;
  onMore5: () => void;
  taches: ReactNode;
  decisions: ReactNode;
}) {
  const move = useMoveSlide(m.id, me ? { id: me.id, name: me.first_name?.trim() || me.name } : null);
  const projection = useProjectSlides(m.id);
  const pane = useRef<Window | null>(null);
  const [comesMove, setMoveComes] = useState(0);
  const i = deck.current_index;
  const iProjette = Boolean(me && deck.projector_id === me.id);

  const go = (n: number) => {
    const target = Math.max(0, Math.min(deck.count - 1, n));
    if (target === i) return;
    setMoveComes((x) => x + 1);
    move.mutate({ itemId: point.id, index: target }, { onError: (e) => feedback.announce(refusal(e)) });
  };

  const project = async () => {
    if (iProjette) {
      pane.current?.close();
      pane.current = null;
      projection.mutate({ itemId: point.id, on: false });
      feedback.announce("Tu ne projettes plus.");
      return;
    }
    pane.current = await openProjection(urlProjection(m, point));
    projection.mutate(
      { itemId: point.id, on: true },
      {
        onSuccess: () => feedback.announce("Les slides sont projetées. Tout le monde peut avancer, l'écran projeté suit."),
        onError: (e) => feedback.announce(refusal(e)),
      },
    );
  };

  // ← → les slides, P projeter, Échap revient à la vue réunion. Jamais en écrivant.
  const actions = useRef({ go, project, onClose, i });
  actions.current = { go, project, onClose, i };
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.metaKey || e.ctrlKey || e.altKey || e.defaultPrevented) return;
      const target = e.target as HTMLElement | null;
      if (target && (target.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(target.tagName))) return;
      if (e.key === "ArrowRight" || e.key === "PageDown") {
        e.preventDefault();
        actions.current.go(actions.current.i + 1);
      } else if (e.key === "ArrowLeft" || e.key === "PageUp") {
        e.preventDefault();
        actions.current.go(actions.current.i - 1);
      } else if (e.key.toLowerCase() === "p") {
        e.preventDefault();
        void actions.current.project();
      } else if (e.key === "Escape") {
        actions.current.onClose();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  const whoMoved = deck.moved_by
    ? me && deck.moved_by_id === me.id
      ? comesMove
        ? "Tu as changé de slide, l'écran projeté suit"
        : null
      : `${firstName(deck.moved_by)} a affiché la slide ${i + 1}`
    : null;
  const current = point.state === "current";
  const nbTasks = m.actions.length;
  const nbDecisions = m.decisions?.length ?? 0;
  const tabs: [SlideTab, string, number | null][] = [
    ["partage", "Notes du point", null],
    ["moi", "Mes notes", null],
    ["taches", "Tâches", nbTasks],
    ["decisions", "Décisions", nbDecisions],
  ];

  return (
    <div className="grid min-h-0 flex-1 grid-cols-[minmax(0,2fr)_minmax(0,1fr)] pb-[60px]" data-testid="slides-view">
      <section aria-label="Slides du point" className="flex min-h-0 flex-col bg-[#1e1c2b] text-white">
        <div className="flex flex-none items-center gap-3 px-5 py-3.5">
          <button type="button" onClick={onClose} className={`inline-flex h-9 flex-none items-center gap-1.5 rounded-full border-[1.5px] border-white/25 pr-3.5 pl-2.5 text-sm font-bold hover:bg-white/8 ${focus}`} data-testid="slides-close">
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" aria-hidden="true">
              <path d="M15 6l-6 6 6 6" />
            </svg>
            Vue réunion
          </button>
          <span className="min-w-0 flex-1 truncate text-sm text-[#cfcbe0]">{deck.label}</span>
          <span
            title="Les slides sont partagées par toute la réunion : chacun peut avancer depuis son ordinateur, l'écran projeté suit."
            className="inline-flex h-8 flex-none items-center gap-2 whitespace-nowrap rounded-full bg-white/8 pr-3 pl-1.5 text-[13px] text-[#e6e3f3]"
            data-testid="slides-shared"
          >
            {deck.projector ? <Face name={deck.projector} size={22} /> : <span className="w-0.5" />}
            {deck.projector ? (iProjette ? "Tu projettes" : `${firstName(deck.projector)} projette`) : "Partagées"}
            <span className="h-1.5 w-1.5 rounded-full bg-[#5fae64]" aria-hidden="true" />
            tout le monde suit
          </span>
          <button
            type="button"
            onClick={() => void project()}
            aria-pressed={iProjette}
            aria-keyshortcuts="P"
            title="Envoyer les slides sur le 2e écran (projecteur). Ici, tu gardes les notes et le chrono."
            className={`inline-flex h-9 flex-none items-center gap-2 rounded-full px-3.5 text-sm font-bold ${iProjette ? "bg-point-miel text-encre" : "bg-white text-encre hover:bg-[#f1eefb]"} ${focus}`}
            data-testid="slides-project"
          >
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <rect x="2" y="4" width="14" height="10" rx="1.5" />
              <path d="M9 14v3M6 17h6" />
              <path d="M19 8h3v8h-6" />
            </svg>
            {iProjette ? "Projeté sur le 2e écran" : "Projeter"}
          </button>
        </div>

        <SlideRender deck={deck} index={i} className="flex-1 px-7 py-1" />

        <div className="flex flex-none items-center justify-center gap-3.5 px-5 pt-3 pb-2">
          <SlideButton direction="avant" large={false} onClick={() => go(i - 1)} disabled={i <= 0} />
          <span aria-live="polite" className="min-w-16 text-center text-[15px] font-black tabular-nums" data-testid="slides-counter">
            {i + 1} / {deck.count}
          </span>
          <SlideButton direction="apres" large={false} onClick={() => go(i + 1)} disabled={i >= deck.count - 1} />
          {whoMoved && (
            <span key={`${i}-${deck.moved_by}`} className="text-[13px] text-[#cfcbe0] motion-safe:animate-[apparait_.3s_ease-out]" data-testid="slides-mover">
              {whoMoved}
            </span>
          )}
          {iProjette && (
            <span className="ml-2 inline-flex items-center gap-2 text-[13px] text-[#cfcbe0]">
              Suivante :
              {i + 1 < deck.count ? (
                <span className="block aspect-video w-20 overflow-hidden rounded-md bg-white/10">
                  <SlideRender deck={deck} index={i + 1} shadow={false} className="h-full w-full" label={`Slide suivante, ${i + 2} sur ${deck.count}`} />
                </span>
              ) : (
                <b className="text-white">fin des slides</b>
              )}
            </span>
          )}
        </div>

        <div className="flex flex-none gap-2 overflow-x-auto px-5 pt-2 pb-4" role="list" aria-label="Aller à une slide">
          {Array.from({ length: deck.count }, (_, n) => (
            <span role="listitem" key={n} className="flex min-w-11 flex-1">
              <button
                type="button"
                onClick={() => go(n)}
                aria-label={`Slide ${n + 1}`}
                aria-current={n === i ? "true" : undefined}
                className={`h-9 w-full rounded-lg text-[13px] font-bold tabular-nums ${n === i ? "bg-white text-encre shadow-[inset_0_0_0_2px_#e8b93a]" : "bg-white/10 text-[#e6e3f3] hover:bg-white/18"} ${focus}`}
              >
                {n + 1}
              </button>
            </span>
          ))}
        </div>
        <p className="m-0 flex flex-none flex-wrap gap-x-3.5 gap-y-1 px-5 pb-3.5 text-xs text-[#a9a5bf]">
          <span className="inline-flex items-center gap-1">
            <Key>←</Key> <Key>→</Key> slides
          </span>
          {m.can_organize && current && (
            <span className="inline-flex items-center gap-1">
              <Key>T</Key> traité
            </span>
          )}
          {m.can_write && (
            <span className="inline-flex items-center gap-1">
              <Key>D</Key> décision
            </span>
          )}
          <span className="inline-flex items-center gap-1">
            <Key>N</Key> tâche
          </span>
          <span className="inline-flex items-center gap-1">
            <Key>P</Key> projeter
          </span>
        </p>
      </section>

      <section aria-label="Notes du point" className="flex min-h-0 flex-col border-l border-encre/8 bg-[#f6f2ea]">
        <div className="flex flex-none flex-col gap-2.5 px-[22px] pt-[18px] pb-3">
          <div className="flex flex-wrap items-center justify-between gap-2.5">
            <p className="m-0 whitespace-nowrap text-xs font-black uppercase tracking-[0.1em] text-texte-discret">{current ? "Point en cours" : "Slides du point"}</p>
            {current && point.current_since && <Timer since={point.current_since} planned={point.duration_minutes} organized={m.can_organize} onMore5={onMore5} onNext={onProcessed} compact debut />}
          </div>
          <h2 className="m-0 text-[22px] font-black leading-tight text-encre" data-testid="slides-point-title">
            {point.title}
          </h2>
          <div role="tablist" aria-label="À côté des slides" className="flex flex-wrap items-center gap-1">
            {tabs.map(([key, label, n]) => (
              <button
                key={key}
                type="button"
                role="tab"
                aria-selected={tab === key}
                onClick={() => setTab(key)}
                className={`inline-flex h-8 items-center gap-1.5 rounded-full px-3 text-[13px] font-bold ${tab === key ? "bg-encre text-white" : "text-encre-douce hover:bg-encre/[0.06]"} ${focus}`}
              >
                {label}
                {n !== null && <span className={`grid h-5 min-w-5 place-items-center rounded-full px-1 text-[11px] ${tab === key ? "bg-white/20" : "bg-encre/8"}`}>{n}</span>}
              </button>
            ))}
          </div>
        </div>
        <div role="tabpanel" className={`min-h-0 flex-1 px-4 pb-4 ${tab === "partage" || tab === "moi" ? "flex flex-col" : "overflow-y-auto overscroll-contain"}`} data-testid="slides-side">
          {tab === "partage" ? (
            <PointNotes key={point.id} m={m} point={point} feedback={feedback} full />
          ) : tab === "moi" ? (
            <MyNotes m={m} feedback={feedback} full />
          ) : tab === "taches" ? (
            <div className="-mx-4">{tasks}</div>
          ) : (
            <div className="-mx-4">{decisions}</div>
          )}
        </div>
      </section>
    </div>
  );
}
