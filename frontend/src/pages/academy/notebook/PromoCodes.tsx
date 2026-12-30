import { usePromoCodes } from "../../../api/academyIdeas";
import { button as buttonClass, AcademyFrame, AppLink, card as cardClass, focus, useLens } from "../AcademyLayout";

// Academy › Réglages › Codes promo, d'après l'écran v1 `/academio/promo_codes` :
// pour chaque code, ce qu'il retire, son état, les activités où il s'applique,
// son libellé, sa validité et combien de fois il a servi. Un code s'ouvre sur
// sa fiche (`PromoCodePage`, où se trouve aussi la suppression) ; « Nouveau code »
// ouvre le formulaire vide.
export function PromoCodes() {
  const lens = useLens();
  const query = usePromoCodes(lens === true);

  return (
    <AcademyFrame
      rubrique="Réglages"
      onglet="settings"
      subtab="promo_codes"
      lentille={lens}
      query={query}
      actions={(d) => (
        <AppLink url={d.actions.nouveau} className={`${buttonClass} bg-encre text-white`} data-testid="nouveau-code">
          Nouveau code
        </AppLink>
      )}
    >
      {(d) =>
        d.codes.length > 0 ? (
          <>
            <p className="m-0 text-sm text-texte-discret" data-testid="codes-compte">
              {d.codes.length > 1 ? `${d.codes.length} codes` : "1 code"}
            </p>
            <ul className={`${cardClass} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`} data-testid="codes">
              {d.codes.map((c) => {
                const valid = c.etat === "valid";
                return (
                  <li key={c.id} data-testid="code">
                    <AppLink url={c.modifier} className={`flex flex-wrap items-center gap-x-4 gap-y-1 px-5 py-3.5 text-encre no-underline hover:bg-survol-liste ${focus}`}>
                      <span className="min-w-0 flex-1 basis-56">
                        <span className="flex flex-wrap items-center gap-2">
                          <span className={`break-all font-mono text-sm font-semibold tracking-wide ${valid ? "" : "text-texte-discret"}`} data-testid="code-code">
                            {c.code}
                          </span>
                          <span className="rounded-full bg-tuile-pousse px-2 py-0.5 text-xs font-semibold text-ton-succes ring-1 ring-inset ring-ton-succes/20" data-testid="code-reduction">
                            {c.reduction}
                          </span>
                          <span
                            className={`rounded-full px-2 py-0.5 text-xs font-semibold ring-1 ring-inset ${valid ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : "bg-encre/7 text-encre-douce ring-encre/10"}`}
                            data-testid="code-etat"
                          >
                            {c.etat_libelle}
                          </span>
                        </span>
                        <span className="mt-0.5 block break-words text-sm text-encre-douce">
                          {c.activites.length > 0 ? (
                            list(c.activites)
                          ) : (
                            <span className="text-ton-erreur">Aucune activité cochée : le code ne sert nulle part.</span>
                          )}
                          {c.libelle && <span className="text-texte-discret"> · {c.libelle}</span>}
                        </span>
                      </span>
                      <span className="flex flex-none flex-wrap items-center gap-3 text-xs tabular-nums text-encre-douce">
                        {c.validite && <span data-testid="code-validite">{c.validite}</span>}
                        <span data-testid="code-utilisations">{c.utilisations_libelle}</span>
                        <span aria-hidden="true" className="text-texte-discret">
                          ›
                        </span>
                      </span>
                    </AppLink>
                  </li>
                );
              })}
            </ul>
          </>
        ) : (
          <div className={`${cardClass} p-6`} data-testid="codes-vide">
            <h2 className="m-0 text-lg font-black text-encre">Aucun code promo</h2>
            <p className="mb-4 mt-2 text-encre-douce">Crée un code, coche les activités où il s'applique, et donne-le aux personnes concernées.</p>
            <AppLink url={d.actions.nouveau} className={`${buttonClass} bg-encre text-white`}>
              Nouveau code
            </AppLink>
          </div>
        )
      }
    </AcademyFrame>
  );
}

// « A, B et C », comme `to_sentence` en v1.
const list = (names: string[]) => (names.length < 2 ? names.join("") : `${names.slice(0, -1).join(", ")} et ${names[names.length - 1]}`);
