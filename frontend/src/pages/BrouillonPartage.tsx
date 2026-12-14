import { useRef } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import { useBrouillonPartage } from "../api/myDrafts";
import { RichText } from "../components/RichText";
import { Echec, echecInitial } from "../ui/Echec";
import { focus } from "./academy/CadreAcademy";
import { useFocusALArrivee } from "./projet/annonceDArrivee";

// Un brouillon donné à relire (v1 `drafts#show`, #789) : LECTURE SEULE, et
// l'écran le dit d'entrée. Ni champ ni bouton d'écriture. Le jeton dit quel
// brouillon, l'accès au projet de destination dit qui le lit ; un refus unique
// (404) pour « jeton inconnu » comme pour « pas ton projet ». Le hub vient de
// `?hub=` : le lien est valable dans le hub du brouillon.

export function BrouillonPartage() {
  const { jeton = "" } = useParams();
  const [params] = useSearchParams();
  const hubId = Number(params.get("hub")) || null;
  const requete = useBrouillonPartage(jeton, hubId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(requete.data || requete.isError ? `partage-${jeton}` : null, h1);

  const brouillon = requete.data;
  const introuvable =
    requete.error instanceof ApiError &&
    (requete.error.status === 404 || (requete.error.status === 422 && requete.error.code === "hub_required"));

  if (introuvable) {
    return (
      <div className="flex min-w-0 max-w-3xl flex-col gap-3">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
          Brouillon introuvable
        </h1>
        <p className="m-0 text-encre-douce" data-testid="partage-introuvable">
          Ce lien n'ouvre rien : il n'est plus valable, ou tu n'as pas accès au projet de ce brouillon.
        </p>
        <Link to="/brouillons" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
          Mes brouillons
        </Link>
      </div>
    );
  }
  if (echecInitial(requete)) return <Echec quoi="ce brouillon" requete={requete} testId="partage-echec" />;
  if (!brouillon) {
    return (
      <p role="status" className="m-0 text-texte-discret">
        Chargement…
      </p>
    );
  }

  return (
    <article className="flex min-w-0 max-w-3xl flex-col gap-3">
      <Link
        to={
          brouillon.kind === "document"
            ? `/projets/${brouillon.destination.project_id}/documents/${brouillon.destination.id}`
            : `/projets/${brouillon.destination.project_id}/messages`
        }
        className={`inline-flex min-h-11 items-center gap-1 text-sm font-bold text-prune no-underline hover:underline ${focus}`}
        data-testid="partage-destination"
      >
        <span aria-hidden="true">←</span>
        {brouillon.destination.title}
      </Link>
      <p className="m-0 inline-flex w-fit items-center rounded-full bg-tuile-pousse px-2.5 py-0.5 text-xs font-bold uppercase text-ton-succes" data-testid="partage-badge">
        Brouillon, pas encore publié
      </p>
      <h1
        ref={h1}
        tabIndex={-1}
        className="m-0 text-[clamp(1.5rem,4.5vw,2.2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none"
        data-testid="partage-titre"
      >
        {brouillon.title || (brouillon.kind === "message" ? "Message sans titre" : "Document sans titre")}
      </h1>
      <p className="m-0 text-sm text-texte-discret" data-testid="partage-signature">
        Brouillon de {brouillon.author} · pour {brouillon.destination.title} · {brouillon.destination.project}
      </p>
      <RichText html={brouillon.body_html} level={2} className="mt-2 text-encre" data-testid="partage-corps" />
      <p className="m-0 mt-4 text-sm text-texte-discret">
        Cette page est en lecture seule. Seules les personnes qui ont accès au projet peuvent l'ouvrir.
      </p>
    </article>
  );
}
