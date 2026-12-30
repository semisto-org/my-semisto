import { Link } from "react-router";
import { useMeetingTypes } from "../../api/meetings";
import { card as cardClass, focus } from "../academy/AcademyLayout";
import { Breadcrumb, LoadState } from "./Common";

// The recurring meetings of the hub: one card per meeting type, each opening its
// editions and its decisions register.

export function Meetings() {
  const types = useMeetingTypes();
  return (
    <div className="flex max-w-[960px] flex-col gap-6 pb-10">
      <Breadcrumb steps={[{ label: "Agenda", to: "/agenda" }]} current="Types de réunions" />
      <header>
        <h1 className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre">Types de réunions</h1>
        <p className="m-0 mt-1 max-w-2xl text-texte-discret">
          Les réunions récurrentes du hub. Chaque type garde ses éditions et ses décisions.{" "}
          <Link to="/decisions" className={`font-bold text-prune underline ${focus}`}>
            Voir toutes les décisions
          </Link>
        </p>
      </header>
      <LoadState query={types} what="Cette page">
        {types.data && types.data.length === 0 ? (
          <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">
            Aucun type de réunion pour l'instant. Ils se créent dans les{" "}
            <Link to="/hub/settings/meeting-types" className={`font-bold text-prune underline ${focus}`}>
              Réglages du hub
            </Link>
            .
          </p>
        ) : (
          <ul className="m-0 grid list-none gap-4 p-0 sm:grid-cols-2" data-testid="meeting-types">
            {types.data?.map((t) => (
              <li key={t.id} className={`${cardClass} p-5`}>
                <h2 className="m-0 text-lg font-extrabold">
                  <Link to={`/meetings/types/${t.id}`} className={`inline-flex min-h-11 items-center break-words text-prune underline ${focus}`}>
                    {t.name}
                  </Link>
                </h2>
                {t.description && <p className="m-0 mt-1 break-words text-texte-discret">{t.description}</p>}
              </li>
            ))}
          </ul>
        )}
      </LoadState>
    </div>
  );
}
