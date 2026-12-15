import { useAnnuaire } from "../../../api/academyAnnuaire";
import { boutonCreer } from "../CadreAcademy";
import { Cadre, CelluleContact, CelluleProchaine, decompte, Lien, ligneTableau, Pagination, pluriel, Tableau, useLentille, Vide } from "./Cadre";
import { useFiltres } from "./Filtres";

// Annuaire › Formateur·rices, d'après l'écran v1 `/academio/people/trainers` :
// qui anime les sessions, sa prochaine session, ce qu'il·elle a animé, les
// types d'activité qu'il·elle porte. « Ajouter un·e formateur·rice » ouvre
// le formulaire React, l'étiquette « formateur·rice » déjà posée.
export function Formateurs() {
  const lentille = useLentille();
  const { params } = useFiltres();
  const requete = useAnnuaire("formateurs", params, lentille === true);

  return (
    <Cadre
      sousOnglet="facilitators"
      lentille={lentille}
      requete={requete}
      actions={(d) => (
        <Lien url={d.actions.ajouter} className={boutonCreer}>
          <span aria-hidden="true">+</span>Ajouter un·e formateur·rice
        </Lien>
      )}
    >
      {(d) => (
        <>
          <p role="status" className="m-0 text-sm text-texte-discret" data-testid="formateurs-compte">
            {pluriel(d.total, "formateur·rice", "formateur·rices", "Aucun·e formateur·rice")}
          </p>
          {d.personnes.length > 0 ? (
            <>
              <Tableau
                nom="Formateur·rices"
                testId="formateurs-tableau"
                entetes={[{ libelle: "Contact" }, { libelle: "Prochaine session" }, { libelle: "Sessions animées" }, { libelle: "Types d'activité" }]}
              >
                {d.personnes.map((p) => (
                  <tr key={p.contact.id} className={ligneTableau} data-testid="formateur">
                    <CelluleContact contact={p.contact} />
                    <CelluleProchaine prochaine={p.prochaine} testId="formateur-prochaine" />
                    <td className="whitespace-nowrap px-3 py-2 align-top text-xs text-encre-douce" data-testid="formateur-animees">
                      {decompte(p.a_venir, p.passees)}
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
              </Tableau>
              <Pagination page={d.page} pages={d.pages} />
            </>
          ) : (
            <Vide
              titre="Aucun·e formateur·rice pour l'instant"
              texte="Une personne apparaît ici dès qu'une session la nomme parmi ses formateur·rices, qu'un type d'activité la propose, ou qu'on l'ajoute avec le bouton ci-dessus."
            />
          )}
        </>
      )}
    </Cadre>
  );
}
