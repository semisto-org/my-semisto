import type { ReactNode } from "react";
import { Link, useNavigate } from "react-router";
import { useVenues, type VenueList } from "../../../api/academyVenues";
import { classesButton, ButtonContent } from "../../../ui/Button";
import { Chip } from "../../../ui/Chip";
import { Breadcrumb } from "../../../ui/Navigation";
import { EmptyState } from "../../../ui/Feedback";
import { useLens } from "../AcademyLayout";
import { card as cardClass, focus } from "../directory/Layout";
import { useChoose } from "./choose";
import { NEW_ACTIVITY } from "./CriteriaFields";
import { useCriteria, VENUES } from "./criteria";
import { judge, NEEDS, tariffs, VERDICTS, type Judged } from "./fit";
import { Reserved } from "./Reserved";

// Up to three venues side by side, for what one is looking for.
export function Compare() {
  const allowed = useLens();
  const request = useVenues(allowed === true);
  const c = useCriteria();
  return (
    <div className="flex min-w-0 max-w-page flex-col gap-[22px]">
      <Reserved allowed={allowed} request={request} loading="Chargement des lieux…" failure="Impossible de charger les lieux.">
        {(d) => <Table d={d} c={c} />}
      </Reserved>
    </div>
  );
}

function Table({ d, c }: { d: VenueList; c: ReturnType<typeof useCriteria> }) {
  const { choose, pending } = useChoose();
  const navigate = useNavigate();
  const venues = judge(d.venues.filter((v) => c.compare.includes(v.id)), c.people, c.needs, c.origin.point);
  const session = d.sessions.find((s) => s.id === c.session) ?? null;
  const needs = NEEDS.filter((n) => c.needs.includes(n.key)).map((n) => n.label.toLowerCase());
  const breadcrumb = <Breadcrumb items={[{ libelle: "Lieux", to: c.to() }, { libelle: "Comparer" }]} />;

  if (venues.length === 0) {
    return (
      <>
        {breadcrumb}
        <h1 className="m-0 text-[clamp(1.75rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em]">Comparer des lieux</h1>
        <EmptyState titre="Aucun lieu à comparer" sentence="Choisis-en jusqu'à trois dans la liste avec « Comparer »." action={{ libelle: "Voir les lieux", onClick: () => void navigate(c.to()) }} />
      </>
    );
  }

  const missing = (v: Judged) => (
    <Link to={`${VENUES}/${v.id}/edit`} className={`font-bold text-prune underline ${focus}`}>
      À compléter<span className="sr-only"> : {v.name}</span>
    </Link>
  );
  const rows: { title: string; cell: (v: Judged) => ReactNode }[] = [
    {
      title: `Pour ${c.people} ${c.people > 1 ? "personnes" : "personne"}`,
      cell: (v) => (
        <>
          <Chip tone={VERDICTS[v.verdict].tone}>{VERDICTS[v.verdict].label}</Chip>
          {v.verdict !== "fits" && <span className="mt-1.5 block">{v.why}</span>}
        </>
      ),
    },
    {
      title: "Places",
      cell: (v) => (v.capacity === null ? missing(v) : <><strong>{v.capacity}</strong>{v.capacity >= c.people && v.capacity - c.people < 3 && `, juste pour ${c.people}`}</>),
    },
    ...NEEDS.filter((n) => n.key !== "transport").map((n) => ({
      title: { room: "Salle", forest_garden: "Jardin-forêt", accommodation: "Dormir", kitchen: "Manger", transport: "" }[n.key],
      cell: (v: Judged) => (v[n.fact] === null ? missing(v) : v[n.fact] ? (v[n.details] as string) || "Oui" : n.key === "accommodation" || n.key === "kitchen" ? "Pas sur place" : "Non"),
    })),
    { title: `Distance de ${c.origin.name}`, cell: (v) => (v.km === null ? missing(v) : `${v.km} km`) },
    { title: "Sans voiture", cell: (v) => (v.has_public_transport === null ? missing(v) : v.has_public_transport ? v.public_transport_details || "Bus ou train à proximité" : "Pas de bus ni de train") },
    {
      title: "Coût",
      cell: (v) =>
        v.pricing.trim() ? (
          <ul className="m-0 list-none p-0">
            {tariffs(v.pricing).map((t, i) => (
              <li key={i}>
                {t.label}
                {t.amount && <> : <strong>{t.amount}</strong></>}
              </li>
            ))}
          </ul>
        ) : (
          missing(v)
        ),
    },
    { title: "Nos sessions à venir", cell: (v) => v.upcoming_count || "Aucune" },
  ];
  const line = "border-t border-encre/8";
  const side = "w-[8.5rem] max-md:sticky max-md:left-0 max-md:z-10 max-md:w-28 bg-white";

  return (
    <>
      <header>
        {breadcrumb}
        <h1 className="m-0 mt-1 text-[clamp(1.75rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em]">
          {venues.length > 1 ? `Comparer ${venues.length} lieux` : "Comparer des lieux"}
        </h1>
        <p className="m-0 mt-2 text-[15px] text-texte-discret">
          {session?.name ?? NEW_ACTIVITY} · {c.people} participant·es{needs.length > 0 && ` · ${needs.join(", ")}`}
        </p>
      </header>
      <div role="region" aria-label="Comparaison" tabIndex={0} className={`${cardClass} relative overflow-x-auto ${focus}`}>
        <table className="w-full table-fixed border-collapse text-sm leading-snug" style={{ minWidth: 130 + venues.length * 220 }}>
          <thead>
            <tr>
              <td className={side} />
              {venues.map((v) => (
                <th key={v.id} scope="col" className="p-4 text-left align-top">
                  {v.cover_url ? (
                    <img src={v.cover_url} alt="" className="mb-2.5 block h-[150px] w-full rounded-menu bg-fond-vide object-cover" />
                  ) : (
                    <span className="mb-2.5 flex h-[150px] items-center justify-center rounded-menu bg-fond-vide text-[13px] font-normal text-texte-discret">Pas encore de photo</span>
                  )}
                  <Link to={c.to(`/${v.id}`)} className={`block text-[17px] font-black text-encre underline-offset-2 ${focus}`}>
                    {v.name}
                  </Link>
                  <span className="text-[13px] font-normal text-texte-discret">{v.town}</span>
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.title}>
                <th scope="row" className={`${side} ${line} py-[13px] pl-4 pr-2 text-left align-top font-normal text-texte-discret`}>
                  {r.title}
                </th>
                {venues.map((v) => (
                  <td key={v.id} className={`${line} px-4 py-[13px] align-top [overflow-wrap:anywhere]`}>
                    {r.cell(v)}
                  </td>
                ))}
              </tr>
            ))}
            <tr>
              <td className={`${side} ${line}`} />
              {venues.map((v, i) => {
                const variant = i === 0 && v.verdict !== "unfit" ? "primary" : "secondary";
                return (
                  <td key={v.id} className={`${line} p-4`}>
                    <button type="button" aria-disabled={pending || undefined} aria-label={`Choisir ce lieu : ${v.name}`} onClick={() => choose(v, session)} className={`${classesButton(variant)} max-md:!h-11`}>
                      <ButtonContent variant={variant}>Choisir ce lieu</ButtonContent>
                    </button>
                  </td>
                );
              })}
            </tr>
          </tbody>
        </table>
      </div>
    </>
  );
}
