import { useState } from "react";
import { readableSize } from "../../api/directUpload";
import { useLibraryTrash, usePurgeItems, useRenderItems, type DiscardedItem } from "../../api/library";
import { Button } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { ConfirmationModal } from "../../ui/ConfirmationModal";
import { PageHeader } from "../../ui/PageHeader";
import { Skeleton } from "../../ui/Feedback";
import { LibraryTree } from "./LibraryTree";
import { YellowFolder, Badge, whenReadable } from "./Library";

// La corbeille de la Bibliothèque (comme celle des Documents de Claudy) : ce qui
// a été jeté se restaure dans son dossier, ou se supprime pour de bon. Sans
// geste, tout part d'office au bout de 30 jours.

export function LibraryTrash() {
  const { data, isLoading, error } = useLibraryTrash();
  const render = useRenderItems();
  const purge = usePurgeItems();
  const [confirm, setConfirm] = useState<{ ids: number[]; nom: string } | "tout" | null>(null);
  const [review, setReview] = useState<string | null>(null);

  const restore = (item: DiscardedItem) =>
    render.mutate([ item.id ], {
      onSuccess: () => setReview(`« ${item.title} » est revenu dans « ${item.folder?.title ?? "son dossier"} ».`),
      onError: () => setReview("La restauration n'a pas pu être faite. Réessaie."),
    });

  const remove = () => {
    if (!confirm) return;
    const what = confirm === "tout" ? { all: true as const } : { ids: confirm.ids };
    purge.mutate(what, {
      onSuccess: (r) => {
        setConfirm(null);
        setReview(r.purged.length === 1 ? "1 élément supprimé définitivement." : `${r.purged.length} éléments supprimés définitivement.`);
      },
      onError: () => {
        setConfirm(null);
        setReview("La suppression n'a pas pu être faite. Réessaie.");
      },
    });
  };

  return (
    <div className="max-w-page pb-10">
      <div className="mb-sections">
        <PageHeader
          title="Corbeille"
          breadcrumb={[ { libelle: "Bibliothèque", to: "/library" }, { libelle: "Corbeille" } ]}
          lead={`${data && data.length > 0 ? `${data.length === 1 ? "1 élément" : `${data.length} éléments`}. ` : ""}Chaque élément y reste 30 jours, puis il part pour de bon, sauf si tu le restaures.`}
          actions={
            data && data.length > 0 ? (
              <Button variant="danger" onClick={() => setConfirm("tout")} icon={<Icon name="trash" size={15} />}>
                Vider la corbeille
              </Button>
            ) : undefined
          }
        />
      </div>

      <div className="flex flex-col gap-6 md:flex-row md:items-start">
        <LibraryTree currentId={null} corbeille />
        <section className="min-w-0 flex-1">
      {review && (
        <p role="status" className="mb-4 rounded-xl bg-tuile-lavande px-4 py-3 text-sm font-semibold text-encre">
          {review}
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
              {item.type === "vault" ? <YellowFolder /> : <Badge item={item} />}
              <span className="min-w-0 flex-1">
                <span className="block truncate font-black text-encre">{item.title}</span>
                <span className="block truncate text-sm text-texte-discret">
                  {[
                    item.type === "vault" ? "Dossier, avec ce qu'il contient" : item.file?.byte_size != null ? readableSize(item.file.byte_size) : null,
                    item.trashed_at ? `jeté ${whenReadable(item.trashed_at)}` : null,
                    item.folder ? `était dans ${[ ...item.folder.path.slice(1), item.folder.title ].join(" › ") || item.folder.title}` : null,
                  ]
                    .filter(Boolean)
                    .join(" · ")}
                </span>
              </span>
              <Button onClick={() => restore(item)} disabled={render.isPending} icon={<Icon name="restore" size={15} />}>
                Restaurer
              </Button>
              <Button variant="danger" onClick={() => setConfirm({ ids: [ item.id ], nom: item.title })}>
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

      {confirm && (
        <ConfirmationModal
          titre={confirm === "tout" ? "Vider la corbeille ?" : `Supprimer « ${confirm.nom} » définitivement ?`}
          libelle={confirm === "tout" ? "Vider la corbeille" : "Supprimer définitivement"}
          danger
          envoi={purge.isPending}
          onConfirm={remove}
          onCancel={() => setConfirm(null)}
        >
          <p className="m-0">
            {confirm === "tout"
              ? `Les ${data?.length ?? 0} éléments de la corbeille partent pour de bon, avec ce que contiennent les dossiers. Personne ne pourra les récupérer.`
              : "Il part pour de bon, avec ce qu'il contient s'il s'agit d'un dossier. Personne ne pourra le récupérer."}
          </p>
        </ConfirmationModal>
      )}
    </div>
  );
}
