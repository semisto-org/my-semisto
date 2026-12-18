import { useEffect, useRef, useState, type DragEvent, type ReactNode } from "react";
import type { RenderTask } from "pdfjs-dist";
import { envoyerFichier, TAILLE_MAX } from "../../../api/envoiDirect";
import { useAttachSlides, useRemoveSlides, type AgendaPoint, type MeetingPage, type SlideDeck } from "../../../api/meetings";
import { focus } from "../../academy/CadreAcademy";
import { refusal, type Feedback } from "../Common";
import { compterPages, dessinerPage } from "./pdf";

// Les SLIDES d'un point (Michael, 2026-12-17) : un PDF ou des images joints au
// point, montrés en grand pendant la réunion. Ce fichier porte ce qui sert
// partout : le rendu d'une slide (canevas pour un PDF, image sinon), la carte
// du point (« Slides du point », « Afficher les slides », ou « Joindre des
// slides » quand il n'y en a pas) et la visionneuse plein écran du téléphone.

const IMAGES = ["image/png", "image/jpeg", "image/webp", "image/gif"];
const ACCEPTE = ["application/pdf", ...IMAGES].join(",");

export const nbSlides = (n: number) => `${n} slide${n > 1 ? "s" : ""}`;

// ── Le rendu d'une slide ─────────────────────────────────────────────────────
// La slide tient dans sa boîte sans se déformer, centrée. `fond` colore ce qui
// reste autour (noir en projection, encre dans la vue slides).
export function RenduSlide({ deck, index, className = "", ombre = true, label }: { deck: SlideDeck; index: number; className?: string; ombre?: boolean; label?: string }) {
  const boite = useRef<HTMLDivElement>(null);
  const [taille, setTaille] = useState<{ largeur: number; hauteur: number } | null>(null);
  useEffect(() => {
    const el = boite.current;
    if (!el) return;
    const mesurer = () => setTaille({ largeur: el.clientWidth, hauteur: el.clientHeight });
    mesurer();
    if (typeof ResizeObserver === "undefined") return;
    const obs = new ResizeObserver(mesurer);
    obs.observe(el);
    return () => obs.disconnect();
  }, []);
  const n = Math.max(0, Math.min(deck.count - 1, index));
  const nom = label ?? `Slide ${n + 1} sur ${deck.count}`;
  return (
    <div className={`relative min-h-0 min-w-0 ${className}`} data-testid="slide-render" data-index={n}>
      <div ref={boite} className="grid h-full w-full place-items-center overflow-hidden">
      {deck.kind === "pdf" ? (
        taille && taille.largeur > 0 && taille.hauteur > 0 ? <PagePdf url={deck.files[0]?.url ?? ""} index={n} taille={taille} ombre={ombre} label={nom} /> : null
      ) : (
        <img src={deck.files[n]?.url} alt={nom} draggable={false} className={`max-h-full max-w-full rounded-[6px] object-contain ${ombre ? "shadow-[0_12px_40px_rgba(0,0,0,0.35)]" : ""}`} />
      )}
      </div>
    </div>
  );
}

function PagePdf({ url, index, taille, ombre, label }: { url: string; index: number; taille: { largeur: number; hauteur: number }; ombre: boolean; label: string }) {
  const canevas = useRef<HTMLCanvasElement>(null);
  const tache = useRef<{ tache?: RenderTask | null }>({});
  const [pret, setPret] = useState(false);
  const [rate, setRate] = useState(false);
  useEffect(() => {
    const c = canevas.current;
    if (!c || !url) return;
    let vivant = true;
    dessinerPage(url, index, c, taille, tache.current)
      .then(() => vivant && (setPret(true), setRate(false)))
      .catch((e: unknown) => {
        if (vivant && (e as { name?: string })?.name !== "RenderingCancelledException") setRate(true);
      });
    return () => {
      vivant = false;
    };
  }, [url, index, taille]);
  if (rate) return <p className="m-0 px-4 text-center text-sm text-texte-discret">Cette slide ne s'affiche pas. Le fichier est peut-être abîmé.</p>;
  return <canvas ref={canevas} role="img" aria-label={label} className={`rounded-[6px] bg-white transition-opacity duration-200 ${pret ? "opacity-100" : "opacity-0"} ${ombre ? "shadow-[0_12px_40px_rgba(0,0,0,0.35)]" : ""}`} />;
}

// ── Joindre des slides ───────────────────────────────────────────────────────
// Un PDF, ou des images (dans l'ordre de leurs noms : « 01.png », « 02.png »…).
function useJoindre(m: MeetingPage, point: AgendaPoint, feedback: Feedback) {
  const attacher = useAttachSlides(m.id);
  const [progres, setProgres] = useState<number | null>(null);
  const joindre = async (liste: FileList | File[]) => {
    const fichiers = [...liste];
    if (!fichiers.length || progres !== null) return;
    const pdfs = fichiers.filter((f) => f.type === "application/pdf");
    const images = fichiers.filter((f) => IMAGES.includes(f.type)).sort((a, b) => a.name.localeCompare(b.name, "fr", { numeric: true }));
    if (pdfs.length > 1 || (pdfs.length === 1 && fichiers.length > 1)) return feedback.announce("Un seul PDF à la fois, ou des images.");
    if (!pdfs.length && images.length !== fichiers.length) return feedback.announce("Les slides sont un PDF ou des images (PNG, JPEG, WebP).");
    if (fichiers.some((f) => f.size > TAILLE_MAX)) return feedback.announce("Ce fichier dépasse 100 Mo.");
    const envoi = pdfs.length ? pdfs : images;
    setProgres(0);
    try {
      const pages = pdfs.length ? await compterPages(pdfs[0] as File) : images.length;
      const total = envoi.reduce((s, f) => s + f.size, 0) || 1;
      let fait = 0;
      const ids: string[] = [];
      for (const f of envoi) {
        ids.push(await envoyerFichier(f, { hubId: null, progres: (x) => setProgres((fait + x * f.size) / total) }));
        fait += f.size;
      }
      await attacher.mutateAsync({ itemId: point.id, signedIds: ids, pageCount: pages });
      feedback.announce(`Slides jointes à « ${point.title} » : ${nbSlides(pages)}.`);
    } catch (e) {
      feedback.announce(refusal(e));
    } finally {
      setProgres(null);
    }
  };
  return { joindre, progres };
}

const IconeEcran = ({ taille = 16 }: { taille?: number }) => (
  <svg width={taille} height={taille} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <rect x="3" y="4" width="18" height="12" rx="2" />
    <path d="M12 16v4M8 20h8" />
  </svg>
);
export { IconeEcran };

// La carte du point, au centre de la vue réunion.
export function CarteSlides({ m, point, feedback, onAfficher }: { m: MeetingPage; point: AgendaPoint; feedback: Feedback; onAfficher: () => void }) {
  const { joindre, progres } = useJoindre(m, point, feedback);
  const retirer = useRemoveSlides(m.id);
  const champ = useRef<HTMLInputElement>(null);
  const [survol, setSurvol] = useState(false);
  const [confirmer, setConfirmer] = useState(false);
  const deck = point.slides ?? null;
  const ecrit = m.can_write;
  useEffect(() => setConfirmer(false), [point.id]);
  if (point.kind !== "point" || (!deck && !ecrit)) return null;

  const depot = {
    onDragOver: (e: DragEvent) => {
      if (!ecrit) return;
      e.preventDefault();
      setSurvol(true);
    },
    onDragLeave: () => setSurvol(false),
    onDrop: (e: DragEvent) => {
      if (!ecrit) return;
      e.preventDefault();
      setSurvol(false);
      void joindre(e.dataTransfer.files);
    },
  };
  const entree = (
    <input
      ref={champ}
      type="file"
      accept={ACCEPTE}
      multiple
      className="sr-only"
      tabIndex={-1}
      aria-hidden="true"
      onChange={(e) => {
        if (e.target.files) void joindre(e.target.files);
        e.target.value = "";
      }}
      data-testid="slides-input"
    />
  );
  const envoi = progres !== null && <span className="text-[13px] font-bold text-prune">Envoi des slides… {Math.round(progres * 100)} %</span>;

  if (!deck) {
    return (
      <div {...depot}>
        {entree}
        <button
          type="button"
          onClick={() => champ.current?.click()}
          aria-disabled={progres !== null || undefined}
          className={`flex w-full items-center gap-3 rounded-2xl border-[1.5px] border-dashed px-4 py-3.5 text-left ${survol ? "border-prune bg-tuile-lavande/60" : "border-encre/22 hover:border-prune hover:bg-white/60"} ${focus}`}
          data-testid="slides-add"
        >
          <span className="grid h-9 w-9 flex-none place-items-center rounded-full bg-tuile-lavande text-encre">
            <IconeEcran taille={17} />
          </span>
          <span className="flex min-w-0 flex-col gap-0.5">
            <b className="text-[15px] text-encre">Joindre des slides</b>
            {envoi || <span className="text-[13px] text-texte-discret">Glisse un PDF ou des images ici, ou clique pour choisir</span>}
          </span>
        </button>
      </div>
    );
  }

  const meta = [deck.label, nbSlides(deck.count), deck.uploaded_by ? `ajoutées par ${deck.uploaded_by.split(" ")[0]}` : null].filter(Boolean).join(" · ");
  return (
    <div
      {...depot}
      className={`flex items-center gap-3.5 rounded-2xl bg-white py-2.5 pr-3 pl-2.5 shadow-carte-douce ${survol ? "ring-2 ring-prune" : ""}`}
      data-testid="slides-card"
    >
      {entree}
      <span className="hidden aspect-video w-24 flex-none overflow-hidden rounded-lg border border-encre/10 bg-fond-vide sm:block" aria-hidden="true">
        <RenduSlide deck={deck} index={0} ombre={false} className="h-full w-full" />
      </span>
      <span className="flex min-w-0 flex-1 flex-col gap-0.5">
        <span className="text-[15px] font-black text-encre">Slides du point</span>
        {confirmer ? (
          <span className="flex flex-wrap items-center gap-1.5">
            <span className="text-[13px] text-encre">Retirer ces slides ?</span>
            <button
              type="button"
              autoFocus
              onClick={() =>
                retirer.mutate(point.id, {
                  onSuccess: () => feedback.announce("Slides retirées."),
                  onError: (e) => feedback.announce(refusal(e)),
                  onSettled: () => setConfirmer(false),
                })
              }
              className={`h-7 rounded-full bg-alerte px-3 text-[13px] font-bold text-white ${focus}`}
            >
              Retirer
            </button>
            <button type="button" onClick={() => setConfirmer(false)} className={`h-7 rounded-full px-2.5 text-[13px] font-bold text-encre-douce hover:bg-encre/[0.06] ${focus}`}>
              Garder
            </button>
          </span>
        ) : (
          envoi || (
            <span className="truncate text-[13px] text-texte-discret" title={meta}>
              {meta}
            </span>
          )
        )}
      </span>
      {ecrit && !confirmer && (
        <span className="flex flex-none items-center gap-1">
          <button
            type="button"
            onClick={() => champ.current?.click()}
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
            onClick={() => setConfirmer(true)}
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
        onClick={onAfficher}
        className={`inline-flex h-[42px] flex-none items-center gap-2 rounded-full bg-encre px-4 text-sm font-black text-white hover:bg-encre-douce sm:px-[18px] ${focus}`}
        data-testid="slides-open"
      >
        <IconeEcran />
        <span className="hidden sm:inline">Afficher les slides</span>
        <span className="sm:hidden">Voir</span>
      </button>
    </div>
  );
}

// ── Le téléphone : la visionneuse plein écran ────────────────────────────────
// Glisser à gauche ou à droite, ou les deux boutons. La slide reste partagée :
// avancer ici fait avancer la réunion.
export function VisionneuseMobile({ deck, titre, onAller, onFermer }: { deck: SlideDeck; titre: string; onAller: (i: number) => void; onFermer: () => void }) {
  const i = deck.current_index;
  const depart = useRef<number | null>(null);
  useEffect(() => {
    const touche = (e: KeyboardEvent) => {
      if (e.key === "Escape") onFermer();
      else if (e.key === "ArrowRight") onAller(i + 1);
      else if (e.key === "ArrowLeft") onAller(i - 1);
    };
    window.addEventListener("keydown", touche);
    return () => window.removeEventListener("keydown", touche);
  }, [i, onAller, onFermer]);
  return (
    <div role="dialog" aria-modal="true" aria-label={`Slides : ${titre}`} className="fixed inset-0 z-[80] flex flex-col bg-[#1e1c2b] text-white" data-testid="slides-mobile">
      <div className="flex flex-none items-center gap-3 px-3 pt-[max(10px,env(safe-area-inset-top))] pb-2">
        <button type="button" onClick={onFermer} aria-label="Fermer les slides" className={`grid h-11 w-11 flex-none place-items-center rounded-full bg-white/10 ${focus}`}>
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" aria-hidden="true">
            <path d="M6 6l12 12M18 6 6 18" />
          </svg>
        </button>
        <span className="min-w-0 flex-1 truncate text-[15px] font-bold">{titre}</span>
        {deck.projector && <span className="flex-none text-xs text-[#cfcbe0]">{deck.projector.split(" ")[0]} projette</span>}
      </div>
      <div
        className="flex min-h-0 flex-1 touch-pan-y px-2"
        onPointerDown={(e) => (depart.current = e.clientX)}
        onPointerUp={(e) => {
          if (depart.current === null) return;
          const dx = e.clientX - depart.current;
          depart.current = null;
          if (Math.abs(dx) > 50) onAller(dx < 0 ? i + 1 : i - 1);
        }}
      >
        <RenduSlide deck={deck} index={i} className="h-full w-full" />
      </div>
      <div className="flex flex-none items-center justify-center gap-5 px-4 pt-3 pb-[max(16px,env(safe-area-inset-bottom))]">
        <BoutonSlide sens="avant" onClick={() => onAller(i - 1)} disabled={i <= 0} />
        <span aria-live="polite" className="min-w-16 text-center text-base font-black tabular-nums">
          {i + 1} / {deck.count}
        </span>
        <BoutonSlide sens="apres" onClick={() => onAller(i + 1)} disabled={i >= deck.count - 1} />
      </div>
    </div>
  );
}

export function BoutonSlide({ sens, onClick, disabled, grand = true }: { sens: "avant" | "apres"; onClick: () => void; disabled?: boolean; grand?: boolean }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-disabled={disabled || undefined}
      aria-label={sens === "avant" ? "Slide précédente" : "Slide suivante"}
      className={`grid ${grand ? "h-12 w-12" : "h-10 w-10"} place-items-center rounded-full aria-disabled:opacity-35 ${sens === "apres" ? "bg-point-miel text-encre" : "bg-white/12 text-white hover:bg-white/20"} ${focus}`}
      data-testid={sens === "avant" ? "slide-prev" : "slide-next"}
    >
      <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" aria-hidden="true">
        <path d={sens === "avant" ? "M15 6l-6 6 6 6" : "M9 6l6 6-6 6"} />
      </svg>
    </button>
  );
}

export function Touche({ children }: { children: ReactNode }) {
  return <kbd className="inline-grid h-[22px] min-w-[22px] place-items-center rounded-[6px] border border-white/20 bg-white/8 px-1.5 font-sans text-[11px] font-bold text-[#e6e3f3]">{children}</kbd>;
}
