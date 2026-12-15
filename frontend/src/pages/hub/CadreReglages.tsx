import {
  useCallback,
  useEffect,
  useId,
  useRef,
  useState,
  type ReactNode,
  type RefObject,
} from "react";
import { useLocation } from "react-router";
import type { UseQueryResult } from "@tanstack/react-query";
import { ApiError } from "../../api/client";
import type {
  CadreReglages as Cadre,
  EntreeReglages,
} from "../../api/hubReglages";
import { useMe } from "../../api/me";
import { Breadcrumb } from "../../ui/Navigation";
import {
  bouton,
  boutonCreer,
  carte,
  focus,
  Lien,
} from "../academy/CadreAcademy";

// La coquille des Réglages du hub (maquette HubReglages) : le fil d'Ariane
// « hub › Réglages du hub », le titre, la navigation de réglages à gauche
// (groupes Le hub, Personnes, Semos et Marketplace, Connexions) et le contenu
// à droite. Tous les écrans de la navigation s'ouvrent dans l'app ; leurs pages v1 y redirigent
// (table `RedirectionReact`), sauf celles dont l'écran React n'offre pas encore tout (voir la PR).
// Elle dit aussi l'accès réservé (admins du hub), le chargement et l'échec.

export { bouton, boutonCreer, carte, focus };
export const champ = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
export const etiquette = "text-sm font-bold text-encre";
export const lienDiscret = `inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`;

// Le message que le modèle donne à un refus (422 avec `messages`), sinon le repli.
export function raison(x: unknown, repli: string) {
  if (x instanceof ApiError) {
    const m = (x.details as { error?: { messages?: string[] } }).error
      ?.messages;
    if (m && m.length > 0) return m.join(" ");
  }
  return repli;
}

// Rend le focus APRÈS le rendu qui fait réapparaître la cible (bouton « Modifier » revenu en
// mode lecture, etc.) : un effet post-commit, déclenché par un compteur, plutôt qu'un
// requestAnimationFrame lancé depuis le rappel d'une mutation, où la cible n'existe pas encore.
export function useFocusApres() {
  const [demande, setDemande] = useState<{
    cible: () => HTMLElement | null;
    n: number;
  } | null>(null);
  useEffect(() => {
    if (demande) demande.cible()?.focus();
  }, [demande]);
  return useCallback(
    (cible: string | (() => HTMLElement | null)) =>
      setDemande((d) => ({
        cible:
          typeof cible === "string"
            ? () => document.getElementById(cible)
            : cible,
        n: (d?.n ?? 0) + 1,
      })),
    [],
  );
}

// Un refus d'un formulaire des Réglages. Il porte son numéro (n) : le même
// refus répété se rejoue, et le focus part dans un effet, après le rendu qui
// pose aria-invalid et le message. Avec un champ fautif (son id), c'est le
// champ qui prend le focus et cite le message ; sinon, l'alerte elle-même.
export function useRefus(idMessage: string) {
  const [refus, set] = useState<{
    texte: string;
    champ: string | null;
    n: number;
  } | null>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const tour = refus?.n;
  useEffect(() => {
    if (tour === undefined) return;
    (refus?.champ
      ? document.getElementById(refus.champ)
      : alerte.current
    )?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tour]);
  const poser = useCallback(
    (texte: string | null, champ: string | null = null) =>
      set((av) => (texte ? { texte, champ, n: (av?.n ?? 0) + 1 } : null)),
    [],
  );
  const fautif = (id: string) => refus?.champ === id;
  // Les attributs d'un champ qui peut être fautif.
  const marque = (id: string) => ({
    "aria-invalid": fautif(id) || undefined,
    "aria-describedby": fautif(id) ? idMessage : undefined,
  });
  // Le message sous les champs (refus sur un champ) ou l'alerte (refus du serveur).
  const message = refus ? (
    refus.champ ? (
      <p
        key={refus.n}
        id={idMessage}
        role="alert"
        className="m-0 basis-full text-sm font-bold text-alerte"
      >
        {refus.texte}
      </p>
    ) : (
      <p
        key={refus.n}
        ref={alerte}
        role="alert"
        tabIndex={-1}
        className="m-0 basis-full font-bold text-encre focus:outline-none"
      >
        {refus.texte}
      </p>
    )
  ) : null;
  return { refus, poser, fautif, marque, message };
}

// Admin du hub courant : sans ce rôle, ni requête ni écran (le serveur refuse).
export function useAdminDuHub() {
  const me = useMe();
  return me.data
    ? me.data.hubs.find((h) => h.id === me.data.current_hub?.id)?.role ===
        "admin"
    : null;
}

let sectionPrecedente: string | null = null;

export function CadreReglages<T extends Cadre>({
  titre,
  ecran,
  admin,
  requete,
  h1,
  children,
}: {
  titre: string;
  ecran: string;
  admin: boolean | null;
  requete: UseQueryResult<T>;
  h1?: RefObject<HTMLHeadingElement | null>;
  children: (donnees: T) => ReactNode;
}) {
  const titreLocal = useRef<HTMLHeadingElement>(null);
  const refH1 = h1 ?? titreLocal;
  const { pathname } = useLocation();
  // Passer d'une section à l'autre depuis la navigation : le focus va au
  // titre de la nouvelle section, pas sur BODY. Au premier chargement de la
  // page, on ne déplace rien.
  useEffect(() => {
    const venuDuneSection =
      sectionPrecedente !== null && sectionPrecedente !== pathname;
    sectionPrecedente = pathname;
    if (venuDuneSection) refH1.current?.focus();
  }, [pathname, refH1]);
  const refuse =
    admin === false ||
    (requete.error instanceof ApiError && requete.error.status === 403);
  const donnees = requete.data;
  const nomHub = donnees?.hub.nom;
  // The overview (« Général ») is the main page of the settings: its tiles are
  // the navigation, so no sidebar repeating them and no breadcrumb (design
  // audit 2026-12-15, lot 3).
  const accueil = ecran === "general";

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <div className="flex min-w-0 flex-col gap-1">
        {!accueil && (
          <Breadcrumb
            items={[
              ...(nomHub ? [{ libelle: nomHub }] : []),
              { libelle: "Réglages du hub", to: "/hub/settings" },
              { libelle: titre },
            ]}
          />
        )}
        <h1
          ref={refH1}
          tabIndex={-1}
          className="m-0 text-[clamp(1.75rem,6vw,2.6rem)] font-black leading-tight text-encre focus:outline-none"
        >
          {accueil ? "Réglages du hub" : titre}
        </h1>
      </div>

      <div
        className={`flex min-w-0 flex-col gap-6 ${accueil ? "" : "lg:grid lg:grid-cols-[15rem_minmax(0,1fr)] lg:items-start lg:gap-10"}`}
      >
        {accueil ? null : donnees && !refuse ? (
          <Navigation navigation={donnees.navigation} ecran={ecran} />
        ) : (
          <div className="hidden lg:block" />
        )}
        <div className="flex min-w-0 flex-col gap-6">
          {refuse ? (
            <div role="alert" className={`${carte} p-6`}>
              <h2 className="m-0 text-xl font-black text-encre">
                Accès réservé
              </h2>
              <p className="mb-0 mt-2 text-encre-douce">
                Les réglages du hub sont réservés à ses admins. Demande à un·e
                admin du hub si tu as besoin d'un changement.
              </p>
            </div>
          ) : requete.isPending ? (
            <p role="status" className="m-0 text-texte-discret">
              Chargement…
            </p>
          ) : requete.isError && !donnees ? (
            <div role="alert" className="flex flex-wrap items-center gap-3">
              <p className="m-0">Impossible de charger cette page.</p>
              <button
                type="button"
                onClick={() =>
                  void requete.refetch().then(() => refH1.current?.focus())
                }
                className={`${bouton} bg-encre text-white`}
              >
                Réessayer
              </button>
            </div>
          ) : donnees ? (
            children(donnees)
          ) : null}
        </div>
      </div>
    </div>
  );
}

function Navigation({
  navigation,
  ecran,
}: {
  navigation: Cadre["navigation"];
  ecran: string;
}) {
  const [ouverte, setOuverte] = useState(false);
  const idNav = useId();
  const location = useLocation();
  // Changer d'écran referme la navigation du téléphone.
  useEffect(() => setOuverte(false), [location.pathname]);

  return (
    <aside
      className={`${carte} flex min-w-0 flex-col gap-3 p-3 lg:sticky lg:top-6`}
      aria-label="Réglages du hub"
    >
      <button
        type="button"
        aria-expanded={ouverte}
        aria-controls={idNav}
        onClick={() => setOuverte((o) => !o)}
        className={`flex min-h-11 items-center justify-between rounded-xl border border-encre/10 px-3 text-[15px] font-bold text-encre lg:hidden ${focus}`}
      >
        Sections des réglages
        <span aria-hidden="true">{ouverte ? "▴" : "▾"}</span>
      </button>
      <nav
        id={idNav}
        aria-label="Sections des réglages"
        className={`${ouverte ? "flex" : "hidden"} flex-col gap-1 lg:flex`}
      >
        {navigation.map((groupe) => (
          <div key={groupe.cle} data-testid={`groupe-${groupe.cle}`}>
            {/* Un libellé de groupe, pas un titre : la navigation précède le contenu. */}
            <p
              id={`${idNav}-${groupe.cle}`}
              className="mb-1 mt-3 px-3 text-xs font-bold uppercase tracking-wide text-texte-discret first:mt-0"
            >
              {groupe.libelle}
            </p>
            <ul
              aria-labelledby={`${idNav}-${groupe.cle}`}
              className="m-0 flex list-none flex-col gap-0.5 p-0"
            >
              {groupe.entrees.map((e) => (
                <li key={e.cle}>
                  <Entree entree={e} actif={ecran === e.cle} />
                </li>
              ))}
            </ul>
          </div>
        ))}
      </nav>
    </aside>
  );
}

function Entree({ entree, actif }: { entree: EntreeReglages; actif: boolean }) {
  return (
    <Lien
      url={entree.url}
      aria-current={actif ? "page" : undefined}
      data-testid={`entree-${entree.cle}`}
      className={`flex min-h-11 items-center rounded-xl px-3 text-[15px] no-underline ${focus} ${
        actif
          ? "bg-tuile-lavande font-bold text-encre"
          : "text-encre hover:bg-survol-liste"
      }`}
    >
      <span className="min-w-0 flex-1 truncate">{entree.libelle}</span>
    </Lien>
  );
}
