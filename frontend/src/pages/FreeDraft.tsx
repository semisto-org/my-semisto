import { useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import { sendFile } from "../api/directUpload";
import { useFullDraft, useSaveDraft } from "../api/freeDraft";
import { useMyDrafts, useDeleteDraft } from "../api/myDrafts";
import { useMyProjects } from "../api/myProjects";
import { RichText } from "../components/RichText";
import { ConfirmationOnline } from "../ui/InlineConfirmation";
import { Failure, initialFailure } from "../ui/Failure";
import { Breadcrumb } from "../ui/Navigation";
import { SearchableList } from "../ui/SearchableList";
import { Body, TitleField, button as buttonClass, secondaryButton as secondaryButtonClass, card as cardClass, focus, subtleLink as subtleLinkClass, serverRefusal, useAlert } from "./project/editing";
import { useFocusToArrival } from "./project/arrivalAnnouncement";
import type { EditorHandle } from "./messaging/RichEditor";
import { emptyBody } from "./messaging/rich";

// « Nouveau brouillon » et la reprise d'un brouillon sans destination (v1
// `drafts#index?ancienne=1`, `drafts#edit`) : un titre et un texte riche (fichiers
// joints compris), gardés pour plus tard. Un brouillon sans destination ne se
// publie pas ici : on choisit un projet (liste avec recherche) et on le reprend
// dans le composeur de ses messages, qui lui donne ce tableau.

export function FreeDraft() {
  const { id } = useParams();
  const [params] = useSearchParams();
  const draftId = id ? Number(id) : null;
  const h1 = useRef<HTMLHeadingElement>(null);
  const hubRequest = Number(params.get("hub")) || null;
  const list = useMyDrafts();
  // Sans `?hub=`, le hub est celui de la ligne du brouillon dans « Mes brouillons »
  // (tous hubs) : une personne de plusieurs hubs n'a pas de hub par défaut pour lui.
  const row = draftId === null ? undefined : list.data?.brouillons.find((b) => b.id === draftId);
  const readingHub = hubRequest ?? row?.hub_id ?? null;
  const query = useFullDraft(draftId, readingHub, hubRequest !== null || list.data !== undefined);
  useFocusToArrival(draftId === null ? (list.data ? "nouveau-brouillon" : null) : query.data ? `brouillon-${draftId}` : null, h1);

  const title = draftId === null ? "Nouveau brouillon" : "Reprendre le brouillon";
  const header = (
    <>
      <Breadcrumb items={[{ libelle: "Mes brouillons", to: "/drafts" }, { libelle: title }]} />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.6rem,5vw,2.4rem)] font-black leading-tight text-encre focus:outline-none">
        {title}
      </h1>
    </>
  );

  if (draftId !== null) {
    if (query.error instanceof ApiError && query.error.status === 404) {
      return (
        <div className="flex min-w-0 max-w-3xl flex-col gap-3">
          {header}
          <p className="m-0 text-encre-douce" data-testid="brouillon-introuvable">
            Ce brouillon est introuvable : il a peut-être déjà été publié ou supprimé.
          </p>
        </div>
      );
    }
    if (initialFailure(query)) return <Failure quoi="ce brouillon" query={query} testId="brouillon-echec" />;
    if (query.data && !query.data.editable_here) {
      return (
        <div className="flex min-w-0 max-w-3xl flex-col gap-3">
          {header}
          <div className={`${cardClass} flex flex-col gap-3`} data-testid="brouillon-lecture">
            <p id="brouillon-lecture-pourquoi" className="m-0 rounded-lg bg-fond-vide px-3 py-2 text-sm text-encre">
              Ce brouillon contient un élément que l'éditeur ne sait pas garder (une vidéo ou un cadre intégré) : tu le lis ici et il
              reste tel quel.
            </p>
            {query.data.title && <h2 className="m-0 text-lg font-bold text-encre">{query.data.title}</h2>}
            <RichText html={query.data.body} level={3} data-testid="brouillon-lecture-corps" />
          </div>
        </div>
      );
    }
    if (!query.data || !list.data) {
      return (
        <div className="flex min-w-0 max-w-3xl flex-col gap-3">
          {header}
          <p role="status" className="m-0 text-texte-discret">
            Chargement…
          </p>
        </div>
      );
    }
  } else if (!list.data) {
    return (
      <div className="flex min-w-0 max-w-3xl flex-col gap-3">
        {header}
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      </div>
    );
  }

  const hubs = list.data!.hubs;
  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-4">
      {header}
      <Form
        // Le formulaire part du brouillon tel qu'il était à l'ouverture.
        key={query.data?.id ?? "nouveau"}
        draft={query.data ? { id: query.data.id, title: query.data.title ?? "", body: query.data.body, destination: query.data.destination } : null}
        hubs={hubs}
        // Un brouillon existant garde SON hub (celui qu'il porte) ; un nouveau demande le sien.
        hubInitial={query.data ? query.data.hub_id : (hubRequest ?? (hubs.length === 1 ? hubs[0]!.id : null))}
      />
    </div>
  );
}

function Form({
  draft,
  hubs,
  hubInitial,
}: {
  draft: { id: number; title: string; body: string; destination: { project: string } | null } | null;
  hubs: { id: number; name: string }[];
  hubInitial: number | null;
}) {
  const ids = useId();
  const navigate = useNavigate();
  const save = useSaveDraft();
  const remove = useDeleteDraft();
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const [title, setTitle] = useState(draft?.title ?? "");
  const [hubId, setHubId] = useState<number | null>(hubInitial);
  const [bodyError, setBodyError] = useState<string | undefined>();
  const [hubError, setHubError] = useState<string | undefined>();
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const [confirm, setConfirm] = useState(false);
  const busy = save.isPending;
  const [initial] = useState(draft?.body ?? "");

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (busy) return;
    const html = editor.current?.html() ?? initial;
    setAlert(null);
    setBodyError(undefined);
    setHubError(undefined);
    if (hubId === null) {
      setHubError("Choisis le hub de ce brouillon.");
      setNErrors((n) => n + 1);
      return document.getElementById(`${ids}-hub`)?.focus();
    }
    if (emptyBody(html)) {
      setBodyError("Écris ton brouillon avant de l'enregistrer.");
      setNErrors((n) => n + 1);
      return editor.current?.focus();
    }
    if (editor.current?.inProgress()) {
      return setAlert("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    }
    save.mutate(
      { id: draft?.id ?? null, hubId, title: title.trim(), body: html },
      {
        onSuccess: () => navigate("/drafts", { state: { annonce: "Brouillon enregistré." } }),
        onError: (err) => setAlert(serverRefusal(err, "Le brouillon n'a pas pu être enregistré. Ton texte est gardé.", "message")),
      },
    );
  };

  return (
    <form noValidate onSubmit={send} className={`${cardClass} flex flex-col gap-5`} data-testid="brouillon-libre">
      <p className="m-0 text-sm text-encre-douce">
        {draft
          ? "Ce brouillon n'a pas encore de projet. Enregistre tes corrections, puis choisis où le publier."
          : "Écris maintenant, choisis où le publier plus tard : ce brouillon n'a pas de destination."}
      </p>
      {hubs.length > 1 && !draft && (
        <div className="flex flex-col gap-1">
          <SearchableList
            etiquette="Hub du brouillon"
            visibleLabel="text-sm font-bold text-encre"
            inputId={`${ids}-hub`}
            options={[{ valeur: "", libelle: "Choisir un hub" }, ...hubs.map((h) => ({ valeur: String(h.id), libelle: h.name }))]}
            valeur={hubId === null ? "" : String(hubId)}
            onChoose={(v) => setHubId(v ? Number(v) : null)}
            invalid={Boolean(hubError)}
            describedBy={hubError ? `${ids}-hub-erreur` : undefined}
          />
          {hubError && (
            <p key={nErrors} id={`${ids}-hub-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
              {hubError}
            </p>
          )}
        </div>
      )}
      <TitleField ids={ids} titre={title} setTitle={setTitle} cle={nErrors} busy={busy} titleField={titleField} />
      <Body
        ids={ids}
        editor={editor}
        initial={initial}
        libelle="Texte du brouillon"
        erreur={bodyError}
        cle={nErrors}
        // Un nouveau brouillon n'a pas de hub tant qu'il n'est pas choisi : pas de téléversement avant.
        upload={hubId === null ? undefined : (f) => sendFile(f, { hubId })}
      />
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {busy ? "Enregistrement…" : "Enregistrer le brouillon"}
        </button>
        <Link to="/drafts" className={subtleLinkClass}>
          Annuler
        </Link>
        {draft && hubId !== null && !confirm && (
          <button type="button" onClick={() => setConfirm(true)} className={`${secondaryButtonClass} text-alerte`}>
            Supprimer
          </button>
        )}
      </div>
      {confirm && draft && hubId !== null && (
        <ConfirmationOnline
          texte="Supprimer ce brouillon ? Il disparaît pour de bon."
          libelle="Supprimer"
          danger
          namedByQuestion
          envoi={remove.isPending}
          onConfirm={() =>
            remove.mutate(
              { id: draft.id, hubId },
              {
                onSuccess: () => navigate("/drafts", { state: { annonce: "Brouillon supprimé." } }),
                onError: () => {
                  setConfirm(false);
                  setAlert("Le brouillon n'a pas pu être supprimé. Réessaie dans un instant.");
                },
              },
            )
          }
          onCancel={() => setConfirm(false)}
        />
      )}
      {alert && (
        <p key={nAlert} role="alert" className="m-0 text-sm font-bold text-alerte">
          {alert}
        </p>
      )}
      {draft && hubId !== null && <Destination draftId={draft.id} hubId={hubId} />}
    </form>
  );
}

// « Où le publier » : un projet du hub (liste avec recherche) où je peux écrire ;
// son composeur de messages reprend le brouillon et le range dans ce tableau.
function Destination({ draftId, hubId }: { draftId: number; hubId: number }) {
  const projects = useMyProjects("miens");
  const navigate = useNavigate();
  const [project, setProject] = useState("");
  const options = (projects.data?.projets ?? []).filter((p) => p.hub_id === hubId && !p.archived && !p.read_only);
  return (
    <section aria-labelledby="destination-titre" className="flex flex-col gap-2 border-t border-encre/10 pt-4" data-testid="brouillon-destination">
      <h2 id="destination-titre" className="m-0 text-lg font-bold text-encre">
        Où le publier
      </h2>
      <p className="m-0 text-sm text-encre-douce">Enregistre d'abord tes corrections ci-dessus. Le projet choisi rouvre ce brouillon dans son composeur de messages.</p>
      <SearchableList
        etiquette="Projet de destination"
        visibleLabel="text-sm font-bold text-encre"
        options={[{ valeur: "", libelle: "Choisir un projet" }, ...options.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
        valeur={project}
        onChoose={setProject}
      />
      <div>
        <button
          type="button"
          aria-disabled={!project || undefined}
          onClick={() => project && navigate(`/projects/${project}/messages/new?draft=${draftId}`)}
          className={`${secondaryButtonClass} ${focus}`}
        >
          Reprendre dans ce projet
        </button>
      </div>
    </section>
  );
}
