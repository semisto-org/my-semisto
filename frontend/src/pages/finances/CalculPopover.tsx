import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import type { Calcul, CalculLine } from "../../api/finances";
import { Lien, focus } from "../academy/CadreAcademy";

// « D'où vient ce chiffre ? » (v1 `financio/_calcul`) : un montant qu'on survole
// pour voir son calcul en bref, et qu'on active (clic, Entrée, Espace) pour le
// voir en entier sans quitter la page. Le montant est un bouton qui garde son
// chiffre comme nom, puis dit ce qu'il ouvre. Le panneau prend le focus ;
// Échap ou « Fermer » le rend au montant ; toucher à côté ou sortir au clavier
// le referme. Panneau et bulle se posent en `fixed` sous le montant (au-dessus
// s'il manque la place), toujours dans l'écran : ils ne font jamais défiler la
// page de côté. La bulle du survol redit les premières lignes du panneau :
// cachée aux lecteurs d'écran.

const MARGE = 8;

// Où poser un élément flottant de largeur `largeur` sous (ou sur) le montant.
function placer(ancre: DOMRect, largeur: number, hauteur: number, align: "left" | "right") {
  const l = Math.min(largeur, window.innerWidth - 2 * MARGE);
  const voulu = align === "right" ? ancre.right - l : ancre.left;
  const left = Math.max(MARGE, Math.min(voulu, window.innerWidth - MARGE - l));
  const dessous = window.innerHeight - ancre.bottom - MARGE;
  const dessus = ancre.top - MARGE;
  const enHaut = hauteur > dessous && dessus > dessous;
  const place = Math.max(160, (enHaut ? dessus : dessous) - 8);
  return enHaut
    ? { left, width: l, bottom: window.innerHeight - ancre.top + 8, maxHeight: place }
    : { left, width: l, top: ancre.bottom + 8, maxHeight: place };
}

export function CalculPopover({
  calcul,
  value,
  align = "right",
  quiet = false,
  className = "",
  testId,
}: {
  calcul: Calcul | null;
  value: string;
  align?: "left" | "right";
  // A big figure: the dotted line only shows on hover and focus.
  quiet?: boolean;
  className?: string;
  testId?: string;
}) {
  const [open, setOpen] = useState(false);
  const [hover, setHover] = useState(false);
  const [pose, setPose] = useState<React.CSSProperties | null>(null);
  const [poseBulle, setPoseBulle] = useState<React.CSSProperties | null>(null);
  const bulle = useRef<HTMLSpanElement>(null);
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
    const poser = () => {
      if (!button.current || !panel.current) return;
      setPose(placer(button.current.getBoundingClientRect(), 416, panel.current.scrollHeight, align));
    };
    poser();
    window.addEventListener("resize", poser);
    window.addEventListener("scroll", poser, true);
    return () => {
      window.removeEventListener("resize", poser);
      window.removeEventListener("scroll", poser, true);
    };
  }, [open, align]);

  useLayoutEffect(() => {
    if (!hover || !button.current || !bulle.current) return;
    setPoseBulle(placer(button.current.getBoundingClientRect(), 288, bulle.current.scrollHeight, align));
  }, [hover, align]);

  // Le focus entre dans le panneau une fois posé (caché, il ne le prendrait pas).
  const entre = useRef(false);
  useEffect(() => {
    if (!open) entre.current = false;
    else if (pose && !entre.current) {
      entre.current = true;
      panel.current?.focus();
    }
  }, [open, pose]);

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

  if (!calcul) return <span className={className}>{value}</span>;

  return (
    <div ref={wrapper} className="relative inline-block max-w-full align-baseline" data-testid={testId ?? "finances-calcul"}>
      <button
        ref={button}
        type="button"
        aria-expanded={open}
        aria-controls={open ? id : undefined}
        onClick={() => {
          setHover(false);
          setPoseBulle(null);
          setPose(null);
          setOpen((o) => !o);
        }}
        onPointerEnter={(e) => e.pointerType === "mouse" && setHover(true)}
        onPointerLeave={() => {
          setHover(false);
          setPoseBulle(null);
        }}
        className={`inline-flex min-h-11 min-w-11 items-center ${align === "left" ? "justify-start" : "justify-end"} cursor-pointer rounded-sm text-left underline ${quiet ? "decoration-transparent" : "decoration-filet-champ"} decoration-dotted underline-offset-4 hover:decoration-prune ${focus} ${className}`}
      >
        {value}
        <span className="sr-only">, {calcul.open_label}</span>
      </button>

      {hover && !open && (
        <span
          ref={bulle}
          aria-hidden="true"
          style={poseBulle ?? { left: 0, top: 0, visibility: "hidden" }}
          className="pointer-events-none fixed z-50 block overflow-hidden rounded-lg border border-encre/10 bg-white p-3 text-left text-xs font-normal normal-case leading-snug tracking-normal text-encre-douce shadow-lg"
          data-testid="finances-calcul-bulle"
        >
          <span className="block font-semibold text-encre">{calcul.title}</span>
          {calcul.lines.length > 0 && (
            <span className="mt-2 grid grid-cols-[auto_minmax(0,1fr)_auto] gap-x-1.5 gap-y-1">
              {calcul.lines.slice(0, calcul.hover_count).map((line, i) => (
                <Ligne key={i} line={line} compact />
              ))}
            </span>
          )}
          {calcul.hover_more_text && <span className="mt-1 block pl-4 text-texte-discret">{calcul.hover_more_text}</span>}
          {calcul.result && (
            <span className="mt-1.5 grid grid-cols-[auto_minmax(0,1fr)_auto] gap-x-1.5 border-t border-encre/7 pt-1.5 font-semibold text-encre">
              <Ligne line={calcul.result} compact />
            </span>
          )}
          <span className="mt-2 block text-texte-discret">{calcul.click_hint}</span>
        </span>
      )}

      {open && (
        <div
          ref={panel}
          id={id}
          role="dialog"
          aria-label={calcul.title}
          tabIndex={-1}
          style={pose ?? { left: 0, top: 0, visibility: "hidden" }}
          className="fixed z-40 cursor-auto overflow-y-auto rounded-xl border border-encre/10 bg-white p-4 text-left text-sm font-normal normal-case leading-snug tracking-normal text-encre-douce shadow-xl focus:outline-none"
          data-testid="finances-calcul-panel"
        >
          <p className="m-0 text-base font-semibold text-encre">{calcul.title}</p>
          {calcul.lines.length > 0 && (
            <div className="mt-3 grid grid-cols-[auto_minmax(0,1fr)_auto] gap-x-2 gap-y-1.5">
              {calcul.lines.map((line, i) => (
                <Ligne key={i} line={line} />
              ))}
            </div>
          )}
          {calcul.more_text && <p className="m-0 mt-1.5 pl-5 text-xs text-texte-discret">{calcul.more_text}</p>}
          {calcul.result && (
            <div className="mt-2 grid grid-cols-[auto_minmax(0,1fr)_auto] gap-x-2 border-t border-encre/10 pt-2 font-semibold text-encre" data-testid="finances-calcul-result">
              <Ligne line={calcul.result} />
            </div>
          )}
          {calcul.note && <p className="m-0 mt-3 text-xs leading-relaxed text-texte-discret">{calcul.note}</p>}
          <div className="mt-3 flex flex-wrap items-center gap-x-4 gap-y-1">
            {calcul.links.map((link) => (
              <Lien key={link.url} url={link.url} className={`inline-flex min-h-11 items-center text-sm font-semibold text-prune hover:text-encre ${focus}`}>
                {link.label}
              </Lien>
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
function Ligne({ line, compact = false }: { line: CalculLine; compact?: boolean }) {
  return (
    <>
      <span className="w-3 text-texte-discret" aria-hidden={line.op ? undefined : true}>
        {line.op}
      </span>
      <span className={`min-w-0 ${compact ? "truncate" : "break-words"}`}>
        {line.url && !compact ? (
          <Lien url={line.url} className={`inline-flex min-h-11 items-center text-encre underline decoration-filet-champ underline-offset-2 hover:text-prune hover:decoration-prune ${focus}`}>
            {line.label}
          </Lien>
        ) : (
          line.label
        )}
        {line.hint && !compact && <span className="block text-xs text-texte-discret">{line.hint}</span>}
      </span>
      <span className="whitespace-nowrap pl-3 text-right font-medium tabular-nums text-encre">{line.value}</span>
    </>
  );
}
