import { useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useNotebook, useThank, type Reader } from "../../api/notebooks";
import { RichText } from "../../components/RichText";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Failure, initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import "../../styles/notebooks.css";

// La liseuse d'un carnet, d'après l'écran My Semisto
// (my_semisto/notebooks/show.html.erb et notebook_reader_controller.js) : PDF.js
// dessine les pages en canvas, à l'approche de l'écran ; aucun bouton de
// téléchargement ni d'impression, pas de texte sélectionnable, pas de menu
// contextuel. Au pied, « Remercier Patrick » : 0,1 Semos vers les auteurs.
//
// PDF.js est celui que la v1 vendorise, chargé à l'ouverture de la liseuse
// seulement ; son worker part avec le build.
type PdfJs = typeof import("../../../../vendor/javascript/pdfjs.js");
type Document = import("../../../../vendor/javascript/pdfjs.js").PDFDocumentProxy;

const ZOOM_MIN = 0.5;
const ZOOM_MAX = 2.5;
const NOT = 0.25;

const circleClass =
  "flex h-11 w-11 items-center justify-center rounded-full text-lg text-encre-douce hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-40";

export function NotebookReader() {
  const { id } = useParams();
  const query = useNotebook(id);
  const title = useRef<HTMLHeadingElement>(null);
  const c = query.data;
  const refusal = query.error instanceof ApiError ? query.error : null;
  useFocusToArrival(
    c ? `notebook-${c.id}` : refusal?.status === 404 ? "introuvable" : refusal?.status === 403 ? "reserve" : query.isError ? "erreur" : null,
    title,
  );

  const back = (
    <div data-testid="notebook-back">
      <Breadcrumb
        items={[
          { label: "Accueil", to: "/" },
          { label: "Carnets", to: "/member/notebooks" },
          { label: c?.title ?? "Carnet" },
        ]}
      />
    </div>
  );

  if (!c)
    return (
      <div className="mx-auto flex max-w-4xl flex-col gap-4 pb-10">
        {back}
        <h1 data-free-title="" ref={title} tabIndex={-1} className="m-0 text-3xl font-medium text-[var(--mh-prune-ink)] [font-family:var(--font-display)] focus:outline-none">
          {refusal?.status === 404 ? "Carnet introuvable" : "Carnet"}
        </h1>
        {refusal?.status === 404 ? (
          <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="notebook-introuvable">
            Ce carnet n'est pas (ou plus) en ligne pour toi.
          </p>
        ) : refusal?.status === 403 ? (
          <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce">Les carnets sont réservés aux membres de l'association.</p>
        ) : initialFailure(query) ? (
          <Failure what="ce carnet" query={query} testId="notebook-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Ouverture du carnet…
          </p>
        )}
      </div>
    );

  return (
    <div className="mx-auto max-w-4xl pb-10" data-testid="notebook">
      {back}
      <section className="mt-4">
        <h1
          data-free-title=""
          ref={title}
          tabIndex={-1}
          className="m-0 break-words text-3xl font-medium [overflow-wrap:anywhere] text-[var(--mh-prune-ink)] [font-family:var(--font-display)] focus:outline-none"
          data-testid="notebook-reader-title"
        >
          {c.title}
        </h1>
        {c.authors && <p className="m-0 mt-1 text-sm text-texte-discret">{c.authors}</p>}
        {c.description_html && <RichText html={c.description_html} level={2} className="mt-3 text-sm text-encre-douce" />}
      </section>
      <NotebookPages key={c.id} url={c.document_url} title={c.title} />
      <ThankFooter c={c} />
    </div>
  );
}

function NotebookPages({ url, title: title }: { url: string; title: string }) {
  const pages = useRef<HTMLDivElement>(null);
  const observer = useRef<IntersectionObserver | null>(null);
  const [doc, setDoc] = useState<Document | null>(null);
  const [state, setState] = useState<"ouverture" | "pret" | "erreur">("ouverture");
  const [attempt, setAttempt] = useState(0);
  // « Réessayer » reste monté pendant le nouvel essai (occupé), garde le focus
  // si l'essai échoue encore ; réussi, le focus va aux pages.
  const [followUp, setFollowUp] = useState(false);
  const [failures, setFailures] = useState(0);
  const inProgressFollowUp = useRef(false);
  const [zoom, setZoom] = useState(1);
  const zoomCurrent = useRef(zoom);

  // Le document : PDF.js et son worker à la première ouverture, puis à chaque « Réessayer ».
  useEffect(() => {
    let live = true;
    let open: Document | null = null;
    void (async () => {
      try {
        const [pdfjs, worker]: [PdfJs, { default: string }] = await Promise.all([
          import("../../../../vendor/javascript/pdfjs.js"),
          import("../../../../vendor/javascript/pdfjs.worker.js?url"),
        ]);
        pdfjs.GlobalWorkerOptions.workerSrc = worker.default;
        open = await pdfjs.getDocument({ url, withCredentials: true }).promise;
        if (!live) return void open.destroy();
        setDoc(open);
        setState("pret");
        setFollowUp(false);
      } catch (e) {
        console.error(e);
        if (!live) return;
        inProgressFollowUp.current = false;
        setState("erreur");
        setFailures((n) => n + 1);
        setFollowUp(false);
      }
    })();
    return () => {
      live = false;
      void open?.destroy();
    };
  }, [url, attempt]);

  // Un nouvel essai réussi : le bouton s'en va, le focus va au groupe des pages.
  useEffect(() => {
    if (state !== "pret" || !inProgressFollowUp.current) return;
    inProgressFollowUp.current = false;
    pages.current?.focus();
  }, [state]);

  // Une place par page, à la bonne taille, puis le dessin à l'approche de l'écran.
  useEffect(() => {
    const box = pages.current;
    if (!doc || !box) return;
    let live = true;
    box.replaceChildren();
    const draw = async (place: HTMLElement) => {
      if (place.dataset.drawn) return;
      place.dataset.drawn = "1";
      const page = await doc.getPage(Number(place.dataset.page));
      if (!live) return;
      const view = page.getViewport({ scale: Number(place.dataset.scale) * (window.devicePixelRatio || 1) });
      const canvas = document.createElement("canvas");
      canvas.width = view.width;
      canvas.height = view.height;
      canvas.setAttribute("aria-hidden", "true");
      place.appendChild(canvas);
      const ctx = canvas.getContext("2d");
      if (ctx) await page.render({ canvasContext: ctx, viewport: view }).promise;
    };
    const obs = new IntersectionObserver((entries) => entries.filter((e) => e.isIntersecting).forEach((e) => void draw(e.target as HTMLElement)), {
      rootMargin: "800px 0px",
    });
    observer.current = obs;
    void (async () => {
      const width = box.clientWidth || 800;
      for (let n = 1; n <= doc.numPages; n++) {
        const page = await doc.getPage(n);
        if (!live) return;
        const base = page.getViewport({ scale: 1 });
        const place = document.createElement("div");
        place.className = "notebook-page";
        place.dataset.page = String(n);
        place.dataset.largeur = String(base.width);
        place.dataset.ajuste = String(Math.min(width / base.width, 1.6));
        place.style.aspectRatio = `${base.width} / ${base.height}`;
        set(place, zoomCurrent.current);
        place.setAttribute("role", "img");
        place.setAttribute("aria-label", `Page ${n} sur ${doc.numPages}`);
        box.appendChild(place);
        obs.observe(place);
      }
    })();
    return () => {
      live = false;
      obs.disconnect();
      observer.current = null;
    };
  }, [doc]);

  // Le zoom ne reconstruit rien : les pages changent de taille, leurs dessins
  // sont refaits à l'approche, et la page qui était au milieu de l'écran y reste.
  useEffect(() => {
    if (zoomCurrent.current === zoom) return;
    zoomCurrent.current = zoom;
    const box = pages.current;
    const obs = observer.current;
    if (!box || !obs) return;
    const seats = [...box.querySelectorAll<HTMLElement>(".notebook-page")];
    if (!seats.length) return;
    const middle = window.innerHeight / 2;
    const anchor =
      seats.find((p) => {
        const r = p.getBoundingClientRect();
        return r.top <= middle && r.bottom >= middle;
      }) ?? seats.reduce((a, b) => (Math.abs(b.getBoundingClientRect().top - middle) < Math.abs(a.getBoundingClientRect().top - middle) ? b : a));
    const before = anchor.getBoundingClientRect();
    const fraction = Math.min(1, Math.max(0, (middle - before.top) / (before.height || 1)));
    seats.forEach((p) => {
      set(p, zoom);
      p.querySelector("canvas")?.remove();
      delete p.dataset.drawn;
      obs.unobserve(p);
      obs.observe(p);
    });
    const after = anchor.getBoundingClientRect();
    window.scrollBy(0, after.top + fraction * after.height - middle);
  }, [zoom]);

  const change = (not: number) => setZoom((z) => Math.min(ZOOM_MAX, Math.max(ZOOM_MIN, z + not)));

  return (
    <section className="mt-6 select-none" aria-label={`La liseuse : ${title}`} onContextMenu={(e) => e.preventDefault()} data-testid="notebook-reader">
      <div className="sticky top-0 z-10 flex items-center justify-end gap-1 rounded-full bg-[var(--mh-beige)] py-1">
        <button
          type="button"
          className={circleClass}
          aria-label="Réduire les pages"
          aria-disabled={zoom <= ZOOM_MIN || undefined}
          onClick={() => change(-NOT)}
          data-testid="notebook-zoom-out"
        >
          −
        </button>
        <span className="w-14 text-center text-xs font-medium text-texte-discret" role="status" data-testid="notebook-zoom">
          {Math.round(zoom * 100)} %
        </span>
        <button
          type="button"
          className={circleClass}
          aria-label="Agrandir les pages"
          aria-disabled={zoom >= ZOOM_MAX || undefined}
          onClick={() => change(NOT)}
          data-testid="notebook-zoom-in"
        >
          +
        </button>
      </div>
      {state === "ouverture" && (
        <p className="py-10 text-center text-sm text-texte-discret" role="status" data-testid="notebook-reader-status">
          Ouverture du carnet…
        </p>
      )}
      {state === "erreur" && (
        <div className="flex flex-col items-center gap-3 py-10 text-center text-sm text-encre-douce" data-testid="notebook-reader-status">
          <p key={failures} role="alert" className="m-0">
            Le carnet n'a pas pu s'ouvrir. Réessaie ; si ça persiste, préviens l'équipe.
          </p>
          <button
            type="button"
            aria-disabled={followUp || undefined}
            onClick={() => {
              if (followUp) return;
              inProgressFollowUp.current = true;
              setFollowUp(true);
              setAttempt((n) => n + 1);
            }}
            className="inline-flex min-h-11 items-center rounded-full bg-encre px-4 font-bold text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune aria-disabled:opacity-60"
            data-testid="notebook-reader-retry"
          >
            {followUp ? "Nouvel essai…" : "Réessayer"}
          </button>
        </div>
      )}
      {/* Les pages défilent aussi au clavier (flèches) quand elles débordent, agrandies. */}
      <div
        ref={pages}
        tabIndex={0}
        role="group"
        aria-label="Pages du carnet"
        className="notebook-pages flex flex-col gap-4 overflow-x-auto pb-10 focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-prune"
        data-testid="notebook-pages"
      />
    </section>
  );
}

// La taille d'une page au zoom donné : ajustée à la largeur de la liseuse, puis agrandie.
function set(place: HTMLElement, zoom: number) {
  const scale = Number(place.dataset.ajuste) * zoom;
  place.dataset.scale = String(scale);
  place.style.width = `${Number(place.dataset.largeur) * scale}px`;
  place.style.maxWidth = zoom <= 1 ? "100%" : "none";
}

// « Remercier Patrick » : 0,1 Semos vers les auteurs, une fois par lecteur.
function ThankFooter({ c }: { c: Reader }) {
  const m = c.thanks;
  const thank = useThank(c.id);
  const [confirm, setConfirm] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  const done = useRef<HTMLParagraphElement>(null);
  const [announcement, setAnnouncement] = useState<string | null>(null);

  // Le merci parti, le bouton disparaît : le focus va à la phrase qui le dit.
  useEffect(() => {
    if (announcement && m.state === "fait") done.current?.focus();
  }, [announcement, m.state]);

  // Sans co-auteur à remercier, pas de pied du tout, compteur compris (comme la v1).
  if (m.state === "sans_auteur") return null;
  const serverWord = thank.error instanceof ApiError ? (thank.error.details.error as { message?: string } | undefined)?.message : undefined;
  const error = thank.isError ? (serverWord ?? "Le merci n'a pas pu partir. Réessaie dans un instant.") : "";

  return (
    <section
      id="merci"
      className="mb-10 flex flex-col items-center gap-2 rounded-2xl border border-encre/10 bg-white p-6 text-center"
      data-testid="notebook-thanks"
    >
      {m.state === "fait" ? (
        <p ref={done} tabIndex={-1} className="m-0 text-sm font-medium text-ton-succes focus:outline-none" data-testid="notebook-thanked">
          {m.text}
        </p>
      ) : m.state === "sans_portefeuille" ? (
        <p className="m-0 text-sm text-encre-douce" data-testid="notebook-thanks-no-wallet">
          {m.text}{" "}
          <Link to="/semos" className="font-semibold text-prune underline">
            {m.wallet_card}
          </Link>
        </p>
      ) : m.state === "indisponible" ? (
        <p className="m-0 text-sm text-texte-discret" data-testid="notebook-thanks-unavailable">
          {m.text}
        </p>
      ) : m.state === "ouvert" ? (
        <>
          <p className="m-0 text-sm text-encre-douce">{m.invitee}</p>
          {confirm ? (
            <ConfirmationOnline
              text={m.confirm}
              label="Envoyer les Semos"
              sending={thank.isPending}
              namedByQuestion
              testId="notebook-thank-confirm"
              onConfirm={() =>
                thank.mutate(undefined, {
                  onSuccess: (r) => {
                    setConfirm(false);
                    setAnnouncement(r.message);
                  },
                })
              }
              onCancel={() => {
                setConfirm(false);
                requestAnimationFrame(() => button.current?.focus());
              }}
            />
          ) : (
            <button
              ref={button}
              type="button"
              onClick={() => setConfirm(true)}
              className="inline-flex min-h-11 items-center gap-1.5 rounded-full bg-encre px-5 text-sm font-semibold text-white hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
              data-testid="notebook-thank"
            >
              <Heart />
              {m.button}
            </button>
          )}
          <p className="m-0 text-xs text-texte-discret">{m.help}</p>
          {error && (
            <p role="alert" className="m-0 text-sm text-alerte" data-testid="notebook-thank-error">
              {error}
            </p>
          )}
        </>
      ) : null}
      {m.account && (
        <p className="m-0 text-xs text-texte-discret" data-testid="notebook-thanks-count">
          {m.account}
        </p>
      )}
      <p role="status" className="sr-only" data-testid="notebook-thank-status">
        {announcement ?? ""}
      </p>
    </section>
  );
}

function Heart() {
  return (
    <svg
      width="16"
      height="16"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d="M19 14c1.5-1.5 3-3.2 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.8 0-3 .5-4.5 2-1.5-1.5-2.7-2-4.5-2A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4 3 5.5l7 7z" />
    </svg>
  );
}
