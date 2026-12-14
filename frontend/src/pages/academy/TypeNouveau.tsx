import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useNouveauType } from "../../api/academyTypes";
import { useMe } from "../../api/me";
import { ACCENT, AccesReserve, Ariane, ErreurChargement } from "./Entete";
import { Formulaire } from "./TypeFiche";

// « Ajouter un type d'activité », d'après l'écran v1 `/academio/types/new` : le
// formulaire complet du gabarit (le même que la fiche), vide, la première
// couleur libre déjà choisie. « Créer le type d'activité » l'enregistre
// (POST /academio/types) puis, comme en v1 (`redirect_to
// academio_activity_path(type)`, flash « Type d'activité ajouté. »), ouvre la
// page de l'activité du type, d'où l'on organise sa première session.
export function TypeNouveau() {
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const nouveau = useNouveauType(lentille === true);
  const navigate = useNavigate();
  const refuse = lentille === false || (nouveau.error instanceof ApiError && nouveau.error.status === 403);

  return (
    <div className="flex max-w-[1280px] flex-col gap-6">
      <Ariane
        miettes={[
          { libelle: "Academy", vers: "/academy" },
          { libelle: "Types d'activité", vers: "/academy/types" },
          { libelle: "Ajouter un type d'activité" },
        ]}
      />
      <h1 className="m-0 break-words text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight" style={{ color: ACCENT }}>
        Ajouter un type d'activité
      </h1>
      {refuse ? (
        <AccesReserve />
      ) : nouveau.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      ) : nouveau.isError ? (
        <ErreurChargement quoi="le formulaire" reessayer={() => void nouveau.refetch()} />
      ) : (
        <Formulaire
          fiche={{ ...nouveau.data, liens: {} }}
          onCree={(id) =>
            navigate(nouveau.data.liens.activite.replace(":id", String(id)).replace(/^\/app/, ""), { state: { annonce: "Type d'activité ajouté." } })
          }
        />
      )}
    </div>
  );
}
