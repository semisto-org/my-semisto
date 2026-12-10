import { useCodesPromo } from "../../../api/academyIdees";
import { bouton, CadreAcademy, Lien, carte, focus, useLentille } from "../CadreAcademy";

// Academy › Réglages › Codes promo, d'après l'écran v1 `/academio/promo_codes` :
// pour chaque code, ce qu'il retire, son état, les activités où il s'applique,
// son libellé, sa validité et combien de fois il a servi. Un code s'ouvre sur
// sa fiche (`CodePromoFiche`, où se trouve aussi la suppression) ; « Nouveau code »
// ouvre le formulaire vide.
export function CodesPromo() {
  const lentille = useLentille();
  const requete = useCodesPromo(lentille === true);

  return (
    <CadreAcademy
      rubrique="Réglages"
      onglet="settings"
      sousOnglet="promo_codes"
      lentille={lentille}
      requete={requete}
      actions={(d) => (
        <Lien url={d.actions.nouveau} className={`${bouton} bg-encre text-white`} data-testid="nouveau-code">
          Nouveau code
        </Lien>
      )}
    >
      {(d) =>
        d.codes.length > 0 ? (
          <>
            <p className="m-0 text-sm text-loam-600" data-testid="codes-compte">
              {d.codes.length > 1 ? `${d.codes.length} codes` : "1 code"}
            </p>
            <ul className={`${carte} m-0 list-none divide-y divide-loam-900/5 overflow-hidden p-0`} data-testid="codes">
              {d.codes.map((c) => {
                const valide = c.etat === "valid";
                return (
                  <li key={c.id} data-testid="code">
                    <Lien url={c.modifier} className={`flex flex-wrap items-center gap-x-4 gap-y-1 px-5 py-3.5 text-loam-900 no-underline hover:bg-loam-900/[.03] ${focus}`}>
                      <span className="min-w-0 flex-1 basis-56">
                        <span className="flex flex-wrap items-center gap-2">
                          <span className={`break-all font-mono text-sm font-semibold tracking-wide ${valide ? "" : "text-loam-600"}`} data-testid="code-code">
                            {c.code}
                          </span>
                          <span className="rounded-full bg-feuille-50 px-2 py-0.5 text-xs font-semibold text-feuille-700 ring-1 ring-inset ring-feuille-200" data-testid="code-reduction">
                            {c.reduction}
                          </span>
                          <span
                            className={`rounded-full px-2 py-0.5 text-xs font-semibold ring-1 ring-inset ${valide ? "bg-success-50 text-success-700 ring-success-100" : "bg-loam-100 text-loam-700 ring-loam-200"}`}
                            data-testid="code-etat"
                          >
                            {c.etat_libelle}
                          </span>
                        </span>
                        <span className="mt-0.5 block break-words text-sm text-loam-700">
                          {c.activites.length > 0 ? (
                            liste(c.activites)
                          ) : (
                            <span className="text-danger-700">Aucune activité cochée : le code ne sert nulle part.</span>
                          )}
                          {c.libelle && <span className="text-loam-600"> · {c.libelle}</span>}
                        </span>
                      </span>
                      <span className="flex flex-none flex-wrap items-center gap-3 text-xs tabular-nums text-loam-700">
                        {c.validite && <span data-testid="code-validite">{c.validite}</span>}
                        <span data-testid="code-utilisations">{c.utilisations_libelle}</span>
                        <span aria-hidden="true" className="text-loam-500">
                          ›
                        </span>
                      </span>
                    </Lien>
                  </li>
                );
              })}
            </ul>
          </>
        ) : (
          <div className={`${carte} p-6`} data-testid="codes-vide">
            <h2 className="m-0 text-lg font-black text-loam-900">Aucun code promo</h2>
            <p className="mb-4 mt-2 text-loam-700">Crée un code, coche les activités où il s'applique, et donne-le aux personnes concernées.</p>
            <Lien url={d.actions.nouveau} className={`${bouton} bg-encre text-white`}>
              Nouveau code
            </Lien>
          </div>
        )
      }
    </CadreAcademy>
  );
}

// « A, B et C », comme `to_sentence` en v1.
const liste = (noms: string[]) => (noms.length < 2 ? noms.join("") : `${noms.slice(0, -1).join(", ")} et ${noms[noms.length - 1]}`);
