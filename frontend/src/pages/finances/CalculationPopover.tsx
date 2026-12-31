import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import type { Calculation, LineCalculation } from "../../api/finances";
import { AppLink, focus } from "../academy/AcademyLayout";

// « D'où vient ce chiffre ? » (v1 `financio/_calculation`) : un montant qu'on survole
// pour voir son calcul en bref, et qu'on active (clic, Entrée, Espace) pour le
// voir en entier sans quitter la page. Le montant est un bouton qui garde son
// chiffre comme nom, puis dit ce qu'il ouvre. Le panneau prend le focus ;
// Échap ou « Fermer » le rend au montant ; toucher à côté ou sortir au clavier
// le referme. Panneau et bulle se posent en `fixed` sous le montant (au-dessus
// s'il manque la place), toujours dans l'écran : ils ne font jamais défiler la
// page de côté. La bulle du survol redit les premières lignes du panneau :
// cachée aux lecteurs d'écran.

const MARGIN = 8;

// Où poser un élément flottant de largeur `largeur` sous (ou sur) le montant.
function placeEvent(anchor: DOMRect, width: number, height: number, align: "left" | "right") {
  const l = Math.min(width, window.innerWidth - 2 * MARGIN);
  const wanted = align === "right" ? anchor.right - l : anchor.left;
  const left = Math.max(MARGIN, Math.min(wanted, window.innerWidth - MARGIN - l));
  const below = window.innerHeight - anchor.bottom - MARGIN;
  const above = anchor.top - MARGIN;
  const onTop = height > below && above > below;
  const place = Math.max(160, (onTop ? above : below) - 8);
  return onTop
    ? { left, width: l, bottom: window.innerHeight - anchor.top + 8, maxHeight: place }
    : { left, width: l, top: anchor.bottom + 8, maxHeight: place };
}

export function PopoverCalculation({
  calculation: calculation,
  value,
  align = "right",
  quiet = false,
  className = "",
  testId,
}: {
  calculation: Calculation | null;
  value: string;
  align?: "left" | "right";
  // A big figure: the dotted line only shows on hover and focus.
  quiet?: boolean;
  className?: string;
  testId?: string;
}) {
  const [open, setOpen] = useState(false);
  const [hover, setHover] = useState(false);
  const [placed, setPlaced] = useState<React.CSSProperties | null>(null);
  const [bubblePosition, setBubble] = useState<React.CSSProperties | null>(null);
  const bubble = useRef<HTMLSpanElement>(null);
  const wrapper = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const id = useId();

  const close = (giveBack: boolean) => {
    setOpen(false);
    if (giveBack) button.current?.focus();
  };

  // Le panneau suit le montant quand la page défile ou change de taille.
  useLayoutEffect(() => {
    if (!open) return;
    const set = () => {
      if (!button.current || !panel.current) return;
      setPlaced(placeEvent(button.current.getBoundingClientRect(), 416, panel.current.scrollHeight, align));
    };
    set();
    window.addEventListener("resize", set);
    window.addEventListener("scroll", set, true);
    return () => {
      window.removeEventListener("resize", set);
      window.removeEventListener("scroll", set, true);
    };
  }, [open, align]);

  useLayoutEffect(() => {
    if (!hover || !button.current || !bubble.current) return;
    setBubble(placeEvent(button.current.getBoundingClientRect(), 288, bubble.current.scrollHeight, align));
  }, [hover, align]);

  // Le focus entre dans le panneau une fois posé (caché, il ne le prendrait pas).
  const between = useRef(false);
  useEffect(() => {
    if (!open) between.current = false;
    else if (placed && !between.current) {
      between.current = true;
      panel.current?.focus();
    }
  }, [open, placed]);

  useEffect(() => {
    if (!open) return;
    const key = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      e.preventDefault();
      close(true);
    };
    const outside = (e: PointerEvent) => {
      if (!wrapper.current?.contains(e.target as Node)) close(false);
    };
    const focusin = (e: FocusEvent) => {
      if (!wrapper.current?.contains(e.target as Node)) setOpen(false);
    };
    document.addEventListener("keydown", key);
    document.addEventListener("pointerdown", outside);
    document.addEventListener("focusin", focusin);
    return () => {
      document.removeEventListener("keydown", key);
      document.removeEventListener("pointerdown", outside);
      document.removeEventListener("focusin", focusin);
    };
  }, [open]);

  if (!calculation) return <span className={className}>{value}</span>;

  return (
    <div ref={wrapper} className="relative inline-block max-w-full align-baseline" data-testid={testId ?? "finances-calcul"}>
      <button
        ref={button}
        type="button"
        aria-expanded={open}
        aria-controls={open ? id : undefined}
        onClick={() => {
          setHover(false);
          setBubble(null);
          setPlaced(null);
          setOpen((o) => !o);
        }}
        onPointerEnter={(e) => e.pointerType === "mouse" && setHover(true)}
        onPointerLeave={() => {
          setHover(false);
          setBubble(null);
        }}
        className={`inline-flex min-h-11 min-w-11 items-center ${align === "left" ? "justify-start" : "justify-end"} cursor-pointer rounded-sm text-left underline ${quiet ? "decoration-transparent" : "decoration-filet-champ"} decoration-dotted underline-offset-4 hover:decoration-prune ${focus} ${className}`}
      >
        {value}
        <span className="sr-only">, {calculation.open_label}</span>
      </button>

      {hover && !open && (
        <span
          ref={bubble}
          aria-hidden="true"
          style={bubblePosition ?? { left: 0, top: 0, visibility: "hidden" }}
          className="pointer-events-none fixed z-50 block overflow-hidden rounded-lg border border-encre/10 bg-white p-3 text-left text-xs font-normal normal-case leading-snug tracking-normal text-encre-douce shadow-lg"
          data-testid="finances-calcul-bulle"
        >
          <span className="block font-semibold text-encre">{calculation.title}</span>
          {calculation.lines.length > 0 && (
            <span className="mt-2 grid grid-cols-[auto_minmax(0,1fr)_auto] gap-x-1.5 gap-y-1">
              {calculation.lines.slice(0, calculation.hover_count).map((line, i) => (
                <Row key={i} line={line} compact />
              ))}
            </span>
          )}
          {calculation.hover_more_text && <span className="mt-1 block pl-4 text-texte-discret">{calculation.hover_more_text}</span>}
          {calculation.result && (
            <span className="mt-1.5 grid grid-cols-[auto_minmax(0,1fr)_auto] gap-x-1.5 border-t border-encre/7 pt-1.5 font-semibold text-encre">
              <Row line={calculation.result} compact />
            </span>
          )}
          <span className="mt-2 block text-texte-discret">{calculation.click_hint}</span>
        </span>
      )}

      {open && (
        <div
          ref={panel}
          id={id}
          role="dialog"
          aria-label={calculation.title}
          tabIndex={-1}
          style={placed ?? { left: 0, top: 0, visibility: "hidden" }}
          className="fixed z-40 cursor-auto overflow-y-auto rounded-xl border border-encre/10 bg-white p-4 text-left text-sm font-normal normal-case leading-snug tracking-normal text-encre-douce shadow-xl focus:outline-none"
          data-testid="finances-calcul-panel"
        >
          <p className="m-0 text-base font-semibold text-encre">{calculation.title}</p>
          {calculation.lines.length > 0 && (
            <div className="mt-3 grid grid-cols-[auto_minmax(0,1fr)_auto] gap-x-2 gap-y-1.5">
              {calculation.lines.map((line, i) => (
                <Row key={i} line={line} />
              ))}
            </div>
          )}
          {calculation.more_text && <p className="m-0 mt-1.5 pl-5 text-xs text-texte-discret">{calculation.more_text}</p>}
          {calculation.result && (
            <div className="mt-2 grid grid-cols-[auto_minmax(0,1fr)_auto] gap-x-2 border-t border-encre/10 pt-2 font-semibold text-encre" data-testid="finances-calcul-result">
              <Row line={calculation.result} />
            </div>
          )}
          {calculation.note && <p className="m-0 mt-3 text-xs leading-relaxed text-texte-discret">{calculation.note}</p>}
          <div className="mt-3 flex flex-wrap items-center gap-x-4 gap-y-1">
            {calculation.links.map((link) => (
              <AppLink key={link.url} url={link.url} className={`inline-flex min-h-11 items-center text-sm font-semibold text-prune hover:text-encre ${focus}`}>
                {link.label}
              </AppLink>
            ))}
            <button type="button" onClick={() => close(true)} className={`ml-auto inline-flex min-h-11 items-center rounded-full px-3 text-sm font-semibold text-encre-douce hover:bg-survol-liste ${focus}`}>
              Fermer
            </button>
          </div>
        </div>
      )}
    </div>
  );
}

// Une ligne du détail : l'opération, le libellé (et sa précision), le montant.
function Row({ line, compact = false }: { line: LineCalculation; compact?: boolean }) {
  return (
    <>
      <span className="w-3 text-texte-discret" aria-hidden={line.op ? undefined : true}>
        {line.op}
      </span>
      <span className={`min-w-0 ${compact ? "truncate" : "break-words"}`}>
        {line.url && !compact ? (
          <AppLink url={line.url} className={`inline-flex min-h-11 items-center text-encre underline decoration-filet-champ underline-offset-2 hover:text-prune hover:decoration-prune ${focus}`}>
            {line.label}
          </AppLink>
        ) : (
          line.label
        )}
        {line.hint && !compact && <span className="block text-xs text-texte-discret">{line.hint}</span>}
      </span>
      <span className="whitespace-nowrap pl-3 text-right font-medium tabular-nums text-encre">{line.value}</span>
    </>
  );
}
