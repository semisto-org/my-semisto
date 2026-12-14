import { useRef } from "react";
import { useNavigate } from "react-router";
import { useCarnets, useProposer } from "../../api/notebooks";
import { echecInitial } from "../../ui/Echec";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { CarnetsFermes, carte, RetourAuxCarnets, TitreDeCarnets } from "./carnetsCommun";
import { FormulaireSujet } from "./FormulaireSujet";

// Proposer un carnet, d'après l'écran My Semisto (my_semisto/carnet_proposals/new) :
// un SUJET, avant d'écrire. Le comité de relecture le valide ; le document
// s'envoie ensuite depuis « Mes propositions ». Envoyé, on revient aux carnets
// avec la phrase de la v1.

export function ProposerCarnet() {
  const requete = useCarnets();
  const proposer = useProposer();
  const naviguer = useNavigate();
  const titre = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(requete.data ? "formulaire" : echecInitial(requete) ? "erreur" : null, titre);

  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-4 pb-10" data-testid="carnet-proposer">
      <RetourAuxCarnets />
      <TitreDeCarnets
        titre="Proposer un carnet"
        h1={titre}
        intro="Tu as envie d'écrire un carnet ? Propose d'abord ton sujet, sans rien rédiger. Le comité de relecture le lit et te répond par email. Une fois le sujet validé, tu écris ton carnet et tu envoies ton document ici. Après relecture, il est mis en forme puis publié pour tous les membres. Tu en es l'auteur."
      />
      {requete.data ? (
        <div className={carte}>
          <FormulaireSujet
            hubs={requete.data.hubs}
            testId="carnet-proposal-form"
            enCours={proposer.isPending}
            libelles={{
              sujet: "Le sujet",
              exemple: "Ex. Les champignons comestibles du jardin-forêt",
              descriptif: "Descriptif",
              aide: "Ce que ton carnet raconterait : l'idée, le public, ce que le lecteur saura faire après.",
              bouton: "Proposer ce sujet",
            }}
            envoyer={(corps) =>
              proposer.mutateAsync(corps).then((r) => naviguer("/member/notebooks", { state: { message: r.message } }))
            }
          />
        </div>
      ) : echecInitial(requete) ? (
        <CarnetsFermes requete={requete} quoi="le formulaire" />
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      )}
    </div>
  );
}
