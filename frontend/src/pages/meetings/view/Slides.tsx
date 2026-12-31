import { useEffect, useRef, useState, type DragEvent, type ReactNode } from "react";
import type { RenderTask } from "pdfjs-dist";
import { sendFile, MAX_SIZE } from "../../../api/directUpload";
import { useAttachSlides, useRemoveSlides, type AgendaPoint, type MeetingPage, type SlideDeck } from "../../../api/meetings";
import { focus } from "../../academy/AcademyLayout";
import { refusal, type Feedback } from "../Common";
import { countPages, drawPage } from "./pdf";

// Les SLIDES d'un point (Michael, 2026-12-17) : un PDF ou des images joints au
// point, montrés en grand pendant la réunion. Ce fichier porte ce qui sert
// partout : le rendu d'une slide (canevas pour un PDF, image sinon), la carte
// du point (« Slides du point », « Afficher les slides », ou « Joindre des
// slides » quand il n'y en a pas) et la visionneuse plein écran du téléphone.

const IMAGES = ["image/png", "image/jpeg", "image/webp", "image/gif"];
const ACCEPTED = ["application/pdf", ...IMAGES].join(",");

export const nbSlides = (n: number) => `${n} slide${n > 1 ? "s" : ""}`;

// ── Le rendu d'une slide ─────────────────────────────────────────────────────
// La slide tient dans sa boîte sans se déformer, centrée. `fond` colore ce qui
// reste autour (noir en projection, encre dans la vue slides).
export function SlideRender({ deck, index, className = "", shadow = true, label }: { deck: SlideDeck; index: number; className?: string; shadow?: boolean; label?: string }) {
  const box = useRef<HTMLDivElement>(null);
  const [size, setSize] = useState<{ largeur: number; hauteur: number } | null>(null);
  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const measure = () => setSize({ largeur: el.clientWidth, hauteur: el.clientHeight });
    measure();
    if (typeof ResizeObserver === "undefined") return;
    const obs = new ResizeObserver(measure);
    obs.observe(el);
    return () => obs.disconnect();
  }, []);
  const n = Math.max(0, Math.min(deck.count - 1, index));
  const name = label ?? `Slide ${n + 1} sur ${deck.count}`;
  return (
    <div className={`relative min-h-0 min-w-0 ${className}`} data-testid="slide-render" data-index={n}>
      <div ref={box} className="grid h-full w-full place-items-center overflow-hidden">
      {deck.kind === "pdf" ? (
        size && size.largeur > 0 && size.hauteur > 0 ? <PagePdf url={deck.files[0]?.url ?? ""} index={n} taille={size} shadow={shadow} label={name} /> : null
      ) : (
        <img src={deck.files[n]?.url} alt={name} draggable={false} className={`max-h-full max-w-full rounded-[6px] object-contain ${shadow ? "shadow-[0_12px_40px_rgba(0,0,0,0.35)]" : ""}`} />
      )}
      </div>
    </div>
  );
}

function PagePdf({ url, index, taille: size, shadow, label }: { url: string; index: number; taille: { largeur: number; hauteur: number }; shadow: boolean; label: string }) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const task = useRef<{ tache?: RenderTask | null }>({});
  const [ready, setReady] = useState(false);
  const [rate, setRate] = useState(false);
  useEffect(() => {
    const c = canvas.current;
    if (!c || !url) return;
    let live = true;
    drawPage(url, index, c, size, task.current)
      .then(() => live && (setReady(true), setRate(false)))
      .catch((e: unknown) => {
        if (live && (e as { name?: string })?.name !== "RenderingCancelledException") setRate(true);
      });
    return () => {
      live = false;
    };
  }, [url, index, size]);
  if (rate) return <p className="m-0 px-4 text-center text-sm text-texte-discret">Cette slide ne s'affiche pas. Le fichier est peut-être abîmé.</p>;
  return <canvas ref={canvas} role="img" aria-label={label} className={`rounded-[6px] bg-white transition-opacity duration-200 ${ready ? "opacity-100" : "opacity-0"} ${shadow ? "shadow-[0_12px_40px_rgba(0,0,0,0.35)]" : ""}`} />;
}

// ── Joindre des slides ───────────────────────────────────────────────────────
// Un PDF, ou des images (dans l'ordre de leurs noms : « 01.png », « 02.png »…).
function useAttach(m: MeetingPage, point: AgendaPoint, feedback: Feedback) {
  const attacher = useAttachSlides(m.id);
  const [progress, setProgress] = useState<number | null>(null);
  const attach = async (list: FileList | File[]) => {
    const files = [...list];
    if (!files.length || progress !== null) return;
    const pdfs = files.filter((f) => f.type === "application/pdf");
    const images = files.filter((f) => IMAGES.includes(f.type)).sort((a, b) => a.name.localeCompare(b.name, "fr", { numeric: true }));
    if (pdfs.length > 1 || (pdfs.length === 1 && files.length > 1)) return feedback.announce("Un seul PDF à la fois, ou des images.");
    if (!pdfs.length && images.length !== files.length) return feedback.announce("Les slides sont un PDF ou des images (PNG, JPEG, WebP).");
    if (files.some((f) => f.size > MAX_SIZE)) return feedback.announce("Ce fichier dépasse 100 Mo.");
    const sending = pdfs.length ? pdfs : images;
    setProgress(0);
    try {
      const pages = pdfs.length ? await countPages(pdfs[0] as File) : images.length;
      const total = sending.reduce((s, f) => s + f.size, 0) || 1;
      let done = 0;
      const ids: string[] = [];
      for (const f of sending) {
        ids.push(await sendFile(f, { hubId: null, progres: (x) => setProgress((done + x * f.size) / total) }));
        done += f.size;
      }
      await attacher.mutateAsync({ itemId: point.id, signedIds: ids, pageCount: pages });
      feedback.announce(`Slides jointes à « ${point.title} » : ${nbSlides(pages)}.`);
    } catch (e) {
      feedback.announce(refusal(e));
    } finally {
      setProgress(null);
    }
  };
  return { attach, progres: progress };
}

const ScreenIcon = ({ taille: size = 16 }: { taille?: number }) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <rect x="3" y="4" width="18" height="12" rx="2" />
    <path d="M12 16v4M8 20h8" />
  </svg>
);
export { ScreenIcon };

// La carte du point, au centre de la vue réunion.
export function SlideCard({ m, point, feedback, onShow }: { m: MeetingPage; point: AgendaPoint; feedback: Feedback; onShow: () => void }) {
  const { attach, progres: progress } = useAttach(m, point, feedback);
  const remove = useRemoveSlides(m.id);
  const field = useRef<HTMLInputElement>(null);
  const [hover, setHover] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const deck = point.slides ?? null;
  const written = m.can_write;
  useEffect(() => setConfirm(false), [point.id]);
  if (point.kind !== "point" || (!deck && !written)) return null;

  const upload = {
    onDragOver: (e: DragEvent) => {
      if (!written) return;
      e.preventDefault();
      setHover(true);
    },
    onDragLeave: () => setHover(false),
    onDrop: (e: DragEvent) => {
      if (!written) return;
      e.preventDefault();
      setHover(false);
      void attach(e.dataTransfer.files);
    },
  };
  const entry = (
    <input
      ref={field}
      type="file"
      accept={ACCEPTED}
      multiple
      className="sr-only"
      tabIndex={-1}
      aria-hidden="true"
      onChange={(e) => {
        if (e.target.files) void attach(e.target.files);
        e.target.value = "";
      }}
      data-testid="slides-input"
    />
  );
  const sending = progress !== null && <span className="text-[13px] font-bold text-prune">Envoi des slides… {Math.round(progress * 100)} %</span>;

  if (!deck) {
    return (
      <div {...upload}>
        {entry}
        <button
          type="button"
          onClick={() => field.current?.click()}
          aria-disabled={progress !== null || undefined}
          className={`flex w-full items-center gap-3 rounded-2xl border-[1.5px] border-dashed px-4 py-3.5 text-left ${hover ? "border-prune bg-tuile-lavande/60" : "border-encre/22 hover:border-prune hover:bg-white/60"} ${focus}`}
          data-testid="slides-add"
        >
          <span className="grid h-9 w-9 flex-none place-items-center rounded-full bg-tuile-lavande text-encre">
            <ScreenIcon taille={17} />
          </span>
          <span className="flex min-w-0 flex-col gap-0.5">
            <b className="text-[15px] text-encre">Joindre des slides</b>
            {sending || <span className="text-[13px] text-texte-discret">Glisse un PDF ou des images ici, ou clique pour choisir</span>}
          </span>
        </button>
      </div>
    );
  }

  const meta = [deck.label, nbSlides(deck.count), deck.uploaded_by ? `ajoutées par ${deck.uploaded_by.split(" ")[0]}` : null].filter(Boolean).join(" · ");
  return (
    <div
      {...upload}
      className={`flex items-center gap-3.5 rounded-2xl bg-white py-2.5 pr-3 pl-2.5 shadow-carte-douce ${hover ? "ring-2 ring-prune" : ""}`}
      data-testid="slides-card"
    >
      {entry}
      <span className="hidden aspect-video w-24 flex-none overflow-hidden rounded-lg border border-encre/10 bg-fond-vide sm:block" aria-hidden="true">
        <SlideRender deck={deck} index={0} shadow={false} className="h-full w-full" />
      </span>
      <span className="flex min-w-0 flex-1 flex-col gap-0.5">
        <span className="text-[15px] font-black text-encre">Slides du point</span>
        {confirm ? (
          <span className="flex flex-wrap items-center gap-1.5">
            <span className="text-[13px] text-encre">Retirer ces slides ?</span>
            <button
              type="button"
              autoFocus
              onClick={() =>
                remove.mutate(point.id, {
                  onSuccess: () => feedback.announce("Slides retirées."),
                  onError: (e) => feedback.announce(refusal(e)),
                  onSettled: () => setConfirm(false),
                })
              }
              className={`h-7 rounded-full bg-alerte px-3 text-[13px] font-bold text-white ${focus}`}
            >
              Retirer
            </button>
            <button type="button" onClick={() => setConfirm(false)} className={`h-7 rounded-full px-2.5 text-[13px] font-bold text-encre-douce hover:bg-encre/[0.06] ${focus}`}>
              Garder
            </button>
          </span>
        ) : (
          sending || (
            <span className="truncate text-[13px] text-texte-discret" title={meta}>
              {meta}
            </span>
          )
        )}
      </span>
      {written && !confirm && (
        <span className="flex flex-none items-center gap-1">
          <button
            type="button"
            onClick={() => field.current?.click()}
            aria-label="Remplacer les slides"
            title="Remplacer"
            className={`grid h-9 w-9 place-items-center rounded-full bg-tuile-lavande text-encre hover:bg-tuile-lavande/70 ${focus}`}
            data-testid="slides-replace"
          >
            <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <path d="M12 16V4M7 9l5-5 5 5M4 20h16" />
            </svg>
          </button>
          <button
            type="button"
            onClick={() => setConfirm(true)}
            aria-label="Retirer les slides"
            title="Retirer"
            className={`grid h-9 w-9 place-items-center rounded-full text-texte-discret hover:bg-tuile-rose hover:text-ton-erreur ${focus}`}
            data-testid="slides-remove"
          >
            <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <path d="M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3" />
            </svg>
          </button>
        </span>
      )}
      <button
        type="button"
        onClick={onShow}
        className={`inline-flex h-[42px] flex-none items-center gap-2 rounded-full bg-encre px-4 text-sm font-black text-white hover:bg-encre-douce sm:px-[18px] ${focus}`}
        data-testid="slides-open"
      >
        <ScreenIcon />
        <span className="hidden sm:inline">Afficher les slides</span>
        <span className="sm:hidden">Voir</span>
      </button>
    </div>
  );
}

// ── Le téléphone : la visionneuse plein écran ────────────────────────────────
// Glisser à gauche ou à droite, ou les deux boutons. La slide reste partagée :
// avancer ici fait avancer la réunion.
export function MobileViewer({ deck, titre: title, onGo, onClose }: { deck: SlideDeck; titre: string; onGo: (i: number) => void; onClose: () => void }) {
  const i = deck.current_index;
  const departure = useRef<number | null>(null);
  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      if (e.key === "Escape") onClose();
      else if (e.key === "ArrowRight") onGo(i + 1);
      else if (e.key === "ArrowLeft") onGo(i - 1);
    };
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, [i, onGo, onClose]);
  return (
    <div role="dialog" aria-modal="true" aria-label={`Slides : ${title}`} className="fixed inset-0 z-[80] flex flex-col bg-[#1e1c2b] text-white" data-testid="slides-mobile">
      <div className="flex flex-none items-center gap-3 px-3 pt-[max(10px,env(safe-area-inset-top))] pb-2">
        <button type="button" onClick={onClose} aria-label="Fermer les slides" className={`grid h-11 w-11 flex-none place-items-center rounded-full bg-white/10 ${focus}`}>
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" aria-hidden="true">
            <path d="M6 6l12 12M18 6 6 18" />
          </svg>
        </button>
        <span className="min-w-0 flex-1 truncate text-[15px] font-bold">{title}</span>
        {deck.projector && <span className="flex-none text-xs text-[#cfcbe0]">{deck.projector.split(" ")[0]} projette</span>}
      </div>
      <div
        className="flex min-h-0 flex-1 touch-pan-y px-2"
        onPointerDown={(e) => (departure.current = e.clientX)}
        onPointerUp={(e) => {
          if (departure.current === null) return;
          const dx = e.clientX - departure.current;
          departure.current = null;
          if (Math.abs(dx) > 50) onGo(dx < 0 ? i + 1 : i - 1);
        }}
      >
        <SlideRender deck={deck} index={i} className="h-full w-full" />
      </div>
      <div className="flex flex-none items-center justify-center gap-5 px-4 pt-3 pb-[max(16px,env(safe-area-inset-bottom))]">
        <SlideButton direction="avant" onClick={() => onGo(i - 1)} disabled={i <= 0} />
        <span aria-live="polite" className="min-w-16 text-center text-base font-black tabular-nums">
          {i + 1} / {deck.count}
        </span>
        <SlideButton direction="apres" onClick={() => onGo(i + 1)} disabled={i >= deck.count - 1} />
      </div>
    </div>
  );
}

export function SlideButton({ direction: direction, onClick, disabled, large = true }: { direction: "avant" | "apres"; onClick: () => void; disabled?: boolean; large?: boolean }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-disabled={disabled || undefined}
      aria-label={direction === "avant" ? "Slide précédente" : "Slide suivante"}
      className={`grid ${large ? "h-12 w-12" : "h-10 w-10"} place-items-center rounded-full aria-disabled:opacity-35 ${direction === "apres" ? "bg-point-miel text-encre" : "bg-white/12 text-white hover:bg-white/20"} ${focus}`}
      data-testid={direction === "avant" ? "slide-prev" : "slide-next"}
    >
      <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" aria-hidden="true">
        <path d={direction === "avant" ? "M15 6l-6 6 6 6" : "M9 6l6 6-6 6"} />
      </svg>
    </button>
  );
}

export function Key({ children }: { children: ReactNode }) {
  return <kbd className="inline-grid h-[22px] min-w-[22px] place-items-center rounded-[6px] border border-white/20 bg-white/8 px-1.5 font-sans text-[11px] font-bold text-[#e6e3f3]">{children}</kbd>;
}
