import { useId, useRef, useState } from "react";
import { refusCarnet, type HubDuMembre } from "../../api/notebooks";
import { useAlertText } from "../../lib/announce";
import { EditeurDocument, type EditeurHandle } from "../messagerie/EditeurRiche";
import { champ, erreurDeChamp, pilulePleine, useFocusApresRendu } from "./carnetsCommun";

// Un sujet de carnet, à proposer (ProposerCarnet) ou à demander (SujetsDemandes),
// d'après les formulaires v1 (carnet_proposals/new, carnet_requests/index) :
// pour quel hub (quand le membre en a plusieurs), le sujet, son descriptif.
// Le premier hub est choisi d'avance, comme la v1. Un refus du serveur dit le
// champ fautif : le message le décrit et le focus y va.

type Corps = { hub_id: number | null; title: string; description: string };
type Champ = "hub" | "title" | "description";

export function FormulaireSujet({
  hubs,
  libelles,
  envoyer,
  enCours,
  testId,
}: {
  hubs: HubDuMembre[];
  libelles: { sujet: string; exemple: string; descriptif: string; aide: string; bouton: string };
  envoyer: (corps: Corps) => Promise<unknown>;
  enCours: boolean;
  testId: string;
}) {
  const id = useId();
  const [hub, setHub] = useState<number | null>(hubs[0]?.id ?? null);
  const [titre, setTitre] = useState("");
  const description = useRef("");
  const [erreurs, setErreurs] = useState<Partial<Record<Champ, string>>>({});
  const [alerte, setAlerte, cleAlerte] = useAlertText();
  const { refs, lier, focaliser } = useFocusApresRendu<"hub" | "title" | "alerte">();
  // Le descriptif refusé : le focus va dans l'éditeur lui-même (sa zone éditable).
  const editeur = useRef<EditeurHandle>(null);

  const soumettre = async () => {
    if (enCours) return;
    setAlerte(null);
    // Le sujet est requis : le dire tout de suite, sans aller-retour.
    if (!titre.trim()) {
      setErreurs({ title: "Indique le sujet." });
      refs.current.title?.focus();
      return;
    }
    if (hubs.length > 1 && hub === null) {
      setErreurs({ hub: "Choisis le hub de ce sujet." });
      refs.current.hub?.focus();
      return;
    }
    setErreurs({});
    try {
      await envoyer({ hub_id: hub, title: titre, description: description.current });
    } catch (e) {
      const refus = refusCarnet(e);
      const parChamp: Partial<Record<Champ, string>> = {};
      for (const [cle, message] of Object.entries(refus.champs)) {
        const c: Champ | null = cle === "title" ? "title" : cle === "hub" || cle === "base" ? "hub" : cle === "description" ? "description" : null;
        if (c) parChamp[c] = message;
      }
      // Un hub où l'on n'adhère pas (`base`) sans sélecteur visible : l'alerte le dit.
      if (parChamp.hub && hubs.length <= 1) delete parChamp.hub;
      const premier = (["hub", "title", "description"] as const).find((c) => parChamp[c]);
      setErreurs(parChamp);
      if (premier === "description") {
        editeur.current?.focus();
      } else if (premier) {
        refs.current[premier]?.focus();
      } else {
        setAlerte(refus.message);
        focaliser("alerte");
      }
    }
  };

  const message = (c: Champ) =>
    erreurs[c] ? (
      <p id={`${id}-${c}-erreur`} className={erreurDeChamp}>
        {erreurs[c]}
      </p>
    ) : null;

  return (
    <form
      noValidate
      className="flex flex-col gap-5"
      data-testid={testId}
      onSubmit={(e) => {
        e.preventDefault();
        void soumettre();
      }}
    >
      {alerte && (
        <p key={cleAlerte} ref={lier("alerte")} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur focus:outline-none">
          {alerte}
        </p>
      )}
      {hubs.length > 1 && (
        <div>
          <label htmlFor={`${id}-hub`} className="mb-1 block text-sm font-semibold text-encre">
            Pour
          </label>
          <select
            id={`${id}-hub`}
            ref={lier("hub")}
            className={champ}
            value={hub ?? ""}
            aria-invalid={erreurs.hub ? true : undefined}
            aria-describedby={erreurs.hub ? `${id}-hub-erreur` : undefined}
            onChange={(e) => setHub(e.target.value ? Number(e.target.value) : null)}
          >
            {hubs.map((h) => (
              <option key={h.id} value={h.id}>
                {h.nom}
              </option>
            ))}
          </select>
          {message("hub")}
        </div>
      )}
      <div>
        <label htmlFor={`${id}-titre`} className="mb-1 block text-sm font-semibold text-encre">
          {libelles.sujet}
        </label>
        <input
          id={`${id}-titre`}
          ref={lier("title")}
          className={champ}
          value={titre}
          maxLength={200}
          required
          placeholder={libelles.exemple}
          aria-invalid={erreurs.title ? true : undefined}
          aria-describedby={erreurs.title ? `${id}-title-erreur` : undefined}
          onChange={(e) => setTitre(e.target.value)}
        />
        {message("title")}
      </div>
      <div>
        <p id={`${id}-descriptif`} className="m-0 mb-1 text-sm font-semibold text-encre">
          {libelles.descriptif}
        </p>
        <div>
          <EditeurDocument
            ref={editeur}
            id={`${id}-description`}
            label={libelles.descriptif}
            labelledBy={`${id}-descriptif`}
            describedBy={`${id}-aide${erreurs.description ? ` ${id}-description-erreur` : ""}`}
            invalid={!!erreurs.description}
            initial=""
            onChange={(html) => {
              description.current = html;
            }}
          />
        </div>
        <p id={`${id}-aide`} className="m-0 mt-1 text-xs text-texte-discret">
          {libelles.aide}
        </p>
        {message("description")}
      </div>
      <div>
        <button type="submit" aria-disabled={enCours || undefined} className={pilulePleine}>
          {enCours ? "Envoi en cours…" : libelles.bouton}
        </button>
      </div>
    </form>
  );
}
