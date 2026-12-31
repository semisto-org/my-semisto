import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useNewType } from "../../api/academyTypes";
import { useMe } from "../../api/me";
import { BookedAccess, Ariane, LoadingError } from "./Header";
import { Form } from "./TypePage";

// « Ajouter un type d'activité », d'après l'écran v1 `/academio/types/new` : le
// formulaire complet du gabarit (le même que la fiche), vide, la première
// couleur libre déjà choisie. « Créer le type d'activité » l'enregistre
// (POST /academio/types) puis, comme en v1 (`redirect_to
// academio_activity_path(type)`, flash « Type d'activité ajouté. »), ouvre la
// page de l'activité du type, d'où l'on organise sa première session.
export function NewType() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const fresh = useNewType(lens === true);
  const navigate = useNavigate();
  const refuse = lens === false || (fresh.error instanceof ApiError && fresh.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <Ariane
        breadcrumbs={[
          { label: "Academy", to: "/academy" },
          { label: "Types d'activité", to: "/academy/types" },
          { label: "Ajouter un type d'activité" },
        ]}
      />
      <h1 className="m-0 break-words text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight">
        Ajouter un type d'activité
      </h1>
      {refuse ? (
        <BookedAccess />
      ) : fresh.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      ) : fresh.isError ? (
        <LoadingError what="le formulaire" retry={() => void fresh.refetch()} />
      ) : (
        <Form
          record_sheet={{ ...fresh.data, links: {} }}
          onCreated={(id) =>
            navigate(fresh.data.links.activity.replace(":id", String(id)).replace(/^\/app/, ""), { state: { announcement: "Type d'activité ajouté." } })
          }
        />
      )}
    </div>
  );
}
