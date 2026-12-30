import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { useMe } from "../../../api/me";
import { useEditPoint, useFinishPoint, useMoveSlide, useMoveToPoint, useReorderPoints, type AgendaPoint, type MeetingPage } from "../../../api/meetings";
import { Face } from "./Face";
import { focus } from "../../academy/AcademyLayout";
import { refusal, type Feedback } from "../Common";
import { Center } from "./Center";
import { Closing } from "./Closing";
import { Decide, type DecideHandle } from "./Decide";
import { ClosingDecisions, DecisionList, NewDecision, type DecisionHandle } from "./Decisions";
import { Agenda } from "./Agenda";
import { SideDrawer } from "./Drawer";
import { MobileViewer } from "./Slides";
import { SlideView, type SlideTab } from "./SlideView";
import { meetingEnd, hour, numbers, finished } from "./calculations";

// LA VUE RÉUNION (Michael, 2026-12-17, d'après le « mode réunion » de Claudy et
// la maquette « Vue réunion en cours ») : pendant la réunion, la page laisse la
// place à un écran plein, sans rail ni My Bar. En haut, la barre sombre (la
// réunion, ses heures, qui est là, où on en est, « Terminer ») ; à gauche
// l'ordre du jour, qui se vide à mesure que les points se terminent ; au centre
// le point, son chrono et ses notes ; à droite ce qu'on en tire ; en bas, le
// tiroir des tâches de la réunion. Sur téléphone, trois onglets (Notes,
// Décider, Points) et « Traité » toujours sous le pouce.

export const MEETING_VIEW_KEY = "semisto.vue-reunion";

export function wantedMeetingView(id: number): boolean {
  try {
    return window.sessionStorage.getItem(`${MEETING_VIEW_KEY}:${id}`) !== "off";
  } catch {
    return true;
  }
}

export function retainMeetingView(id: number, on: boolean) {
  try {
    const key = `${MEETING_VIEW_KEY}:${id}`;
    if (on) window.sessionStorage.removeItem(key);
    else window.sessionStorage.setItem(key, "off");
  } catch {
    // Navigation privée : le choix vaut pour cet affichage.
  }
}

type Tab = "notes" | "decider" | "points";

export function MeetingView({ m, feedback, onLeave }: { m: MeetingPage; feedback: Feedback; onLeave: () => void }) {
  const me = useMe().data;
  const organized = m.can_organize;
  const [seen, setSeen] = useState<number | null>(null);
  const [tab, setTab] = useState<Tab>("notes");
  const [drawer, setDrawer] = useState(false);
  const [closing, setClosing] = useState(false);
  const [bounce, setBounce] = useState(0);
  const [decisionBounce, setDecisionBounce] = useState(0);
  const decide = useRef<DecideHandle>(null);
  const decision = useRef<DecisionHandle>(null);
  const finish = useFinishPoint(m.id);
  const pass = useMoveToPoint(m.id);
  const reorder = useReorderPoints(m.id);
  const [order, setOrder] = useState<number[] | null>(null);
  // Les slides du point : la vue 2/3 + 1/3 (ordinateur) ou la visionneuse (téléphone).
  const [slides, setSlides] = useState(false);
  const [slideTab, setSlideTab] = useState<SlideTab>("partage");
  const [viewer, setViewer] = useState(false);
  const moveSlide = useMoveSlide(m.id, me ? { id: me.id, name: me.first_name?.trim() || me.name } : null);
  const extend = useEditPoint(m.id);

  // L'ordre affiché : celui qu'on vient de poser au glisser, le temps que le
  // serveur le confirme, sinon celui de la réunion.
  const agenda = useMemo(() => {
    if (!order) return m.agenda;
    const byId = new Map(m.agenda.map((p) => [p.id, p]));
    const sorted = order.map((id) => byId.get(id)).filter((p): p is AgendaPoint => Boolean(p));
    return sorted.length === m.agenda.length ? sorted : m.agenda;
  }, [m.agenda, order]);
  useEffect(() => setOrder(null), [m.agenda]);

  const current = agenda.find((p) => p.state === "current") ?? null;
  const poster = agenda.find((p) => p.id === seen) ?? current ?? agenda.find((p) => !finished(p)) ?? agenda[agenda.length - 1] ?? null;
  const nums = useMemo(() => numbers(agenda), [agenda]);
  const totalPoints = nums.size;
  const processed = agenda.filter((p) => p.kind === "point" && finished(p)).length;

  // Le point vu suit le curseur : quand la réunion avance, on revient au point en cours.
  useEffect(() => setSeen(null), [current?.id]);
  // Un point sans slides ferme la vue slides.
  const deck = poster?.slides ?? null;
  useEffect(() => {
    if (!deck) {
      setSlides(false);
      setViewer(false);
    }
  }, [deck]);
  const showSlides = () => {
    if (window.matchMedia?.("(min-width: 1024px)").matches ?? true) {
      setSlideTab("partage");
      setSlides(true);
    } else setViewer(true);
  };
  const more5 = () => {
    if (!current || extend.isPending) return;
    extend.mutate(
      { pointId: current.id, duration_minutes: (current.duration_minutes ?? 0) + 5 },
      { onSuccess: () => feedback.announce(`« ${current.title} » : 5 minutes de plus.`), onError: (e) => feedback.announce(refusal(e)) },
    );
  };

  // Sous la vue, la page ne défile plus.
  useEffect(() => {
    const before = document.documentElement.style.overflow;
    document.documentElement.style.overflow = "hidden";
    return () => {
      document.documentElement.style.overflow = before;
    };
  }, []);

  const finishPoint = () => {
    if (!current || finish.isPending) return;
    const title = current.kind === "pause" ? current.title || "La pause" : `« ${current.title} »`;
    finish.mutate(undefined, {
      onSuccess: () => {
        feedback.announce(`${title} ${current.kind === "pause" ? "est terminée" : "est traité"}.`);
      },
      onError: (e) => feedback.announce(refusal(e)),
    });
  };

  const passA = (p: AgendaPoint) => {
    if (pass.isPending) return;
    pass.mutate(p.id, {
      onSuccess: () => feedback.announce(`On passe à « ${p.title || "Pause"} ».`),
      onError: (e) => feedback.announce(refusal(e)),
    });
  };

  const move = (ids: number[]) => {
    setOrder(ids);
    reorder.mutate(ids, {
      onError: (e) => {
        setOrder(null);
        feedback.announce(refusal(e));
      },
    });
  };

  // Raccourcis : T traité, N une tâche, D une décision. Jamais en écrivant.
  const shortcuts = useRef({ finishPoint, organized, courant: current, written: m.can_write, slides });
  shortcuts.current = { finishPoint, organized, courant: current, written: m.can_write, slides };
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.metaKey || e.ctrlKey || e.altKey || e.defaultPrevented) return;
      const target = e.target as HTMLElement | null;
      if (target && (target.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(target.tagName))) return;
      if (document.querySelector("dialog[open]")) return;
      const k = e.key.toLowerCase();
      if (k === "t" && shortcuts.current.organized && shortcuts.current.courant) {
        e.preventDefault();
        shortcuts.current.finishPoint();
      } else if (k === "n") {
        e.preventDefault();
        if (shortcuts.current.slides) setSlideTab("taches");
        else setTab("decider");
        requestAnimationFrame(() => decide.current?.focusTask());
      } else if (k === "d" && shortcuts.current.written) {
        e.preventDefault();
        if (shortcuts.current.slides) setSlideTab("decisions");
        else setTab("decider");
        requestAnimationFrame(() => decision.current?.focus());
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  const end = meetingEnd(m);
  const present = new Set(m.attendees);
  const faces = [...new Set([...m.organizers, ...m.participants, ...m.attendees])];

  const center = (
    <Center
      m={m}
      point={poster}
      numero={poster ? (nums.get(poster.id) ?? null) : null}
      totalPoints={totalPoints}
      feedback={feedback}
      onProcessed={finishPoint}
      onPass={passA}
      inProgress={finish.isPending || pass.isPending}
      onTasks={() => setDrawer(true)}
      onShowSlides={showSlides}
    />
  );
  const agendaItems = (
    <Agenda
      m={m}
      agenda={agenda}
      nums={nums}
      vu={poster?.id ?? null}
      onSee={(p) => {
        setSeen(p.id === current?.id ? null : p.id);
        setTab("notes");
      }}
      onMove={move}
      feedback={feedback}
    />
  );
  const decideColumn = (
    <Decide
      ref={decide}
      m={m}
      me={me}
      feedback={feedback}
      onAddition={() => setBounce((n) => n + 1)}
      decisions={m.can_write ? <NewDecision ref={decision} m={m} feedback={feedback} onAddition={() => setDecisionBounce((n) => n + 1)} /> : undefined}
    />
  );
  const newDecision = () => {
    setTab("decider");
    setDrawer(false);
    requestAnimationFrame(() => decision.current?.focus());
  };

  return createPortal(
    <div
      className="fixed inset-0 z-[60] flex flex-col bg-canevas text-encre"
      data-testid="meeting-focus-view"
      role="region"
      aria-label={`Réunion en cours : ${m.title}`}
    >
      {/* La barre du haut */}
      <header className="flex h-14 flex-none items-center gap-3 bg-encre px-3 text-white sm:h-[68px] sm:gap-5 sm:px-6" data-testid="focus-topbar">
        <span role="img" aria-label="Réunion en cours" title="Réunion en cours" className="h-3 w-3 flex-none rounded-full bg-[#5fae64] shadow-[0_0_0_4px_rgba(95,174,100,0.25)]" />
        <div className="flex min-w-0 flex-1 items-baseline gap-3">
          <h1 className="m-0 truncate text-[17px] font-black sm:text-[21px]">{m.title}</h1>
          {m.starts_at && (
            <span className="hidden flex-none text-sm text-texte-sur-encre sm:inline" data-testid="focus-hours">
              {hour(m.starts_at)}
              {end && <> → {hour(end)}</>}
            </span>
          )}
        </div>
        {faces.length > 0 && (
          <ul className="m-0 hidden list-none items-center p-0 xl:flex" aria-label="Qui est là" data-testid="focus-faces">
            {faces.slice(0, 10).map((name, i) => (
              <li key={name} title={present.has(name) || present.size === 0 ? name : `${name} (pas encore là)`} className={i ? "-ml-[7px]" : ""}>
                <Face name={name} size={32} ring="var(--color-encre)" absent={present.size > 0 && !present.has(name)} />
              </li>
            ))}
            {faces.length > 10 && <li className="ml-2 text-sm text-texte-sur-encre">+{faces.length - 10}</li>}
          </ul>
        )}
        {totalPoints > 0 && (
          <div className="hidden flex-none items-center gap-3 md:flex" data-testid="focus-progress">
            <span className="whitespace-nowrap text-[15px] font-black">
              {current?.kind === "pause" ? "Pause" : `Point ${Math.min(totalPoints, current && nums.get(current.id) ? (nums.get(current.id) ?? 1) : processed + 1)} sur ${totalPoints}`}
            </span>
            <span className="block h-2 w-40 overflow-hidden rounded-full bg-white/16" aria-hidden="true">
              <span className="block h-full rounded-full bg-point-miel transition-[width] duration-500" style={{ width: `${Math.max(4, (processed / totalPoints) * 100)}%` }} />
            </span>
          </div>
        )}
        {organized && (
          <button type="button" onClick={() => setClosing(true)} className={`h-10 flex-none rounded-full border-[1.5px] border-white/55 px-4 text-sm font-bold text-white hover:bg-white/10 ${focus}`} data-testid="focus-end">
            Terminer
          </button>
        )}
        <button
          type="button"
          onClick={onLeave}
          aria-label="Quitter la vue réunion"
          title="Quitter la vue réunion"
          className={`grid h-10 w-10 flex-none place-items-center rounded-full bg-white/10 text-white hover:bg-white/20 ${focus}`}
          data-testid="focus-leave"
        >
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true">
            <path d="M9 4H5a1 1 0 0 0-1 1v4M15 4h4a1 1 0 0 1 1 1v4M9 20H5a1 1 0 0 1-1-1v-4M15 20h4a1 1 0 0 0 1-1v-4" />
          </svg>
        </button>
      </header>

      {/* Téléphone et tablette : trois onglets */}
      <div role="tablist" aria-label="Vue réunion" className="flex flex-none gap-1 border-b border-encre/9 bg-canevas px-3 pt-2 lg:hidden" data-testid="focus-tabs">
        {(
          [
            ["notes", "Notes"],
            ["decider", "Décider"],
            ["points", "Points"],
          ] as const
        ).map(([key, label]) => (
          <button
            key={key}
            type="button"
            role="tab"
            aria-selected={tab === key}
            onClick={() => setTab(key)}
            className={`-mb-px min-h-11 flex-1 border-b-[3px] px-2 text-[15px] font-bold ${tab === key ? "border-encre text-encre" : "border-transparent text-texte-discret"} ${focus}`}
          >
            {label}
          </button>
        ))}
      </div>

      {slides && poster && deck ? (
        <SlideView
          m={m}
          me={me}
          point={poster}
          deck={deck}
          feedback={feedback}
          onglet={slideTab}
          setTab={setSlideTab}
          onClose={() => setSlides(false)}
          onProcessed={finishPoint}
          onMore5={more5}
          taches={<Decide ref={decide} m={m} me={me} feedback={feedback} onAddition={() => setBounce((n) => n + 1)} />}
          decisions={
            <div className="flex flex-col gap-8 px-4 pt-2 pb-10">
              {m.can_write && <NewDecision ref={decision} m={m} feedback={feedback} onAddition={() => setDecisionBounce((n) => n + 1)} />}
              <DecisionList m={m} feedback={feedback} onNew={() => decision.current?.focus()} />
            </div>
          }
        />
      ) : (
      <div className="min-h-0 flex-1 lg:grid lg:grid-cols-[300px_minmax(0,1fr)_340px] xl:grid-cols-[312px_minmax(0,1fr)_352px]">
        <Panel visible={tab === "points"} className="border-encre/9 lg:border-r" label="Ordre du jour">
          {agendaItems}
        </Panel>
        <Panel visible={tab === "notes"} className="" label="Le point" main>
          {center}
        </Panel>
        <Panel visible={tab === "decider"} className="border-encre/9 bg-[#fbf8f2] lg:border-l" label="Décider">
          {decideColumn}
        </Panel>
      </div>
      )}

      <SideDrawer m={m} feedback={feedback} ouvert={drawer} onOpen={setDrawer} bounce={bounce + decisionBounce} mobileBar={tab !== "notes"} nbDecisions={m.decisions?.length ?? 0} decisions={<DecisionList m={m} feedback={feedback} onNew={newDecision} />} onNew={() => {
        setTab("decider");
        setDrawer(false);
        requestAnimationFrame(() => decide.current?.focusTask());
      }} />

      {viewer && poster && deck && (
        <MobileViewer
          deck={deck}
          titre={poster.title}
          onClose={() => setViewer(false)}
          onGo={(n) => {
            const target = Math.max(0, Math.min(deck.count - 1, n));
            if (target !== deck.current_index) moveSlide.mutate({ itemId: poster.id, index: target }, { onError: (e) => feedback.announce(refusal(e)) });
          }}
        />
      )}

      {closing && <Closing m={m} feedback={feedback} onClose={() => setClosing(false)} decisions={{ n: m.decisions?.length ?? 0, liste: <ClosingDecisions m={m} /> }} />}
    </div>,
    document.body,
  );
}

// Une colonne sur grand écran, un onglet sur petit : la même chose, montrée
// toujours (lg) ou seulement quand son onglet est choisi.
function Panel({ visible, className, label, main = false, children }: { visible: boolean; className: string; label: string; main?: boolean; children: ReactNode }) {
  return (
    <section data-principal={main || undefined} aria-label={label} className={`h-full min-h-0 min-w-0 overflow-y-auto overscroll-contain ${visible ? "block" : "hidden"} lg:block ${className}`}>
      {children}
    </section>
  );
}
