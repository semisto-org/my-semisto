import { useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useCrmForm } from "../../api/contacts";
import { button as buttonClass } from "../academy/directory/Layout";
import { Form } from "../academy/contacts/NewContact";
import { ContactBookedAccess, ArianeContacts, MessageContacts, useContactLens } from "./Shared";

// v2 (C2) : « Nouveau contact » et « Modifier le contact » dans la lentille
// Contacts, d'après les écrans v1 `/contacto/contacts/new` et `/:id/edit`
// (`contacts/_form`) : le formulaire de l'Academy, écrit par l'API de la
// lentille Contacts (sans étiquette posée d'office), les notes dans l'éditeur
// riche dès la création. Enregistrer ouvre la fiche, qui annonce le résultat.

export function NewContact() {
  const [params] = useSearchParams();
  const kind = params.get("kind") === "organisation" ? "organisation" : null;
  return <Page id={null} kind={kind} />;
}

export function EditContact() {
  return <Page id={Number(useParams().id)} kind={null} />;
}

function Page({ id, kind }: { id: number | null; kind: string | null }) {
  const lens = useContactLens();
  const query = useCrmForm(id, kind, lens === true);
  const d = query.data;
  const editing = id !== null;
  const refuse = lens === false || (query.error instanceof ApiError && query.error.status === 403);
  const absent = editing && (!Number.isInteger(id) || id <= 0 || (query.error instanceof ApiError && query.error.status === 404));
  const title = d?.title ?? (editing ? "Modifier le contact" : "Nouveau contact");
  // Modifier : Contacts › Léa EXEMPLE › Modifier le contact.
  const steps = editing && d ? [d.return_to] : [];

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <ArianeContacts steps={steps} current={title} />
      {refuse ? (
        <ContactBookedAccess />
      ) : absent ? (
        <MessageContacts title="Contact introuvable">Ce contact n'existe pas, ou plus, dans ce hub.</MessageContacts>
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      ) : query.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void query.refetch()} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <>
          <h1 className="m-0 text-[clamp(1.8rem,6vw,2.6rem)] font-black leading-tight text-encre">{d.title}</h1>
          <Form key={`${d.contact_id ?? "nouveau"}-${d.field_values.kind}`} d={d} lens="contacts" />
        </>
      ) : null}
    </div>
  );
}
