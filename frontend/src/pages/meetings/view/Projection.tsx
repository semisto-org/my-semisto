import { useEffect, useRef, useState } from "react";
import { useParams, useSearchParams } from "react-router";
import { useMe } from "../../../api/me";
import { useMeeting, useMeetingLive, useMoveSlide, useProjectSlides } from "../../../api/meetings";
import { SlideRender } from "./Slides";

// L'ÉCRAN PROJETÉ (Michael, 2026-12-17) : une fenêtre à part, posée sur le
// projecteur, qui ne montre que la slide, en grand, sur fond noir. Elle suit la
// slide PARTAGÉE de la réunion : quiconque avance depuis son ordinateur la fait
// avancer ici. Double-clic : plein écran. Fermer la fenêtre arrête la projection.
export function MeetingProjection() {
  const { id } = useParams();
  const [params] = useSearchParams();
  const page = useMeeting(id);
  const m = page.data;
  useMeetingLive(m?.id);
  const me = useMe().data;
  const wanted = Number(params.get("item")) || null;
  const point = m?.agenda.find((p) => p.id === wanted && p.slides) ?? m?.agenda.find((p) => p.state === "current" && p.slides) ?? null;
  const deck = point?.slides ?? null;
  const move = useMoveSlide(m?.id ?? 0, me ? { id: me.id, name: me.first_name?.trim() || me.name } : null);
  const projection = useProjectSlides(m?.id ?? 0);
  const [help, setHelp] = useState(true);
  const state = useRef({ deck, point, me, move, projection });
  state.current = { deck, point, me, move, projection };

  useEffect(() => {
    document.title = m ? `Projection · ${m.title}` : "Projection";
  }, [m]);
  useEffect(() => {
    const t = window.setTimeout(() => setHelp(false), 4000);
    return () => window.clearTimeout(t);
  }, []);

  // Les flèches avancent ici aussi (une télécommande de présentation envoie ces touches).
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const { deck: d, point: p, move: b } = state.current;
      if (!d || !p) return;
      const not = e.key === "ArrowRight" || e.key === "PageDown" || e.key === " " ? 1 : e.key === "ArrowLeft" || e.key === "PageUp" ? -1 : 0;
      if (!not) return;
      e.preventDefault();
      const n = Math.max(0, Math.min(d.count - 1, d.current_index + not));
      if (n !== d.current_index) b.mutate({ itemId: p.id, index: n });
    };
    const onDeparture = () => {
      const { deck: d, point: p, me: me, projection: pr } = state.current;
      if (d && p && me && d.projector_id === me.id) pr.mutate({ itemId: p.id, on: false });
    };
    window.addEventListener("keydown", onKey);
    window.addEventListener("pagehide", onDeparture);
    return () => {
      window.removeEventListener("keydown", onKey);
      window.removeEventListener("pagehide", onDeparture);
    };
  }, []);

  const fullScreen = () => {
    if (document.fullscreenElement) void document.exitFullscreen();
    else void document.documentElement.requestFullscreen?.().catch(() => undefined);
  };

  return (
    <main className="fixed inset-0 flex select-none flex-col bg-black text-white" onDoubleClick={fullScreen} data-testid="projection">
      {deck ? (
        <>
          <SlideRender deck={deck} index={deck.current_index} shadow={false} className="flex-1" />
          <p className="pointer-events-none absolute right-4 bottom-3 m-0 text-sm font-bold tabular-nums text-white/45" aria-live="polite">
            {deck.current_index + 1} / {deck.count}
          </p>
        </>
      ) : (
        <p className="m-auto px-6 text-center text-lg text-white/60">{page.isLoading ? "" : "Pas de slides à projeter pour l'instant."}</p>
      )}
      {help && (
        <p className="pointer-events-none absolute top-4 left-1/2 m-0 -translate-x-1/2 rounded-full bg-white/12 px-4 py-2 text-sm text-white/85">Double-clique pour le plein écran</p>
      )}
    </main>
  );
}
