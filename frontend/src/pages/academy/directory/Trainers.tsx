import { useDirectory } from "../../../api/academyDirectory";
import { createButton as createButtonClass } from "../AcademyLayout";
import { Frame, ContactCell, NextCell, countdown, AppLink, tableRow as tableRowClass, Pagination, plural, Table, useLens, EmptyState } from "./Layout";
import { useFilters } from "./Filters";

// Annuaire › Formateur·rices, d'après l'écran v1 `/academio/people/trainers` :
// qui anime les sessions, sa prochaine session, ce qu'il·elle a animé, les
// types d'activité qu'il·elle porte. « Ajouter un·e formateur·rice » ouvre
// le formulaire React, l'étiquette « formateur·rice » déjà posée.
export function Trainers() {
  const lens = useLens();
  const { params } = useFilters();
  const query = useDirectory("trainers", params, lens === true);

  return (
    <Frame
      subtab="facilitators"
      lentille={lens}
      query={query}
      actions={(d) => (
        <AppLink url={d.actions.ajouter} className={createButtonClass}>
          <span aria-hidden="true">+</span>Ajouter un·e formateur·rice
        </AppLink>
      )}
    >
      {(d) => (
        <>
          <p role="status" className="m-0 text-sm text-texte-discret" data-testid="formateurs-compte">
            {plural(d.total, "formateur·rice", "formateur·rices", "Aucun·e formateur·rice")}
          </p>
          {d.personnes.length > 0 ? (
            <>
              <Table
                nom="Formateur·rices"
                testId="formateurs-tableau"
                headers={[{ libelle: "Contact" }, { libelle: "Prochaine session" }, { libelle: "Sessions animées" }, { libelle: "Types d'activité" }]}
              >
                {d.personnes.map((p) => (
                  <tr key={p.contact.id} className={tableRowClass} data-testid="formateur">
                    <ContactCell contact={p.contact} />
                    <NextCell prochaine={p.prochaine} testId="formateur-prochaine" />
                    <td className="whitespace-nowrap px-3 py-2 align-top text-xs text-encre-douce" data-testid="formateur-animees">
                      {countdown(p.a_venir, p.passees)}
                    </td>
                    <td className="px-3 py-2 align-top">
                      <ul className="m-0 flex list-none flex-wrap gap-1 p-0">
                        {p.types.map((t) => (
                          <li key={t.id} className="inline-flex items-center gap-1 rounded-full bg-encre/5 px-2 py-0.5 text-xs text-encre-douce">
                            <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full" style={{ background: t.couleur }} />
                            {t.nom}
                          </li>
                        ))}
                      </ul>
                    </td>
                  </tr>
                ))}
              </Table>
              <Pagination page={d.page} pages={d.pages} />
            </>
          ) : (
            <EmptyState
              titre="Aucun·e formateur·rice pour l'instant"
              texte="Une personne apparaît ici dès qu'une session la nomme parmi ses formateur·rices, qu'un type d'activité la propose, ou qu'on l'ajoute avec le bouton ci-dessus."
            />
          )}
        </>
      )}
    </Frame>
  );
}
