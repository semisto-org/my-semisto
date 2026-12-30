import { useEffect, useRef, useState } from "react";
import { Link, useLocation } from "react-router";
import { ApiError } from "../../api/client";
import { euros, useCatalogue, type CatalogueType } from "../../api/academyTypes";
import { useMe } from "../../api/me";
import { createButton as createButtonClass } from "./AcademyLayout";
import { BookedAccess, button as buttonClass, card as cardClass, LoadingError, focus, AppLink, AcademyTabs } from "./Header";

// Le catalogue des types d'activité de l'Academy, d'après l'écran v1
// `/academio/types` et la maquette v2 « AcademyCatalogue » : une ligne par type
// (pastille, nom, description), son prix de base et son acompte, son workflow,
// ses sessions à venir. Le nom ouvre la fiche du type (v2), le workflow sa
// page (v2), les sessions à venir la page de l'activité (v2), « Ajouter un
// type d'activité » son formulaire (v2).

const plural = (n: number, a: string, several: string) => `${n} ${n > 1 ? several : a}`;

export function Types() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const catalogue = useCatalogue(lens === true);
  const title = useRef<HTMLHeadingElement>(null);
  // Après une suppression, la fiche revient ici avec son annonce : le focus
  // va au titre, jamais au corps de la page.
  const { state } = useLocation() as { state: { annonce?: string } | null };
  const announcement = state?.annonce;
  const [says, setSays] = useState("");
  const ready = catalogue.data !== undefined;
  useEffect(() => {
    if (!announcement || !ready) return;
    // Posée après coup dans une zone déjà là : les lecteurs d'écran l'annoncent.
    setSays(announcement);
    title.current?.focus();
  }, [announcement, ready]);

  const refuse = lens === false || (catalogue.error instanceof ApiError && catalogue.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none">
          Academy
        </h1>
        {catalogue.data && (
          <AppLink url={catalogue.data.actions.ajouter_type} className={createButtonClass}>
            <span aria-hidden="true">+</span>Nouveau type d'activité
          </AppLink>
        )}
      </header>

      <p role="status" className="m-0">
        {says}
      </p>

      {refuse ? (
        <BookedAccess />
      ) : catalogue.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des types d'activité…
        </p>
      ) : catalogue.isError ? (
        <LoadingError quoi="les types d'activité" retry={() => void catalogue.refetch().then(() => title.current?.focus())} />
      ) : (
        <>
          <AcademyTabs onglets={catalogue.data.onglets} under={catalogue.data.sous_onglets} />
          <section aria-labelledby="catalogue-titre" className={`${cardClass} p-4 sm:p-6`}>
            <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
              <h2 id="catalogue-titre" className="m-0 text-xl font-black text-encre">
                Types d'activité
              </h2>
              <span className="text-sm text-texte-discret">{plural(catalogue.data.types.length, "type", "types")}</span>
            </div>
            {catalogue.data.types.length === 0 ? (
              <div className="mt-4">
                <h3 className="m-0 text-lg font-bold text-encre">Aucun type d'activité</h3>
                <p className="mb-3 mt-1 text-encre-douce">Ajoute les types d'activité pour classer et colorer tes formations.</p>
                <AppLink url={catalogue.data.actions.ajouter_type} className={`${buttonClass} bg-encre text-white`}>
                  Ajouter un type d'activité
                </AppLink>
              </div>
            ) : (
              <>
                <div aria-hidden="true" className="mt-4 hidden grid-cols-[minmax(0,2.4fr)_7rem_6rem_minmax(0,1.3fr)_9rem] gap-4 border-b border-encre/10 px-2 pb-2 text-xs font-bold text-texte-discret lg:grid">
                  <span>Activité</span>
                  <span className="text-right">Prix de base</span>
                  <span className="text-right">Acompte</span>
                  <span>Workflow</span>
                  <span className="text-right">À venir</span>
                </div>
                <ul className="m-0 list-none p-0">
                  {catalogue.data.types.map((t) => (
                    <RowType key={t.id} type={t} />
                  ))}
                </ul>
              </>
            )}
          </section>
        </>
      )}
    </div>
  );
}

function RowType({ type }: { type: CatalogueType }) {
  const price = euros(type.prix_base?.prix_cents);
  const deposit = euros(type.prix_base?.acompte_cents);
  return (
    <li
      data-testid="type"
      className="grid grid-cols-1 gap-x-4 gap-y-1 border-b border-encre/10 px-2 py-3 last:border-0 lg:grid-cols-[minmax(0,2.4fr)_7rem_6rem_minmax(0,1.3fr)_9rem] lg:items-center"
    >
      <div className="min-w-0">
        <Link to={`/academy/types/${type.id}`} className={`inline-flex min-h-11 items-center gap-2 break-words font-bold text-encre underline-offset-2 hover:underline ${focus}`}>
          <span aria-hidden="true" className="inline-block h-3 w-3 flex-none rounded-full ring-1 ring-inset ring-encre/15" style={{ background: type.couleur }} />
          {type.nom}
        </Link>
        {type.description && <p className="m-0 break-words text-sm text-texte-discret">{type.description}</p>}
        <p className="m-0 text-sm text-texte-discret">{type.resume}</p>
      </div>
      <p className="m-0 text-sm tabular-nums lg:text-right">
        <span className="lg:sr-only">Prix de base : </span>
        {price ?? <span className="text-texte-discret">à fixer</span>}
      </p>
      <p className="m-0 text-sm tabular-nums lg:text-right">
        <span className="lg:sr-only">Acompte : </span>
        {deposit ?? <span className="text-texte-discret">aucun</span>}
      </p>
      <div className="min-w-0">
        <Link
          to={`/academy/types/${type.id}/workflow`}
          className={`inline-flex min-h-11 items-center rounded-full px-1 text-sm font-semibold text-prune underline ${focus}`}
        >
          {type.etapes > 0 ? `Workflow, ${plural(type.etapes, "étape", "étapes")}` : "Workflow à définir"}
          <span className="sr-only">{`, ${type.nom}`}</span>
        </Link>
      </div>
      <p className="m-0 text-sm lg:text-right">
        <AppLink url={type.url_activite} className={`inline-flex min-h-11 items-center tabular-nums text-encre underline ${focus}`}>
          {plural(type.a_venir, "session à venir", "sessions à venir")}
          <span className="sr-only">{`, ${type.nom}`}</span>
        </AppLink>
      </p>
    </li>
  );
}
