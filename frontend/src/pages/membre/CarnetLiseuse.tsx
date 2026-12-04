import { useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useCarnet, useRemercier, type Liseuse } from "../../api/notebooks";
import { RichText } from "../../components/RichText";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Echec, echecInitial } from "../../ui/Echec";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import "../../styles/carnets.css";

// La liseuse d'un carnet, d'après l'écran My Semisto
// (my_semisto/carnets/show.html.erb et carnet_reader_controller.js) : PDF.js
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
const PAS = 0.25;

const rond =
  "flex h-11 w-11 items-center justify-center rounded-full text-lg text-loam-700 hover:bg-loam-100 focus-visible:outline-2 focus-visible:outline-brand-600 aria-disabled:opacity-40";

export function CarnetLiseuse() {
  const { id } = useParams();
  const requete = useCarnet(id);
  const titre = useRef<HTMLHeadingElement>(null);
  const c = requete.data;
  const refus = requete.error instanceof ApiError ? requete.error : null;
  useFocusALArrivee(
    c ? `carnet-${c.id}` : refus?.status === 404 ? "introuvable" : refus?.status === 403 ? "reserve" : requete.isError ? "erreur" : null,
    titre,
  );

  const retour = (
    <Link
      to="/member/notebooks"
      className="inline-flex min-h-11 items-center gap-1.5 text-sm font-medium text-loam-600 hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600"
      data-testid="carnet-back"
    >
      <span aria-hidden="true">←</span> Tous les carnets
    </Link>
  );

  if (!c)
    return (
      <div className="mx-auto flex max-w-4xl flex-col gap-4 pb-10">
        {retour}
        <h1 ref={titre} tabIndex={-1} className="m-0 text-3xl font-medium text-[var(--mh-prune-ink)] [font-family:var(--font-display)] focus:outline-none">
          {refus?.status === 404 ? "Carnet introuvable" : "Carnet"}
        </h1>
        {refus?.status === 404 ? (
          <p className="m-0 rounded-2xl border border-loam-900/10 bg-white p-5 text-loam-700" data-testid="carnet-introuvable">
            Ce carnet n'est pas (ou plus) en ligne pour toi.
          </p>
        ) : refus?.status === 403 ? (
          <p className="m-0 rounded-2xl border border-loam-900/10 bg-white p-5 text-loam-700">Les carnets sont réservés aux membres de l'association.</p>
        ) : echecInitial(requete) ? (
          <Echec quoi="ce carnet" requete={requete} testId="carnet-echec" />
        ) : (
          <p role="status" className="m-0 text-loam-600">
            Ouverture du carnet…
          </p>
        )}
      </div>
    );

  return (
    <div className="mx-auto max-w-4xl pb-10" data-testid="carnet">
      {retour}
      <section className="mt-4">
        <h1
          ref={titre}
          tabIndex={-1}
          className="m-0 break-words text-3xl font-medium text-[var(--mh-prune-ink)] [font-family:var(--font-display)] focus:outline-none"
          data-testid="carnet-reader-title"
        >
          {c.titre}
        </h1>
        {c.auteurs && <p className="m-0 mt-1 text-sm text-loam-600">{c.auteurs}</p>}
        {c.description_html && <RichText html={c.description_html} level={2} className="mt-3 text-sm text-loam-700" />}
      </section>
      <PagesDuCarnet key={c.id} url={c.document_url} titre={c.titre} />
      <PiedMerci c={c} />
    </div>
  );
}

function PagesDuCarnet({ url, titre }: { url: string; titre: string }) {
  const pages = useRef<HTMLDivElement>(null);
  const [doc, setDoc] = useState<Document | null>(null);
  const [etat, setEtat] = useState<"ouverture" | "pret" | "erreur">("ouverture");
  const [zoom, setZoom] = useState(1);

  // Le document, une fois : PDF.js et son worker à la première ouverture.
  useEffect(() => {
    let vivant = true;
    let ouvert: Document | null = null;
    void (async () => {
      try {
        const [pdfjs, worker]: [PdfJs, { default: string }] = await Promise.all([
          import("../../../../vendor/javascript/pdfjs.js"),
          import("../../../../vendor/javascript/pdfjs.worker.js?url"),
        ]);
        pdfjs.GlobalWorkerOptions.workerSrc = worker.default;
        ouvert = await pdfjs.getDocument({ url, withCredentials: true }).promise;
        if (!vivant) return void ouvert.destroy();
        setDoc(ouvert);
        setEtat("pret");
      } catch (e) {
        console.error(e);
        if (vivant) setEtat("erreur");
      }
    })();
    return () => {
      vivant = false;
      void ouvert?.destroy();
    };
  }, [url]);

  // Une place par page, à la bonne taille, puis le dessin à l'approche de l'écran.
  useEffect(() => {
    const boite = pages.current;
    if (!doc || !boite) return;
    let vivant = true;
    boite.replaceChildren();
    const observateur = new IntersectionObserver((entrees) => entrees.filter((e) => e.isIntersecting).forEach((e) => void dessiner(e.target as HTMLElement)), {
      rootMargin: "800px 0px",
    });
    const dessiner = async (place: HTMLElement) => {
      if (place.dataset.drawn) return;
      place.dataset.drawn = "1";
      const page = await doc.getPage(Number(place.dataset.page));
      if (!vivant) return;
      const vue = page.getViewport({ scale: Number(place.dataset.scale) * (window.devicePixelRatio || 1) });
      const toile = document.createElement("canvas");
      toile.width = vue.width;
      toile.height = vue.height;
      toile.setAttribute("aria-hidden", "true");
      place.appendChild(toile);
      const ctx = toile.getContext("2d");
      if (ctx) await page.render({ canvasContext: ctx, viewport: vue }).promise;
    };
    void (async () => {
      const largeur = boite.clientWidth || 800;
      for (let n = 1; n <= doc.numPages; n++) {
        const page = await doc.getPage(n);
        if (!vivant) return;
        const base = page.getViewport({ scale: 1 });
        const ajuste = Math.min(largeur / base.width, 1.6) * zoom;
        const place = document.createElement("div");
        place.className = "carnet-page";
        place.dataset.page = String(n);
        place.dataset.scale = String(ajuste);
        place.style.aspectRatio = `${base.width} / ${base.height}`;
        place.style.width = `${base.width * ajuste}px`;
        place.style.maxWidth = zoom <= 1 ? "100%" : "none";
        place.setAttribute("role", "img");
        place.setAttribute("aria-label", `Page ${n} sur ${doc.numPages}`);
        boite.appendChild(place);
        observateur.observe(place);
      }
    })();
    return () => {
      vivant = false;
      observateur.disconnect();
    };
  }, [doc, zoom]);

  const changer = (pas: number) => setZoom((z) => Math.min(ZOOM_MAX, Math.max(ZOOM_MIN, z + pas)));

  return (
    <section className="mt-6 select-none" aria-label={`La liseuse : ${titre}`} onContextMenu={(e) => e.preventDefault()} data-testid="carnet-reader">
      <div className="sticky top-0 z-10 flex items-center justify-end gap-1 rounded-full bg-[var(--mh-beige)] py-1">
        <button
          type="button"
          className={rond}
          aria-label="Réduire"
          aria-disabled={zoom <= ZOOM_MIN || undefined}
          onClick={() => changer(-PAS)}
          data-testid="carnet-zoom-out"
        >
          −
        </button>
        <span className="w-14 text-center text-xs font-medium text-loam-600" role="status" data-testid="carnet-zoom">
          {Math.round(zoom * 100)} %
        </span>
        <button
          type="button"
          className={rond}
          aria-label="Agrandir"
          aria-disabled={zoom >= ZOOM_MAX || undefined}
          onClick={() => changer(PAS)}
          data-testid="carnet-zoom-in"
        >
          +
        </button>
      </div>
      {etat !== "pret" && (
        <p className="py-10 text-center text-sm text-loam-600" role={etat === "erreur" ? "alert" : "status"} data-testid="carnet-reader-status">
          {etat === "erreur" ? "Le carnet n'a pas pu s'ouvrir. Recharge la page ; si ça persiste, préviens l'équipe." : "Ouverture du carnet…"}
        </p>
      )}
      <div ref={pages} className="carnet-pages flex flex-col gap-4 overflow-x-auto pb-10" data-testid="carnet-pages" />
    </section>
  );
}

// « Remercier Patrick » : 0,1 Semos vers les auteurs, une fois par lecteur.
function PiedMerci({ c }: { c: Liseuse }) {
  const m = c.merci;
  const remercier = useRemercier(c.id);
  const [confirmer, setConfirmer] = useState(false);
  const bouton = useRef<HTMLButtonElement>(null);
  const fait = useRef<HTMLParagraphElement>(null);
  const [annonce, setAnnonce] = useState<string | null>(null);

  // Le merci parti, le bouton disparaît : le focus va à la phrase qui le dit.
  useEffect(() => {
    if (annonce && m.etat === "fait") fait.current?.focus();
  }, [annonce, m.etat]);

  // Sans co-auteur à remercier, pas de pied du tout, compteur compris (comme la v1).
  if (m.etat === "sans_auteur") return null;
  const motServeur = remercier.error instanceof ApiError ? (remercier.error.details.error as { message?: string } | undefined)?.message : undefined;
  const erreur = remercier.isError ? (motServeur ?? "Le merci n'a pas pu partir. Réessaie dans un instant.") : "";

  return (
    <section
      id="merci"
      className="mb-10 flex flex-col items-center gap-2 rounded-2xl border border-loam-900/10 bg-white p-6 text-center"
      data-testid="carnet-thanks"
    >
      {m.etat === "fait" ? (
        <p ref={fait} tabIndex={-1} className="m-0 text-sm font-medium text-feuille-700 focus:outline-none" data-testid="carnet-thanked">
          {m.texte}
        </p>
      ) : m.etat === "sans_portefeuille" ? (
        <p className="m-0 text-sm text-loam-700" data-testid="carnet-thanks-no-wallet">
          {m.texte}{" "}
          <Link to="/semos" className="font-semibold text-brand-700 underline">
            {m.portefeuille}
          </Link>
        </p>
      ) : m.etat === "indisponible" ? (
        <p className="m-0 text-sm text-loam-600" data-testid="carnet-thanks-unavailable">
          {m.texte}
        </p>
      ) : m.etat === "ouvert" ? (
        <>
          <p className="m-0 text-sm text-loam-700">{m.invite}</p>
          {confirmer ? (
            <ConfirmationEnLigne
              texte={m.confirmer}
              libelle="Envoyer les Semos"
              envoi={remercier.isPending}
              nommeeParLaQuestion
              testId="carnet-thank-confirm"
              onConfirmer={() =>
                remercier.mutate(undefined, {
                  onSuccess: (r) => {
                    setConfirmer(false);
                    setAnnonce(r.message);
                  },
                })
              }
              onAnnuler={() => {
                setConfirmer(false);
                requestAnimationFrame(() => bouton.current?.focus());
              }}
            />
          ) : (
            <button
              ref={bouton}
              type="button"
              onClick={() => setConfirmer(true)}
              className="inline-flex min-h-11 items-center gap-1.5 rounded-full bg-brand-600 px-5 text-sm font-semibold text-white hover:bg-brand-700 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600"
              data-testid="carnet-thank"
            >
              <Coeur />
              {m.bouton}
            </button>
          )}
          <p className="m-0 text-xs text-loam-600">{m.aide}</p>
          {erreur && (
            <p role="alert" className="m-0 text-sm text-danger-700" data-testid="carnet-thank-error">
              {erreur}
            </p>
          )}
        </>
      ) : null}
      {m.compte && (
        <p className="m-0 text-xs text-loam-600" data-testid="carnet-thanks-count">
          {m.compte}
        </p>
      )}
      <p role="status" className="sr-only" data-testid="carnet-thank-status">
        {annonce ?? ""}
      </p>
    </section>
  );
}

function Coeur() {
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
