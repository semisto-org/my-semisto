import { useAnnuaire } from "../../../api/academyAnnuaire";
import { bouton, Cadre, CelluleProchaine, decompte, focus, ligneTableau, Tableau, useLentille, Vide } from "./Cadre";

// Annuaire › Lieux, d'après l'écran v1 `/academio/people/venues` : chaque lieu
// de formation avec sa prochaine session et son historique. Le lieu se règle
// dans Réglages › Lieux (v1), « Fiche du lieu » y mène.
export function Lieux() {
  const lentille = useLentille();
  const requete = useAnnuaire("lieux", new URLSearchParams(), lentille === true);

  return (
    <Cadre
      sousOnglet="venues"
      lentille={lentille}
      requete={requete}
      actions={(d) => (
        <a href={d.actions.ajouter} className={`${bouton} bg-encre text-white`}>
          Ajouter un lieu
        </a>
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
                <td className="px-3 py-2 align-top font-bold text-loam-900">{l.nom}</td>
                <CelluleProchaine prochaine={l.prochaine} testId="lieu-prochaine" />
                <td className="whitespace-nowrap px-3 py-2 align-top text-xs text-loam-700" data-testid="lieu-sessions">
                  {decompte(l.a_venir, l.passees)}
                </td>
                <td className="px-3 py-2 text-right align-top text-xs">
                  <a href={l.fiche_url} className={`inline-flex min-h-11 items-center text-loam-700 underline-offset-2 hover:underline ${focus}`}>
                    Fiche du lieu<span className="sr-only"> {l.nom}</span>
                  </a>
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
