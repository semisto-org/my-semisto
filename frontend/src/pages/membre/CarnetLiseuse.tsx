import { useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useCarnet, useRemercier, type Liseuse } from "../../api/notebooks";
import { RichText } from "../../components/RichText";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Echec, echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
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
  "flex h-11 w-11 items-center justify-center rounded-full text-lg text-encre-douce hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-40";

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
    <div data-testid="carnet-back">
      <Breadcrumb
        items={[
          { libelle: "Accueil", to: "/" },
          { libelle: "Carnets", to: "/member/notebooks" },
          { libelle: c?.titre ?? "Carnet" },
        ]}
      />
    </div>
  );

  if (!c)
    return (
      <div className="mx-auto flex max-w-4xl flex-col gap-4 pb-10">
        {retour}
        <h1 data-free-title="" ref={titre} tabIndex={-1} className="m-0 text-3xl font-medium text-[var(--mh-prune-ink)] [font-family:var(--font-display)] focus:outline-none">
          {refus?.status === 404 ? "Carnet introuvable" : "Carnet"}
        </h1>
        {refus?.status === 404 ? (
          <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="carnet-introuvable">
            Ce carnet n'est pas (ou plus) en ligne pour toi.
          </p>
        ) : refus?.status === 403 ? (
          <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce">Les carnets sont réservés aux membres de l'association.</p>
        ) : echecInitial(requete) ? (
          <Echec quoi="ce carnet" requete={requete} testId="carnet-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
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
          data-free-title=""
          ref={titre}
          tabIndex={-1}
          className="m-0 break-words text-3xl font-medium [overflow-wrap:anywhere] text-[var(--mh-prune-ink)] [font-family:var(--font-display)] focus:outline-none"
          data-testid="carnet-reader-title"
        >
          {c.titre}
        </h1>
        {c.auteurs && <p className="m-0 mt-1 text-sm text-texte-discret">{c.auteurs}</p>}
        {c.description_html && <RichText html={c.description_html} level={2} className="mt-3 text-sm text-encre-douce" />}
      </section>
      <PagesDuCarnet key={c.id} url={c.document_url} titre={c.titre} />
      <PiedMerci c={c} />
    </div>
  );
}

function PagesDuCarnet({ url, titre }: { url: string; titre: string }) {
  const pages = useRef<HTMLDivElement>(null);
  const observateur = useRef<IntersectionObserver | null>(null);
  const [doc, setDoc] = useState<Document | null>(null);
  const [etat, setEtat] = useState<"ouverture" | "pret" | "erreur">("ouverture");
  const [essai, setEssai] = useState(0);
  // « Réessayer » reste monté pendant le nouvel essai (occupé), garde le focus
  // si l'essai échoue encore ; réussi, le focus va aux pages.
  const [relance, setRelance] = useState(false);
  const [echecs, setEchecs] = useState(0);
  const relanceEnCours = useRef(false);
  const [zoom, setZoom] = useState(1);
  const zoomCourant = useRef(zoom);

  // Le document : PDF.js et son worker à la première ouverture, puis à chaque « Réessayer ».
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
        setRelance(false);
      } catch (e) {
        console.error(e);
        if (!vivant) return;
        relanceEnCours.current = false;
        setEtat("erreur");
        setEchecs((n) => n + 1);
        setRelance(false);
      }
    })();
    return () => {
      vivant = false;
      void ouvert?.destroy();
    };
  }, [url, essai]);

  // Un nouvel essai réussi : le bouton s'en va, le focus va au groupe des pages.
  useEffect(() => {
    if (etat !== "pret" || !relanceEnCours.current) return;
    relanceEnCours.current = false;
    pages.current?.focus();
  }, [etat]);

  // Une place par page, à la bonne taille, puis le dessin à l'approche de l'écran.
  useEffect(() => {
    const boite = pages.current;
    if (!doc || !boite) return;
    let vivant = true;
    boite.replaceChildren();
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
    const obs = new IntersectionObserver((entrees) => entrees.filter((e) => e.isIntersecting).forEach((e) => void dessiner(e.target as HTMLElement)), {
      rootMargin: "800px 0px",
    });
    observateur.current = obs;
    void (async () => {
      const largeur = boite.clientWidth || 800;
      for (let n = 1; n <= doc.numPages; n++) {
        const page = await doc.getPage(n);
        if (!vivant) return;
        const base = page.getViewport({ scale: 1 });
        const place = document.createElement("div");
        place.className = "carnet-page";
        place.dataset.page = String(n);
        place.dataset.largeur = String(base.width);
        place.dataset.ajuste = String(Math.min(largeur / base.width, 1.6));
        place.style.aspectRatio = `${base.width} / ${base.height}`;
        poser(place, zoomCourant.current);
        place.setAttribute("role", "img");
        place.setAttribute("aria-label", `Page ${n} sur ${doc.numPages}`);
        boite.appendChild(place);
        obs.observe(place);
      }
    })();
    return () => {
      vivant = false;
      obs.disconnect();
      observateur.current = null;
    };
  }, [doc]);

  // Le zoom ne reconstruit rien : les pages changent de taille, leurs dessins
  // sont refaits à l'approche, et la page qui était au milieu de l'écran y reste.
  useEffect(() => {
    if (zoomCourant.current === zoom) return;
    zoomCourant.current = zoom;
    const boite = pages.current;
    const obs = observateur.current;
    if (!boite || !obs) return;
    const places = [...boite.querySelectorAll<HTMLElement>(".carnet-page")];
    if (!places.length) return;
    const milieu = window.innerHeight / 2;
    const ancre =
      places.find((p) => {
        const r = p.getBoundingClientRect();
        return r.top <= milieu && r.bottom >= milieu;
      }) ?? places.reduce((a, b) => (Math.abs(b.getBoundingClientRect().top - milieu) < Math.abs(a.getBoundingClientRect().top - milieu) ? b : a));
    const avant = ancre.getBoundingClientRect();
    const fraction = Math.min(1, Math.max(0, (milieu - avant.top) / (avant.height || 1)));
    places.forEach((p) => {
      poser(p, zoom);
      p.querySelector("canvas")?.remove();
      delete p.dataset.drawn;
      obs.unobserve(p);
      obs.observe(p);
    });
    const apres = ancre.getBoundingClientRect();
    window.scrollBy(0, apres.top + fraction * apres.height - milieu);
  }, [zoom]);

  const changer = (pas: number) => setZoom((z) => Math.min(ZOOM_MAX, Math.max(ZOOM_MIN, z + pas)));

  return (
    <section className="mt-6 select-none" aria-label={`La liseuse : ${titre}`} onContextMenu={(e) => e.preventDefault()} data-testid="carnet-reader">
      <div className="sticky top-0 z-10 flex items-center justify-end gap-1 rounded-full bg-[var(--mh-beige)] py-1">
        <button
          type="button"
          className={rond}
          aria-label="Réduire les pages"
          aria-disabled={zoom <= ZOOM_MIN || undefined}
          onClick={() => changer(-PAS)}
          data-testid="carnet-zoom-out"
        >
          −
        </button>
        <span className="w-14 text-center text-xs font-medium text-texte-discret" role="status" data-testid="carnet-zoom">
          {Math.round(zoom * 100)} %
        </span>
        <button
          type="button"
          className={rond}
          aria-label="Agrandir les pages"
          aria-disabled={zoom >= ZOOM_MAX || undefined}
          onClick={() => changer(PAS)}
          data-testid="carnet-zoom-in"
        >
          +
        </button>
      </div>
      {etat === "ouverture" && (
        <p className="py-10 text-center text-sm text-texte-discret" role="status" data-testid="carnet-reader-status">
          Ouverture du carnet…
        </p>
      )}
      {etat === "erreur" && (
        <div className="flex flex-col items-center gap-3 py-10 text-center text-sm text-encre-douce" data-testid="carnet-reader-status">
          <p key={echecs} role="alert" className="m-0">
            Le carnet n'a pas pu s'ouvrir. Réessaie ; si ça persiste, préviens l'équipe.
          </p>
          <button
            type="button"
            aria-disabled={relance || undefined}
            onClick={() => {
              if (relance) return;
              relanceEnCours.current = true;
              setRelance(true);
              setEssai((n) => n + 1);
            }}
            className="inline-flex min-h-11 items-center rounded-full bg-encre px-4 font-bold text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune aria-disabled:opacity-60"
            data-testid="carnet-reader-retry"
          >
            {relance ? "Nouvel essai…" : "Réessayer"}
          </button>
        </div>
      )}
      {/* Les pages défilent aussi au clavier (flèches) quand elles débordent, agrandies. */}
      <div
        ref={pages}
        tabIndex={0}
        role="group"
        aria-label="Pages du carnet"
        className="carnet-pages flex flex-col gap-4 overflow-x-auto pb-10 focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-prune"
        data-testid="carnet-pages"
      />
    </section>
  );
}

// La taille d'une page au zoom donné : ajustée à la largeur de la liseuse, puis agrandie.
function poser(place: HTMLElement, zoom: number) {
  const echelle = Number(place.dataset.ajuste) * zoom;
  place.dataset.scale = String(echelle);
  place.style.width = `${Number(place.dataset.largeur) * echelle}px`;
  place.style.maxWidth = zoom <= 1 ? "100%" : "none";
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
      className="mb-10 flex flex-col items-center gap-2 rounded-2xl border border-encre/10 bg-white p-6 text-center"
      data-testid="carnet-thanks"
    >
      {m.etat === "fait" ? (
        <p ref={fait} tabIndex={-1} className="m-0 text-sm font-medium text-ton-succes focus:outline-none" data-testid="carnet-thanked">
          {m.texte}
        </p>
      ) : m.etat === "sans_portefeuille" ? (
        <p className="m-0 text-sm text-encre-douce" data-testid="carnet-thanks-no-wallet">
          {m.texte}{" "}
          <Link to="/semos" className="font-semibold text-prune underline">
            {m.portefeuille}
          </Link>
        </p>
      ) : m.etat === "indisponible" ? (
        <p className="m-0 text-sm text-texte-discret" data-testid="carnet-thanks-unavailable">
          {m.texte}
        </p>
      ) : m.etat === "ouvert" ? (
        <>
          <p className="m-0 text-sm text-encre-douce">{m.invite}</p>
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
              className="inline-flex min-h-11 items-center gap-1.5 rounded-full bg-encre px-5 text-sm font-semibold text-white hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
              data-testid="carnet-thank"
            >
              <Coeur />
              {m.bouton}
            </button>
          )}
          <p className="m-0 text-xs text-texte-discret">{m.aide}</p>
          {erreur && (
            <p role="alert" className="m-0 text-sm text-alerte" data-testid="carnet-thank-error">
              {erreur}
            </p>
          )}
        </>
      ) : null}
      {m.compte && (
        <p className="m-0 text-xs text-texte-discret" data-testid="carnet-thanks-count">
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
