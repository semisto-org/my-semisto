import { useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../../api/client";
import { useEnregistrerIdee, useFicheIdee, type FicheIdee } from "../../../api/academyIdees";
import { envoyerFichier } from "../../../api/envoiDirect";
import { EditeurRiche } from "../../messagerie/EditeurRiche";
import { assainir } from "../../messagerie/riche";
import { bouton, carte, ChromeLentille, focus, Maillon } from "../lentille/Chrome";

// Academy › Idées › noter une idée ou la modifier, d'après l'écran v1
// `/academio/ideas/:id/edit` : le titre, la catégorie (avec les catégories déjà
// utilisées en suggestions), les tags séparés par des virgules et les notes en
// éditeur riche. Tout s'enregistre d'un bouton (POST ou PATCH /academio/ideas) et
// ramène au carnet, qui annonce l'enregistrement. Des notes que l'éditeur ne sait
// pas garder (une vidéo, un cadre intégré) restent telles quelles, sans être renvoyées.

const champ = `min-h-11 w-full min-w-0 rounded-lg border border-loam-400 bg-white px-3 text-[15px] text-loam-900 aria-[invalid=true]:border-red-600 ${focus}`;
const etiquette = "text-sm font-bold text-loam-800";
const aide = "m-0 text-xs text-loam-600";

export function IdeeFiche() {
  const parametre = useParams().id;
  const id = parametre === undefined ? null : Number(parametre);

  return (
    <ChromeLentille<FicheIdee>
      onglet="ideas"
      rubrique={
        <>
          <Maillon url="/app/academy/idees">Idées</Maillon>
          <Maillon courant>{id === null ? "Noter une idée" : "Modifier l'idée"}</Maillon>
        </>
      }
      // eslint-disable-next-line react-hooks/rules-of-hooks
      requete={(active) => useFicheIdee(id, active)}
      charger="Chargement de l'idée…"
      echec="Impossible de charger l'idée."
      introuvable="Cette idée n'est pas dans le carnet de ce hub."
    >
      {(d) => (
        <>
          <h2 className="m-0 break-words text-[clamp(1.6rem,4vw,2.2rem)] font-black leading-tight text-loam-900">{d.idee ? d.idee.titre : "Noter une idée"}</h2>
          <Formulaire key={d.idee?.id ?? "nouvelle"} d={d} />
        </>
      )}
    </ChromeLentille>
  );
}

function Formulaire({ d }: { d: FicheIdee }) {
  const idee = d.idee;
  const [titre, setTitre] = useState(idee?.titre ?? "");
  const [categorie, setCategorie] = useState(idee?.categorie ?? "");
  const [tags, setTags] = useState((idee?.tags ?? []).join(", "));
  const notes = useRef(idee?.notes_source_html ?? "");
  const [erreurTitre, setErreurTitre] = useState(false);
  const [erreurs, setErreurs] = useState<string[]>([]);
  const refTitre = useRef<HTMLInputElement>(null);
  const refErreurs = useRef<HTMLDivElement>(null);
  const enregistrer = useEnregistrerIdee(idee?.id ?? null);
  const navigate = useNavigate();
  const editables = idee ? idee.notes_editable : true;

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    setErreurs([]);
    const texte = titre.trim();
    setErreurTitre(!texte);
    if (!texte) return refTitre.current?.focus();
    enregistrer.mutate(
      {
        title: texte,
        category: categorie.trim(),
        tags: tags.split(",").map((t) => t.trim().replace(/^#/, "")).filter(Boolean),
        // Le texte brut d'avant l'éditeur est remplacé par les notes riches ; on n'écrit
        // pas `content`, qui n'est plus montré.
        ...(editables ? { notes: notes.current } : {}),
      },
      {
        onSuccess: () => navigate(d.retour.replace(/^\/app/, ""), { state: { annonce: idee ? "Idée mise à jour." : "Idée notée dans le carnet." } }),
        onError: (err) => {
          const details = err instanceof ApiError ? (err.details as { error?: { messages?: string[] } }) : undefined;
          const messages = details?.error?.messages;
          const refus = err instanceof ApiError && err.code === "notes_not_editable" ? ["Ces notes portent un élément que cet écran ne sait pas garder : elles restent telles quelles."] : null;
          setErreurs(refus ?? (messages?.length ? messages : ["L'enregistrement n'a pas abouti. Ce que tu as saisi est gardé, réessaie."]));
          window.requestAnimationFrame(() => refErreurs.current?.focus());
        },
      },
    );
  };

  return (
    <form onSubmit={envoyer} noValidate aria-label={idee ? "Modifier l'idée" : "Noter une idée"} className={`${carte} flex max-w-2xl flex-col gap-5 p-4 sm:p-6`}>
      {erreurs.length > 0 && (
        <div ref={refErreurs} tabIndex={-1} role="alert" className={`rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-800 ${focus}`}>
          <p className="m-0 font-bold">L'idée n'est pas enregistrée.</p>
          <ul className="m-0 mt-1 pl-5">
            {erreurs.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <div className="flex flex-col gap-1">
        <label htmlFor="idee-titre" className={etiquette}>
          Titre
        </label>
        <input
          ref={refTitre}
          id="idee-titre"
          value={titre}
          onChange={(e) => {
            setTitre(e.target.value);
            if (e.target.value.trim()) setErreurTitre(false);
          }}
          required
          aria-required="true"
          aria-invalid={erreurTitre ? true : undefined}
          aria-describedby={erreurTitre ? "idee-titre-erreur" : undefined}
          autoComplete="off"
          className={champ}
        />
        {erreurTitre && (
          <p id="idee-titre-erreur" className="m-0 text-sm font-bold text-red-700">
            Donne un titre à l'idée.
          </p>
        )}
      </div>

      <div className="flex flex-col gap-1">
        <label htmlFor="idee-categorie" className={etiquette}>
          Catégorie
        </label>
        <input id="idee-categorie" list="idee-categories" value={categorie} onChange={(e) => setCategorie(e.target.value)} autoComplete="off" className={champ} />
        <datalist id="idee-categories">
          {d.categories.map((c) => (
            <option key={c} value={c} />
          ))}
        </datalist>
      </div>

      <div className="flex flex-col gap-1">
        <label htmlFor="idee-tags" className={etiquette}>
          Tags
        </label>
        <input id="idee-tags" value={tags} onChange={(e) => setTags(e.target.value)} aria-describedby="idee-tags-aide" placeholder="printemps, verger" autoComplete="off" className={champ} />
        <p id="idee-tags-aide" className={aide}>
          Sépare les tags par des virgules.
        </p>
      </div>

      <div className="flex flex-col gap-1">
        <span id="idee-notes-label" className={etiquette}>
          Notes
        </span>
        {editables ? (
          <div className="rounded-xl border border-loam-900/20 bg-white">
            <EditeurRiche
              id="idee-notes"
              label="Notes"
              labelledBy="idee-notes-label"
              initial={idee?.notes_source_html ?? ""}
              televerser={(f) => envoyerFichier(f, { hubId: null })}
              avance
              onChange={(html) => {
                notes.current = html;
              }}
            />
          </div>
        ) : (
          <>
            <div
              role="group"
              aria-labelledby="idee-notes-label"
              className="break-words rounded-xl border border-loam-900/10 bg-loam-50/60 px-3 py-2 text-[15px] text-loam-900"
              dangerouslySetInnerHTML={{ __html: assainir(idee?.notes ?? "", true) }}
            />
            <p className={aide}>Ces notes portent un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.</p>
          </>
        )}
      </div>

      <div className="flex flex-wrap items-center gap-3 border-t border-loam-900/10 pt-4">
        <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {enregistrer.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to="/academy/idees" className={`inline-flex min-h-11 items-center text-[15px] text-loam-700 underline ${focus}`}>
          Annuler
        </Link>
        <p role="status" className="sr-only">
          {enregistrer.isPending ? "Enregistrement de l'idée…" : ""}
        </p>
      </div>
    </form>
  );
}
