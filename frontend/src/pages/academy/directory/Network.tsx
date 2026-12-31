import { useEffect, useRef, useState } from "react";
import { useAddToNetwork, useDirectory, type OutsideDirectory, type Network as NetworkData } from "../../../api/academyDirectory";
import { SearchableList } from "../../../ui/SearchableList";
import { createButton as createButtonClass } from "../AcademyLayout";
import { button as buttonClass, Frame, card as cardClass, ContactCell, IndicatorCells, AppLink, tableRow as tableRowClass, Pagination, plural, Table, useLens, EmptyState } from "./Layout";
import { FilterBar, Search, useFilters } from "./Filters";

// Annuaire › Réseau Academy, d'après l'écran v1 `/academio/contacts` : les
// contacts du CRM du hub étiquetés « academy » (formateur·rices, lieux,
// partenaires), avec leurs étiquettes, membre de l'ASBL, dernière visite et
// nombre de commentaires. Une recherche cherche AUSSI dans les autres contacts
// du hub : « Ajouter à Academy » range la personne dans le Réseau sans créer de
// doublon. La fiche et la création d'un contact sont en React ; l'édition aussi.
export function Network() {
  const lens = useLens();
  const { params, set } = useFilters();
  const query = useDirectory("network", params, lens === true);

  return (
    <Frame
      subtab="directory"
      lens={lens}
      query={query}
      actions={(d) => (
        <AppLink url={d.actions.add} className={createButtonClass}>
          <span aria-hidden="true">+</span>Nouveau contact
        </AppLink>
      )}
    >
      {(d) => <Content d={d} set={set} loading={query.isPlaceholderData} />}
    </Frame>
  );
}

function Content({ d, set, loading }: { d: NetworkData; set: (key: string, value: string) => void; loading: boolean }) {
  const f = d.filters;
  const filter = Boolean(f.q || f.tag_id);
  const add = useAddToNetwork();
  const [announcement, setAnnouncement] = useState("");
  // La personne ajoutée, et la liste telle qu'elle était avant l'ajout : on
  // attend la liste relue pour y chercher la personne.
  const [added, setAdded] = useState<{ id: number; before: NetworkData } | null>(null);
  const status = useRef<HTMLParagraphElement>(null);

  // Après « Ajouter à Academy », le focus va sur la personne, désormais dans
  // la liste du Réseau (sinon sur l'annonce) : jamais perdu sur la page.
  useEffect(() => {
    if (added === null || loading || d === added.before) return;
    const link = document.querySelector<HTMLElement>(`[data-contact-id="${added.id}"] [data-testid=contact-nom]`);
    (link ?? status.current)?.focus();
    setAdded(null);
  }, [added, loading, d]);

  return (
    <>
      <FilterBar active={filter}>
        <Search onSearch={(q) => set("q", q)} testId="reseau-q" />
        <SearchableList
          label="Filtrer par étiquette"
          testId="reseau-etiquette"
          className="w-full sm:w-64"
          value={f.tag_id ? String(f.tag_id) : ""}
          options={[{ value: "", label: "Toutes les étiquettes" }, ...f.labels.map((t) => ({ value: String(t.id), label: t.name }))]}
          onChoose={(v) => set("tag_id", v)}
        />
      </FilterBar>

      <p role="status" className="m-0 text-sm text-texte-discret" aria-busy={loading} data-testid="reseau-compte">
        {plural(d.total, "contact", "contacts", "Aucun contact")}
      </p>
      <p ref={status} tabIndex={-1} role="status" className={`m-0 text-sm font-semibold text-ton-succes focus:outline-none ${announcement ? "" : "sr-only"}`} data-testid="reseau-annonce">
        {announcement}
      </p>

      {d.contacts.length > 0 ? (
        <>
          <Table
            name="Réseau Academy"
            testId="reseau-tableau"
            headers={[
              { label: "Contact" },
              { label: "Étiquettes" },
              { label: "Membre ASBL" },
              { label: "My Semisto" },
              { label: "Commentaires", right: true },
            ]}
          >
            {d.contacts.map((c) => (
              <tr key={c.contact.id} className={tableRowClass} data-testid="reseau-contact" data-contact-id={c.contact.id}>
                <ContactCell contact={c.contact} />
                <td className="px-3 py-2 align-top">
                  {c.labels.length > 0 ? (
                    <ul className="m-0 flex list-none flex-wrap gap-1 p-0">
                      {c.labels.map((e) => (
                        <li key={e} className="rounded-full bg-encre/5 px-2 py-0.5 text-xs text-encre-douce">
                          {e}
                        </li>
                      ))}
                    </ul>
                  ) : (
                    <span className="text-xs text-texte-discret">Aucune</span>
                  )}
                </td>
                <IndicatorCells member={c.asbl_member} visit={c.last_visit} />
                <td className={`whitespace-nowrap px-3 py-2 text-right align-top text-xs tabular-nums ${c.comments > 0 ? "font-semibold text-encre" : "text-texte-discret"}`} data-testid="contact-commentaires">
                  {c.comments}
                </td>
              </tr>
            ))}
          </Table>
          <Pagination page={d.page} pages={d.pages} />
        </>
      ) : f.q && !f.tag_id ? (
        // La recherche continue juste en dessous, dans tout le CRM : une ligne suffit.
        <p className="m-0 text-sm text-encre-douce" data-testid="reseau-aucun">
          Personne dans le Réseau Academy ne correspond à « {f.q} ».
        </p>
      ) : f.tag_id ? (
        <EmptyState title="Aucun contact trouvé" text="Aucun contact ne correspond à ces filtres." />
      ) : (
        <EmptyState title="L'annuaire est vide" text="Ajoute un contact, ou pose l'étiquette « academy » sur un contact existant." />
      )}

      {d.outside_directory && (
        <Elsewhere
          q={f.q}
          elsewhere={d.outside_directory}
          inProgress={add.isPending ? add.variables : null}
          error={add.isError}
          onAdd={(id) =>
            add.mutate(id, {
              onSuccess: (r) => {
                setAnnouncement(r.message);
                setAdded({ id: r.contact.id, before: d });
              },
            })
          }
        />
      )}
    </>
  );
}

function Elsewhere({
  q,
  elsewhere,
  inProgress,
  error,
  onAdd,
}: {
  q: string;
  elsewhere: OutsideDirectory;
  inProgress: number | null | undefined;
  error: boolean;
  onAdd: (id: number) => void;
}) {
  return (
    <section aria-labelledby="hors-annuaire" className="flex flex-col gap-2" data-testid="hors-annuaire">
      <div>
        <h2 id="hors-annuaire" className="m-0 text-base font-bold text-encre">
          Dans les autres contacts du hub
        </h2>
        <p className="m-0 mt-0.5 text-sm text-encre-douce">Pas encore dans le Réseau Academy. Vérifie ici avant de créer un nouveau contact.</p>
      </div>
      {error && (
        <p role="alert" className="m-0 text-sm font-semibold text-encre">
          L'ajout n'a pas abouti. Réessaie.
        </p>
      )}
      {elsewhere.contacts.length > 0 ? (
        <ul className={`${cardClass} m-0 list-none divide-y divide-encre/7 p-0`}>
          {elsewhere.contacts.map((c) => {
            const during = inProgress === c.id;
            return (
              <li key={c.id} className="flex flex-wrap items-center gap-3 px-3 py-2" data-testid="hors-annuaire-contact">
                <span className="min-w-0 flex-1 basis-48">
                  <span className="block break-words font-bold text-encre">{c.name}</span>
                  {(c.email || c.phone) && <span className="block break-all text-xs text-texte-discret">{[c.email, c.phone].filter(Boolean).join(" · ")}</span>}
                  {c.labels.length > 0 && (
                    <span className="mt-0.5 flex flex-wrap gap-1">
                      {c.labels.map((e) => (
                        <span key={e} className="rounded-full bg-encre/5 px-2 py-0.5 text-xs text-encre-douce">
                          {e}
                        </span>
                      ))}
                    </span>
                  )}
                </span>
                <button
                  type="button"
                  aria-disabled={inProgress != null}
                  onClick={() => {
                    if (inProgress == null) onAdd(c.id);
                  }}
                  className={`${buttonClass} border border-encre/20 text-encre aria-disabled:opacity-60`}
                >
                  {during ? "Ajout…" : "Ajouter à Academy"}
                  <span className="sr-only"> : {c.name}</span>
                </button>
              </li>
            );
          })}
        </ul>
      ) : (
        <p className="m-0 rounded-[22px] border border-dashed border-encre/20 bg-white px-3 py-3 text-sm text-encre-douce" data-testid="hors-annuaire-aucun">
          Personne d'autre ne correspond à « {q} » dans les contacts du hub.
        </p>
      )}
      {elsewhere.total > elsewhere.contacts.length && (
        <p className="m-0 text-xs text-texte-discret">
          {elsewhere.total - elsewhere.contacts.length === 1 ? "Et 1 autre : précise la recherche." : `Et ${elsewhere.total - elsewhere.contacts.length} autres : précise la recherche.`}
        </p>
      )}
      <div>
        <AppLink url={elsewhere.create_url} className={`${buttonClass} bg-encre text-white`} data-testid="creer-depuis-recherche">
          Créer « {q} »
        </AppLink>
      </div>
    </section>
  );
}

