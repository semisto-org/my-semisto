import { useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useFormulaireCrm } from "../../api/contacts";
import { bouton } from "../academy/annuaire/Cadre";
import { Formulaire } from "../academy/contacts/Nouveau";
import { AccesReserveContacts, ArianeContacts, MessageContacts, useLentilleContacts } from "./Commun";

// v2 (C2) : « Nouveau contact » et « Modifier le contact » dans la lentille
// Contacts, d'après les écrans v1 `/contacto/contacts/new` et `/:id/edit`
// (`contacts/_form`) : le formulaire de l'Academy, écrit par l'API de la
// lentille Contacts (sans étiquette posée d'office), les notes dans l'éditeur
// riche dès la création. Enregistrer ouvre la fiche, qui annonce le résultat.

export function NouveauContact() {
  const [params] = useSearchParams();
  const kind = params.get("kind") === "organisation" ? "organisation" : null;
  return <Page id={null} kind={kind} />;
}

export function ModifierContact() {
  return <Page id={Number(useParams().id)} kind={null} />;
}

function Page({ id, kind }: { id: number | null; kind: string | null }) {
  const lentille = useLentilleContacts();
  const requete = useFormulaireCrm(id, kind, lentille === true);
  const d = requete.data;
  const edition = id !== null;
  const refuse = lentille === false || (requete.error instanceof ApiError && requete.error.status === 403);
  const absent = edition && (!Number.isInteger(id) || id <= 0 || (requete.error instanceof ApiError && requete.error.status === 404));
  const titre = d?.titre ?? (edition ? "Modifier le contact" : "Nouveau contact");
  // Modifier : Contacts › Léa EXEMPLE › Modifier le contact.
  const etapes = edition && d ? [d.retour] : [];

  return (
    <div className="flex min-w-0 max-w-[1080px] flex-col gap-6">
      <ArianeContacts etapes={etapes} courant={titre} />
      {refuse ? (
        <AccesReserveContacts />
      ) : absent ? (
        <MessageContacts titre="Contact introuvable">Ce contact n'existe pas, ou plus, dans ce hub.</MessageContacts>
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement du formulaire…
        </p>
      ) : requete.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void requete.refetch()} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <>
          <h1 className="m-0 text-[clamp(1.8rem,6vw,2.6rem)] font-black leading-tight text-loam-900">{d.titre}</h1>
          <Formulaire key={`${d.contact_id ?? "nouveau"}-${d.valeurs.kind}`} d={d} lentille="contacts" />
        </>
      ) : null}
    </div>
  );
}
