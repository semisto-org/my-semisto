import { useEffect, useRef, useState } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import type { PriceAction } from "../../api/academyPrice";
import { useCostsType, useSaveCosts, type TypeCosts } from "../../api/academyTypeCosts";
import { useMe } from "../../api/me";
import { BookedAccess, Ariane, LoadingError, focus, NotFound, AppLink } from "./Header";
import { failureMessage } from "./Prices";
import { CalculationBlock } from "./PriceCalculation";
import type { Act, Echo } from "./PriceShared";

// Le modèle de coûts d'un type d'activité, d'après le calculateur de l'écran v1
// `/academio/types/:id/edit` : les coûts habituels d'une session du type, qui
// pré-remplissent le calcul du prix de chaque nouvelle session (elle s'ajuste
// ensuite). C'est le calculateur d'une session, sans prix à appliquer : un seul
// bouton enregistre tout le modèle (PATCH /academio/types/:id/cost_model).

const linkClass = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
const KEY = "calcul";

export function TypeCosts() {
  const { id: raw } = useParams();
  const id = Number(raw);
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const costs = useCostsType(id, lens === true && Number.isInteger(id));

  const refuse = lens === false || (costs.error instanceof ApiError && costs.error.status === 403);
  const absent = !Number.isInteger(id) || (costs.error instanceof ApiError && costs.error.status === 404);

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <Ariane
        breadcrumbs={[
          { label: "Academy", to: "/academy" },
          { label: "Types d'activité", to: "/academy/types" },
          { label: costs.data?.type.name ?? "Type d'activité", to: Number.isInteger(id) ? `/academy/types/${id}` : undefined },
          { label: "Modèle de coûts" },
        ]}
      />
      {refuse ? (
        <BookedAccess />
      ) : absent ? (
        <NotFound return_to="/academy/types" />
      ) : costs.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du modèle de coûts…
        </p>
      ) : costs.isError ? (
        <LoadingError what="le modèle de coûts" retry={() => void costs.refetch()} />
      ) : (
        <Content id={id} costs={costs.data} />
      )}
    </div>
  );
}

function Content({ id, costs }: { id: number; costs: TypeCosts }) {
  const t = costs.type;
  const write = useSaveCosts(id);
  const title = useRef<HTMLHeadingElement>(null);
  const [error, setError] = useState<Echo>(null);
  const [done, setDone] = useState<Echo>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);

  // Vidée puis reposée : la même phrase deux fois de suite s'annonce encore.
  const confirm = (message: string) => {
    setDone(null);
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setDone({ key: KEY, message }), 50);
  };

  // Seul geste : « calcul » (enregistrer le modèle). Le calculateur le demande
  // comme pour une session ; ici il part vers le modèle du type.
  const act: Act = (g: PriceAction, success, _key, back) => {
    if (write.isPending || g.gesture !== "calcul") return;
    setError(null);
    write.mutate(g.fields, {
      onSuccess: (answer) => {
        confirm(typeof success === "string" ? success : success(answer));
      },
      onError: (e) => {
        setDone(null);
        setError({ key: KEY, message: failureMessage(e) });
        const active = document.activeElement;
        if (!active || active === document.body || !active.isConnected) document.getElementById(back)?.focus();
      },
    });
  };
  const echos = (key: string) => ({ refusal: error?.key === key ? error.message : null, ok: done?.key === key ? done.message : "" });

  return (
    <>
      <header className="flex min-w-0 flex-col gap-1">
        <h1 ref={title} tabIndex={-1} className="m-0 break-words text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight text-encre focus:outline-none">
          Modèle de coûts
        </h1>
        <p className="m-0 max-w-2xl text-encre-douce">
          Les coûts habituels d'une session de « <span className="font-bold">{t.name}</span> ». Chaque nouvelle session part de ce modèle dans son calcul du prix, puis s'ajuste.
        </p>
      </header>
      <ul aria-label="Autour du modèle de coûts" className="m-0 -mt-3 flex list-none flex-wrap gap-x-5 p-0 text-sm">
        <li>
          <AppLink url={costs.links.record_sheet} className={linkClass}>
            Fiche du type d'activités
          </AppLink>
        </li>
        <li>
          <AppLink url={costs.links.activity} className={linkClass}>
            Voir les sessions de ce type d'activités
          </AppLink>
        </li>
      </ul>
      <CalculationBlock template page={{ calculation: costs.calculation, base: null }} busy={write.isPending} can_act={act} echos={echos} />
    </>
  );
}
