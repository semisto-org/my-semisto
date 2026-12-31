import { useRef } from "react";
import { useNavigate } from "react-router";
import { useNotebooks, usePropose } from "../../api/notebooks";
import { initialFailure } from "../../ui/Failure";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { ClosedNotebooks, card as cardClass, NotebookTitle } from "./notebooksShared";
import { TopicForm } from "./TopicForm";

// Proposer un carnet, d'après l'écran My Semisto (my_semisto/notebook_proposals/new) :
// un SUJET, avant d'écrire. Le comité de relecture le valide ; le document
// s'envoie ensuite depuis « Mes propositions ». Envoyé, on revient aux carnets
// avec la phrase de la v1.

export function ProposeNotebook() {
  const query = useNotebooks();
  const propose = usePropose();
  const navigate = useNavigate();
  const title = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(query.data ? "formulaire" : initialFailure(query) ? "erreur" : null, title);

  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-4 pb-10" data-testid="notebook-proposer">
      <NotebookTitle
        title="Proposer un carnet"
        h1={title}
        intro="Tu as envie d'écrire un carnet ? Propose d'abord ton sujet, sans rien rédiger. Le comité de relecture le lit et te répond par email. Une fois le sujet validé, tu écris ton carnet et tu envoies ton document ici. Après relecture, il est mis en forme puis publié pour tous les membres. Tu en es l'auteur."
      />
      {query.data ? (
        <div className={cardClass}>
          <TopicForm
            hubs={query.data.hubs}
            testId="notebook-proposal-form"
            inProgress={propose.isPending}
            labels={{
              topic: "Le sujet",
              example: "Ex. Les champignons comestibles du jardin-forêt",
              descriptif: "Descriptif",
              help: "Ce que ton carnet raconterait : l'idée, le public, ce que le lecteur saura faire après.",
              button: "Proposer ce sujet",
            }}
            send_out={(body) =>
              propose.mutateAsync(body).then((r) => navigate("/member/notebooks", { state: { message: r.message } }))
            }
          />
        </div>
      ) : initialFailure(query) ? (
        <ClosedNotebooks query={query} what="le formulaire" />
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      )}
    </div>
  );
}
