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
  SettingsFrame as Frame,
  SettingsEntry,
} from "../../api/hubSettingsScreens";
import { useMe } from "../../api/me";
import { Breadcrumb } from "../../ui/Navigation";
import {
  button as buttonClass,
  createButton as createButtonClass,
  card as cardClass,
  focus,
  AppLink,
} from "../academy/AcademyLayout";

// La coquille des Réglages du hub (maquette HubReglages) : le fil d'Ariane
// « hub › Réglages du hub », le titre, la navigation de réglages à gauche
// (groupes Le hub, Personnes, Semos et Marketplace, Connexions) et le contenu
// à droite. Tous les écrans de la navigation s'ouvrent dans l'app ; leurs pages v1 y redirigent
// (table `RedirectionReact`), sauf celles dont l'écran React n'offre pas encore tout (voir la PR).
// Elle dit aussi l'accès réservé (admins du hub), le chargement et l'échec.

export { buttonClass, createButtonClass, cardClass, focus };
export const field = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
export const label = "text-sm font-bold text-encre";
export const subtleLink = `inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`;

// Le message que le modèle donne à un refus (422 avec `messages`), sinon le repli.
export function reason(x: unknown, fallback: string) {
  if (x instanceof ApiError) {
    const m = (x.details as { error?: { messages?: string[] } }).error
      ?.messages;
    if (m && m.length > 0) return m.join(" ");
  }
  return fallback;
}

// Rend le focus APRÈS le rendu qui fait réapparaître la cible (bouton « Modifier » revenu en
// mode lecture, etc.) : un effet post-commit, déclenché par un compteur, plutôt qu'un
// requestAnimationFrame lancé depuis le rappel d'une mutation, où la cible n'existe pas encore.
export function useFocusAfter() {
  const [request, setRequest] = useState<{
    cible: () => HTMLElement | null;
    n: number;
  } | null>(null);
  useEffect(() => {
    if (request) request.cible()?.focus();
  }, [request]);
  return useCallback(
    (target: string | (() => HTMLElement | null)) =>
      setRequest((d) => ({
        cible:
          typeof target === "string"
            ? () => document.getElementById(target)
            : target,
        n: (d?.n ?? 0) + 1,
      })),
    [],
  );
}

// Un refus d'un formulaire des Réglages. Il porte son numéro (n) : le même
// refus répété se rejoue, et le focus part dans un effet, après le rendu qui
// pose aria-invalid et le message. Avec un champ fautif (son id), c'est le
// champ qui prend le focus et cite le message ; sinon, l'alerte elle-même.
export function useRefusal(idMessage: string) {
  const [refusal, set] = useState<{
    texte: string;
    champ: string | null;
    n: number;
  } | null>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const tour = refusal?.n;
  useEffect(() => {
    if (tour === undefined) return;
    (refusal?.champ
      ? document.getElementById(refusal.champ)
      : alert.current
    )?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tour]);
  const apply = useCallback(
    (text: string | null, field: string | null = null) =>
      set((av) => (text ? { texte: text, champ: field, n: (av?.n ?? 0) + 1 } : null)),
    [],
  );
  const faulty = (id: string) => refusal?.champ === id;
  // Les attributs d'un champ qui peut être fautif.
  const mark = (id: string) => ({
    "aria-invalid": faulty(id) || undefined,
    "aria-describedby": faulty(id) ? idMessage : undefined,
  });
  // Le message sous les champs (refus sur un champ) ou l'alerte (refus du serveur).
  const message = refusal ? (
    refusal.champ ? (
      <p
        key={refusal.n}
        id={idMessage}
        role="alert"
        className="m-0 basis-full text-sm font-bold text-alerte"
      >
        {refusal.texte}
      </p>
    ) : (
      <p
        key={refusal.n}
        ref={alert}
        role="alert"
        tabIndex={-1}
        className="m-0 basis-full font-bold text-encre focus:outline-none"
      >
        {refusal.texte}
      </p>
    )
  ) : null;
  return { refus: refusal, set: apply, faulty, mark, message };
}

// Admin du hub courant : sans ce rôle, ni requête ni écran (le serveur refuse).
export function useHubAdmin() {
  const me = useMe();
  return me.data
    ? me.data.hubs.find((h) => h.id === me.data.current_hub?.id)?.role ===
        "admin"
    : null;
}

let previousSection: string | null = null;

export function SettingsFrame<T extends Frame>({
  titre: title,
  screen,
  admin,
  query,
  h1,
  children,
}: {
  titre: string;
  screen: string;
  admin: boolean | null;
  query: UseQueryResult<T>;
  h1?: RefObject<HTMLHeadingElement | null>;
  children: (data: T) => ReactNode;
}) {
  const localTitle = useRef<HTMLHeadingElement>(null);
  const refH1 = h1 ?? localTitle;
  const { pathname } = useLocation();
  // Passer d'une section à l'autre depuis la navigation : le focus va au
  // titre de la nouvelle section, pas sur BODY. Au premier chargement de la
  // page, on ne déplace rien.
  useEffect(() => {
    const sectionCome =
      previousSection !== null && previousSection !== pathname;
    previousSection = pathname;
    if (sectionCome) refH1.current?.focus();
  }, [pathname, refH1]);
  const refuse =
    admin === false ||
    (query.error instanceof ApiError && query.error.status === 403);
  const data = query.data;
  const hubName = data?.hub.nom;
  // The overview (« Général ») is the main page of the settings: its tiles are
  // the navigation, so no sidebar repeating them and no breadcrumb (design
  // audit 2026-12-15, lot 3).
  const home = screen === "general";

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <div className="flex min-w-0 flex-col gap-1">
        {!home && (
          <Breadcrumb
            items={[
              ...(hubName ? [{ libelle: hubName }] : []),
              { libelle: "Réglages du hub", to: "/hub/settings" },
              { libelle: title },
            ]}
          />
        )}
        <h1
          ref={refH1}
          tabIndex={-1}
          className="m-0 text-[clamp(1.75rem,6vw,2.6rem)] font-black leading-tight text-encre focus:outline-none"
        >
          {home ? "Réglages du hub" : title}
        </h1>
      </div>

      <div
        className={`flex min-w-0 flex-col gap-6 ${home ? "" : "lg:grid lg:grid-cols-[15rem_minmax(0,1fr)] lg:items-start lg:gap-10"}`}
      >
        {home ? null : data && !refuse ? (
          <Navigation navigation={data.navigation} screen={screen} />
        ) : (
          <div className="hidden lg:block" />
        )}
        <div className="flex min-w-0 flex-col gap-6">
          {refuse ? (
            <div role="alert" className={`${cardClass} p-6`}>
              <h2 className="m-0 text-xl font-black text-encre">
                Accès réservé
              </h2>
              <p className="mb-0 mt-2 text-encre-douce">
                Les réglages du hub sont réservés à ses admins. Demande à un·e
                admin du hub si tu as besoin d'un changement.
              </p>
            </div>
          ) : query.isPending ? (
            <p role="status" className="m-0 text-texte-discret">
              Chargement…
            </p>
          ) : query.isError && !data ? (
            <div role="alert" className="flex flex-wrap items-center gap-3">
              <p className="m-0">Impossible de charger cette page.</p>
              <button
                type="button"
                onClick={() =>
                  void query.refetch().then(() => refH1.current?.focus())
                }
                className={`${buttonClass} bg-encre text-white`}
              >
                Réessayer
              </button>
            </div>
          ) : data ? (
            children(data)
          ) : null}
        </div>
      </div>
    </div>
  );
}

function Navigation({
  navigation,
  screen,
}: {
  navigation: Frame["navigation"];
  screen: string;
}) {
  const [open, setOpen] = useState(false);
  const idNav = useId();
  const location = useLocation();
  // Changer d'écran referme la navigation du téléphone.
  useEffect(() => setOpen(false), [location.pathname]);

  return (
    <aside
      className={`${cardClass} flex min-w-0 flex-col gap-3 p-3 lg:sticky lg:top-6`}
      aria-label="Réglages du hub"
    >
      <button
        type="button"
        aria-expanded={open}
        aria-controls={idNav}
        onClick={() => setOpen((o) => !o)}
        className={`flex min-h-11 items-center justify-between rounded-xl border border-encre/10 px-3 text-[15px] font-bold text-encre lg:hidden ${focus}`}
      >
        Sections des réglages
        <span aria-hidden="true">{open ? "▴" : "▾"}</span>
      </button>
      <nav
        id={idNav}
        aria-label="Sections des réglages"
        className={`${open ? "flex" : "hidden"} flex-col gap-1 lg:flex`}
      >
        {navigation.map((group) => (
          <div key={group.cle} data-testid={`groupe-${group.cle}`}>
            {/* Un libellé de groupe, pas un titre : la navigation précède le contenu. */}
            <p
              id={`${idNav}-${group.cle}`}
              className="mb-1 mt-3 px-3 text-xs font-bold uppercase tracking-wide text-texte-discret first:mt-0"
            >
              {group.libelle}
            </p>
            <ul
              aria-labelledby={`${idNav}-${group.cle}`}
              className="m-0 flex list-none flex-col gap-0.5 p-0"
            >
              {group.entrees.map((e) => (
                <li key={e.cle}>
                  <Entry entry={e} actif={screen === e.cle} />
                </li>
              ))}
            </ul>
          </div>
        ))}
      </nav>
    </aside>
  );
}

function Entry({ entry, actif: active }: { entry: SettingsEntry; actif: boolean }) {
  return (
    <AppLink
      url={entry.url}
      aria-current={active ? "page" : undefined}
      data-testid={`entree-${entry.cle}`}
      className={`flex min-h-11 items-center rounded-xl px-3 text-[15px] no-underline ${focus} ${
        active
          ? "bg-tuile-lavande font-bold text-encre"
          : "text-encre hover:bg-survol-liste"
      }`}
    >
      <span className="min-w-0 flex-1 truncate">{entry.libelle}</span>
    </AppLink>
  );
}
