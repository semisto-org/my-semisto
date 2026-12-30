import { useSettingsOverview } from "../../api/hubSettings";
import { SettingsFrame, cardClass, focus, useHubAdmin } from "./SettingsLayout";
import { AppLink } from "../academy/AcademyLayout";

// « Réglages du hub › Général », après l'accueil v1 (`/hub_settings`) : une
// tuile par section des réglages, rangées par groupe comme la navigation, et
// l'état que la v1 affichait sur la tuile (combien de personnes, la langue,
// allumé ou éteint, ce qui attend un geste). Ce qui attend un geste se dit en
// mots ; la couleur ne fait que le souligner. Admins du hub.

export function SettingsHome() {
  const admin = useHubAdmin();
  const query = useSettingsOverview(admin === true);
  return (
    <SettingsFrame titre="Général" screen="general" admin={admin} query={query}>
      {(d) => (
        <>
          <p className="m-0 max-w-2xl text-encre-douce">Tout ce qui ne concerne que ce hub, rangé par thème. Choisis une section pour la régler.</p>
          {d.navigation.map((group) => {
            const entries = group.entrees.filter((e) => e.cle !== "general");
            if (entries.length === 0) return null;
            return (
              <section key={group.cle} aria-labelledby={`settings-home-${group.cle}`} className="flex min-w-0 flex-col gap-3" data-testid={`settings-home-${group.cle}`}>
                <h2 id={`settings-home-${group.cle}`} className="m-0 text-lg font-black text-encre">
                  {group.libelle}
                </h2>
                <ul className="m-0 grid list-none gap-3 p-0 sm:grid-cols-2 xl:grid-cols-3">
                  {entries.map((e) => {
                    const state = d.states[e.cle];
                    return (
                      <li key={e.cle} className="min-w-0">
                        <AppLink
                          url={e.url}
                          data-testid={`tile-${e.cle}`}
                          // The tile's name says its state too, as one phrase.
                          aria-label={state ? `${e.libelle}, ${state.text}` : undefined}
                          className={`${cardClass} flex min-h-16 min-w-0 flex-col justify-center gap-0.5 px-4 py-3 no-underline hover:shadow ${focus}`}
                        >
                          <span className="break-words font-bold text-encre">{e.libelle}</span>
                          {state && (
                            <span className={`break-words text-sm ${state.attention ? "font-bold text-prune" : "text-texte-discret"}`} data-testid={`state-${e.cle}`}>
                              {state.text}
                            </span>
                          )}
                        </AppLink>
                      </li>
                    );
                  })}
                </ul>
              </section>
            );
          })}
        </>
      )}
    </SettingsFrame>
  );
}
