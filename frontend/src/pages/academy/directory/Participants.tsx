import { useDirectory, type Participants as ParticipantData } from "../../../api/academyDirectory";
import { shortRange } from "../../../lib/dates";
import { SearchableList } from "../../../ui/SearchableList";
import { Frame, ContactCell, AppLink, IndicatorCells, euros, focus, tableRow as tableRowClass, Pagination, plural, Table, useLens, EmptyState } from "./Layout";
import { FilterBar, Search, useFilters } from "./Filters";

// Annuaire › Participant·es, d'après l'écran v1 `/academio/participants` :
// toutes les personnes inscrites à une activité de l'Academy, une ligne par
// personne, avec les activités suivies, les retours donnés et le solde dû.
// Filtres : recherche, type d'activité, session (listes qu'on cherche en tapant).
export function Participants() {
  const lens = useLens();
  const { params, set } = useFilters();
  const query = useDirectory("participants", params, lens === true);

  return (
    <Frame subtab="participants" lens={lens} query={query}>
      {(d) => <Content d={d} set={set} loading={query.isPlaceholderData} />}
    </Frame>
  );
}

function Content({ d, set, loading }: { d: ParticipantData; set: (key: string, value: string) => void; loading: boolean }) {
  const f = d.filters;
  const filter = Boolean(f.q || f.type_id || f.session_id);
  return (
    <>
      <FilterBar active={filter}>
        <Search onSearch={(q) => set("q", q)} testId="participants-q" />
        <SearchableList
          label="Filtrer par type d'activité"
          testId="participants-type"
          className="w-full sm:w-64 sm:shrink-0"
          value={f.type_id ? String(f.type_id) : ""}
          options={[{ value: "", label: "Tous les types d'activité" }, ...f.types.map((t) => ({ value: String(t.id), label: t.name }))]}
          onChoose={(v) => set("type_id", v)}
        />
        <SearchableList
          label="Filtrer par session"
          testId="participants-session"
          className="w-full sm:w-auto sm:min-w-56 sm:max-w-80 sm:flex-1"
          value={f.session_id ? String(f.session_id) : ""}
          options={[
            { value: "", label: "Toutes les sessions" },
            ...f.sessions.map((s) => ({ value: String(s.id), label: [s.name, shortRange(s.from, null)].filter(Boolean).join(" · ") })),
          ]}
          onChoose={(v) => set("session_id", v)}
        />
      </FilterBar>

      <p role="status" className="m-0 text-sm text-texte-discret" aria-busy={loading} data-testid="participants-compte">
        {plural(d.total, "personne", "personnes", "Aucune personne")}
      </p>

      {d.people.length > 0 ? (
        <>
          <Table
            name="Participant·es"
            testId="participants-tableau"
            headers={[
              { label: "Contact" },
              { label: "Activités suivies" },
              { label: "Retours", right: true },
              { label: "Solde dû", right: true },
              { label: "Membre ASBL" },
              { label: "My Semisto" },
            ]}
          >
            {d.people.map((p) => (
              <tr key={p.contact.id} className={tableRowClass} data-testid="participant">
                <ContactCell contact={p.contact} />
                <td className="px-3 py-2 align-top" data-testid="participant-activites">
                  <ul className="m-0 flex list-none flex-wrap items-center gap-1 p-0">
                    {p.activities.map((a) => (
                      <li key={a.id}>
                        <AppLink url={a.url} className={`inline-flex min-h-11 max-w-[14rem] items-center rounded-full px-2 text-xs text-encre-douce underline-offset-2 hover:underline ${focus}`}>
                          <span className="rounded-full bg-encre/5 px-2 py-0.5">{a.name}</span>
                        </AppLink>
                      </li>
                    ))}
                    {p.more_activities > 0 && (
                      <li className="text-xs text-texte-discret">
                        +{p.more_activities}
                        <span className="sr-only"> autres</span>
                      </li>
                    )}
                  </ul>
                </td>
                <td className="px-3 py-2 text-right align-top tabular-nums text-encre-douce" data-testid="participant-retours">
                  {p.feedbacks}
                </td>
                <td className="whitespace-nowrap px-3 py-2 text-right align-top tabular-nums" data-testid="participant-solde">
                  {p.balance_due_cents > 0 ? <span className="font-semibold text-ton-attention">{euros(p.balance_due_cents)}</span> : <span className="text-texte-discret">Rien</span>}
                </td>
                <IndicatorCells member={p.asbl_member} visit={p.last_visit} />
              </tr>
            ))}
          </Table>
          <Pagination page={d.page} pages={d.pages} />
        </>
      ) : filter ? (
        <EmptyState title="Aucun contact trouvé" text="Aucun contact ne correspond à ces filtres." />
      ) : (
        <EmptyState title="Personne n'est encore inscrit·e" text="Les inscriptions aux activités apparaîtront ici." />
      )}
    </>
  );
}
