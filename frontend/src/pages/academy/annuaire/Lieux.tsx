import { useAnnuaire } from "../../../api/academyAnnuaire";
import { boutonCreer } from "../CadreAcademy";
import { Cadre, CelluleProchaine, decompte, focus, Lien, ligneTableau, Tableau, useLentille, Vide } from "./Cadre";

// Annuaire › Lieux, d'après l'écran v1 `/academio/people/venues` : chaque lieu
// de formation avec sa prochaine session et son historique. Le lieu se règle
// dans Réglages › Lieux (v2) : « Fiche du lieu » mène à sa fiche, « Ajouter un
// lieu » au formulaire d'ajout déplié.
export function Lieux() {
  const lentille = useLentille();
  const requete = useAnnuaire("venues", new URLSearchParams(), lentille === true);

  return (
    <Cadre
      sousOnglet="venues"
      lentille={lentille}
      requete={requete}
      actions={(d) => (
        <Lien url={d.actions.ajouter} className={boutonCreer}>
          <span aria-hidden="true">+</span>Nouveau lieu
        </Lien>
      )}
    >
      {(d) =>
        d.lieux.length > 0 ? (
          <Tableau
            nom="Lieux"
            testId="lieux-tableau"
            entetes={[{ libelle: "Lieu" }, { libelle: "Prochaine session" }, { libelle: "Sessions" }, { libelle: <span className="sr-only">Fiche du lieu</span> }]}
          >
            {d.lieux.map((l) => (
              <tr key={l.id} className={ligneTableau} data-testid="lieu">
                <td className="px-3 py-2 align-top font-bold text-encre">{l.nom}</td>
                <CelluleProchaine prochaine={l.prochaine} testId="lieu-prochaine" />
                <td className="whitespace-nowrap px-3 py-2 align-top text-xs text-encre-douce" data-testid="lieu-sessions">
                  {decompte(l.a_venir, l.passees)}
                </td>
                <td className="px-3 py-2 text-right align-top text-xs">
                  <Lien url={l.fiche_url} className={`inline-flex min-h-11 items-center text-encre-douce underline-offset-2 hover:underline ${focus}`}>
                    Fiche du lieu<span className="sr-only"> {l.nom}</span>
                  </Lien>
                </td>
              </tr>
            ))}
          </Tableau>
        ) : (
          <Vide titre="Aucun lieu de formation" texte="Ajoute un lieu avec le bouton ci-dessus : il apparaîtra ici avec ses sessions." />
        )
      }
    </Cadre>
  );
}
