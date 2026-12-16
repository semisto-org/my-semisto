import { useState } from "react";
import { tailleLisible } from "../../api/envoiDirect";
import { useCorbeilleBibliotheque, usePurgerElements, useRendreElements, type ElementJete } from "../../api/bibliotheque";
import { Button } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { ModaleConfirmation } from "../../ui/ModaleConfirmation";
import { PageHeader } from "../../ui/PageHeader";
import { Skeleton } from "../../ui/Retours";
import { ArbreBibliotheque } from "./ArbreBibliotheque";
import { DossierJaune, Pastille, quandLisible } from "./Bibliotheque";

// La corbeille de la Bibliothèque (comme celle des Documents de Claudy) : ce qui
// a été jeté se restaure dans son dossier, ou se supprime pour de bon. Sans
// geste, tout part d'office au bout de 30 jours.

export function CorbeilleBibliotheque() {
  const { data, isLoading, error } = useCorbeilleBibliotheque();
  const rendre = useRendreElements();
  const purger = usePurgerElements();
  const [confirmer, setConfirmer] = useState<{ ids: number[]; nom: string } | "tout" | null>(null);
  const [avis, setAvis] = useState<string | null>(null);

  const restaurer = (item: ElementJete) =>
    rendre.mutate([ item.id ], {
      onSuccess: () => setAvis(`« ${item.title} » est revenu dans « ${item.folder?.title ?? "son dossier"} ».`),
      onError: () => setAvis("La restauration n'a pas pu être faite. Réessaie."),
    });

  const supprimer = () => {
    if (!confirmer) return;
    const quoi = confirmer === "tout" ? { all: true as const } : { ids: confirmer.ids };
    purger.mutate(quoi, {
      onSuccess: (r) => {
        setConfirmer(null);
        setAvis(r.purged.length === 1 ? "1 élément supprimé définitivement." : `${r.purged.length} éléments supprimés définitivement.`);
      },
      onError: () => {
        setConfirmer(null);
        setAvis("La suppression n'a pas pu être faite. Réessaie.");
      },
    });
  };

  return (
    <div className="max-w-page pb-10">
      <div className="mb-sections">
        <PageHeader
          title="Corbeille"
          breadcrumb={[ { libelle: "Bibliothèque", to: "/bibliotheque" }, { libelle: "Corbeille" } ]}
          lead={`${data && data.length > 0 ? `${data.length === 1 ? "1 élément" : `${data.length} éléments`}. ` : ""}Chaque élément y reste 30 jours, puis il part pour de bon, sauf si tu le restaures.`}
          actions={
            data && data.length > 0 ? (
              <Button variant="danger" onClick={() => setConfirmer("tout")} icone={<Icon name="corbeille" size={15} />}>
                Vider la corbeille
              </Button>
            ) : undefined
          }
        />
      </div>

      <div className="flex flex-col gap-6 md:flex-row md:items-start">
        <ArbreBibliotheque courantId={null} corbeille />
        <section className="min-w-0 flex-1">
      {avis && (
        <p role="status" className="mb-4 rounded-xl bg-tuile-lavande px-4 py-3 text-sm font-semibold text-encre">
          {avis}
        </p>
      )}

      {isLoading ? (
        <Skeleton label="Chargement de la corbeille" lignes={4} />
      ) : error ? (
        <p className="m-0 text-encre">La corbeille n'a pas pu être lue.</p>
      ) : !data || data.length === 0 ? (
        <p className="rounded-2xl border border-dashed border-encre/20 bg-fond-vide p-8 text-center text-texte-discret">La corbeille est vide.</p>
      ) : (
        <ul className="m-0 list-none overflow-hidden rounded-2xl border border-encre/10 bg-white p-0">
          {data.map((item) => (
            <li key={item.id} className="flex flex-wrap items-center gap-3 border-t border-encre/10 px-4 py-3 first:border-t-0">
              {item.type === "vault" ? <DossierJaune /> : <Pastille item={item} />}
              <span className="min-w-0 flex-1">
                <span className="block truncate font-black text-encre">{item.title}</span>
                <span className="block truncate text-sm text-texte-discret">
                  {[
                    item.type === "vault" ? "Dossier, avec ce qu'il contient" : item.file?.byte_size != null ? tailleLisible(item.file.byte_size) : null,
                    item.trashed_at ? `jeté ${quandLisible(item.trashed_at)}` : null,
                    item.folder ? `était dans ${[ ...item.folder.path.slice(1), item.folder.title ].join(" › ") || item.folder.title}` : null,
                  ]
                    .filter(Boolean)
                    .join(" · ")}
                </span>
              </span>
              <Button onClick={() => restaurer(item)} disabled={rendre.isPending} icone={<Icon name="restaurer" size={15} />}>
                Restaurer
              </Button>
              <Button variant="danger" onClick={() => setConfirmer({ ids: [ item.id ], nom: item.title })}>
                Supprimer définitivement
              </Button>
            </li>
          ))}
        </ul>
      )}

      {data && data.length > 0 && (
        <p className="m-0 mt-3 text-sm text-texte-discret">Restaurer remet l'élément à sa place d'origine (ou à la racine si son dossier n'existe plus).</p>
      )}
        </section>
      </div>

      {confirmer && (
        <ModaleConfirmation
          titre={confirmer === "tout" ? "Vider la corbeille ?" : `Supprimer « ${confirmer.nom} » définitivement ?`}
          libelle={confirmer === "tout" ? "Vider la corbeille" : "Supprimer définitivement"}
          danger
          envoi={purger.isPending}
          onConfirmer={supprimer}
          onAnnuler={() => setConfirmer(null)}
        >
          <p className="m-0">
            {confirmer === "tout"
              ? `Les ${data?.length ?? 0} éléments de la corbeille partent pour de bon, avec ce que contiennent les dossiers. Personne ne pourra les récupérer.`
              : "Il part pour de bon, avec ce qu'il contient s'il s'agit d'un dossier. Personne ne pourra le récupérer."}
          </p>
        </ModaleConfirmation>
      )}
    </div>
  );
}
