import type { ReactNode } from "react";
import { useParcoursInscription, type ParcoursInscription } from "../../api/academySession";

// Weekly Academy 2026-12-16 (point 13) : « Parcours d'inscription » d'une
// session : de sa page sur semisto.org à l'inscription, et d'où viennent les
// gens. Les visites viennent de Plausible (un ordre de grandeur), les
// inscriptions de My Semisto (exactes).

const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const focus = "focus-visible:outline-2 focus-visible:outline-prune";

const nombre = new Intl.NumberFormat("fr-BE");

export function jour(iso: string): string {
  const [y, m, d] = iso.split("-").map(Number);
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(y ?? 1970, (m ?? 1) - 1, d ?? 1));
}

function part(n: number, sur: number | null | undefined): string | null {
  if (!sur) return null;
  const p = (n / sur) * 100;
  return `${p >= 10 || p === 0 ? Math.round(p) : p.toLocaleString("fr-BE", { maximumFractionDigits: 1 })} %`;
}

// Les noms que Plausible donne aux sources, dits en français quand il le faut.
export function nomSource(nom: string): string {
  if (nom === "" || nom === "Direct / None") return "Accès direct ou email";
  if (/^(.+\.)?substack(\.com)?$/i.test(nom)) return "Newsletter (Substack)";
  if (nom === "semisto.org") return "Le site semisto.org";
  // Back from the payment page after a while: Plausible opens a new visit.
  if (/(^|\.)stripe\.com$/i.test(nom)) return "Retour du paiement (source perdue)";
  return nom;
}

export function SessionFunnel({ id }: { id: string | undefined }) {
  const q = useParcoursInscription(id);
  return (
    <section aria-labelledby="titre-parcours" className={`${carte} flex flex-col gap-5 p-5 sm:p-6`} data-testid="parcours-inscription">
      <div>
        <h2 id="titre-parcours" className="m-0 text-lg font-extrabold text-encre">
          Parcours d'inscription
        </h2>
        <p className="m-0 mt-1 text-sm text-texte-discret">
          {q.data
            ? `Depuis le ${jour(q.data.since)}. Les visites sont comptées par Plausible (un ordre de grandeur), les inscriptions par My Semisto.`
            : "De la page de l'activité sur semisto.org jusqu'à l'inscription."}
        </p>
      </div>
      {q.isPending ? (
        <p className="m-0 text-sm text-texte-discret" role="status">
          Lecture des statistiques…
        </p>
      ) : q.isError ? (
        <p className="m-0 text-sm text-ton-erreur">Le parcours n'a pas pu être chargé.</p>
      ) : (
        <Contenu p={q.data} />
      )}
    </section>
  );
}

function Contenu({ p }: { p: ParcoursInscription }) {
  const visites = p.configured && !p.error;
  const page = visites && p.page?.visitors != null ? p.page.visitors : null;
  const form = visites && p.form ? p.form.visitors : null;
  const plusGrand = Math.max(page ?? 0, form ?? 0, p.registrations.total, 1);
  const suiviDepuis = p.since < p.form_tracked_since;

  return (
    <>
      {!p.configured && (
        <Note>Les visites ne sont pas encore branchées : il manque la clé de l'API Plausible dans les réglages du serveur. Les inscriptions, elles, sont à jour.</Note>
      )}
      {p.error === "unavailable" && <Note>Plausible ne répond pas pour l'instant : les visites reviendront plus tard. Les inscriptions, elles, sont à jour.</Note>}

      <ol className="m-0 grid list-none gap-3 p-0 md:grid-cols-3" data-testid="parcours-etapes">
        <Etape
          numero={1}
          titre="Page sur semisto.org"
          valeur={page}
          unite="visiteurs"
          echelle={plusGrand}
          detail={
            !visites ? null : p.page ? (
              <a href={p.page.url} target="_blank" rel="noopener" className={`break-all text-prune underline underline-offset-2 ${focus}`}>
                {p.page.url.replace(/^https?:\/\/(www\.)?/, "")}
              </a>
            ) : (
              "Aucune page du site ne renvoie vers ce formulaire. Ajoute le lien d'inscription sur la page de l'activité."
            )
          }
        />
        <Etape
          numero={2}
          titre="Formulaire d'inscription"
          valeur={form}
          unite="visiteurs"
          echelle={plusGrand}
          detail={form == null ? null : part(form, page) ? `${part(form, page)} des visiteurs de la page` : null}
        />
        <Etape
          numero={3}
          titre="Inscriptions"
          valeur={p.registrations.total}
          unite={p.registrations.total > 1 ? "personnes" : "personne"}
          echelle={plusGrand}
          fort
          detail={
            <>
              {p.registrations.online === p.registrations.total ? "Toutes en ligne" : `Dont ${nombre.format(p.registrations.online)} en ligne`}
              {form != null && part(p.registrations.online, form) ? `, soit ${part(p.registrations.online, form)} des visiteurs du formulaire` : ""}
            </>
          }
        />
      </ol>

      {visites && <Sources p={p} />}

      {visites && suiviDepuis && (
        <p className="m-0 text-xs text-texte-discret">Le formulaire est suivi depuis le {jour(p.form_tracked_since)} : les visites et les sources d'avant ne sont pas connues.</p>
      )}
    </>
  );
}

function Etape({
  numero,
  titre,
  valeur,
  unite,
  echelle,
  detail,
  fort = false,
}: {
  numero: number;
  titre: string;
  valeur: number | null;
  unite: string;
  echelle: number;
  detail: ReactNode;
  fort?: boolean;
}) {
  return (
    <li className="flex min-w-0 flex-col gap-2 rounded-2xl bg-fond-vide px-4 py-3.5">
      <span className="text-xs font-bold uppercase tracking-wide text-texte-discret">
        {numero}. {titre}
      </span>
      <span className="flex items-baseline gap-1.5">
        <span className={`text-3xl font-extrabold tabular-nums leading-none ${fort ? "text-prune" : "text-encre"}`}>{valeur == null ? "–" : nombre.format(valeur)}</span>{" "}
        {valeur != null && <span className="text-sm text-texte-discret">{unite}</span>}
      </span>
      <span aria-hidden="true" className="block h-1.5 overflow-hidden rounded-full bg-encre/7">
        <span className={`block h-full rounded-full ${fort ? "bg-prune" : "bg-encre/40"}`} style={{ width: `${valeur == null ? 0 : Math.max((valeur / echelle) * 100, valeur > 0 ? 3 : 0)}%` }} />
      </span>
      {detail && <span className="text-sm text-texte-discret">{detail}</span>}
    </li>
  );
}

function Sources({ p }: { p: ParcoursInscription }) {
  const plusGrand = Math.max(...p.sources.map((s) => s.visitors), 1);
  return (
    <div className="flex flex-col gap-2" data-testid="parcours-sources">
      <h3 className="m-0 text-sm font-bold text-encre-douce">D'où viennent les visiteurs du formulaire</h3>
      {p.sources.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Pas encore de visite du formulaire sur la période.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-3 p-0">
          {p.sources.map((s) => (
            <li key={s.name} className="flex flex-col gap-1.5">
              <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-0.5 text-sm">
                <span className="min-w-0 font-semibold text-encre">{nomSource(s.name)}</span>
                <span className="flex items-baseline gap-3 tabular-nums whitespace-nowrap">
                  <span className="text-encre-douce">
                    {nombre.format(s.visitors)} <span className="text-texte-discret">{s.visitors > 1 ? "visiteurs" : "visiteur"}</span>
                  </span>
                  {s.registrations > 0 && (
                    <span className="font-bold text-prune">
                      {nombre.format(s.registrations)} {s.registrations > 1 ? "inscriptions" : "inscription"}
                    </span>
                  )}
                </span>
              </div>
              <span aria-hidden="true" className="block h-1.5 overflow-hidden rounded-full bg-encre/7">
                <span className="block h-full rounded-full bg-ton-succes/70" style={{ width: `${Math.max((s.visitors / plusGrand) * 100, 2)}%` }} />
              </span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

function Note({ children }: { children: ReactNode }) {
  return <p className="m-0 rounded-2xl bg-tuile-ble px-4 py-3 text-sm text-encre-douce">{children}</p>;
}
