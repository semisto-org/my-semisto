import { useState, type ReactNode } from "react";
import { Link } from "react-router";
import type { HomeNotebook, HomeSemos } from "../../api/home";
import { montant } from "../../lib/semos";
import { classesBouton, ContenuBouton } from "../../ui/Button";
import { Card } from "../../ui/Card";

// Shared « Ton espace » cards (Mes Semos, Nouveaux Carnets) used on the single
// home `/` and on the member-space portal `/member`.

const muted = "m-0 text-courant text-texte-discret";
const textLink =
  "inline-flex min-h-11 items-center self-start text-corps font-bold text-prune underline underline-offset-2 hover:text-encre focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const button = (variant: "primary" | "secondary") => `${classesBouton(variant)} max-md:h-11`;
const smallLink =
  "inline-flex min-h-11 items-center text-courant font-bold text-prune underline underline-offset-2 hover:text-encre focus-visible:outline-2 focus-visible:outline-prune";

const appPath = (url: string) => url.replace(/^\/app(?=\/)/, "");

function CardActions({ children }: { children: ReactNode }) {
  return <div className="mt-auto flex flex-wrap items-center gap-x-4 gap-y-2 pt-1">{children}</div>;
}

export function SemosCard({ semos }: { semos: HomeSemos }) {
  return (
    <Card as="article" titre="Mes Semos" niveau={3} className="flex flex-col gap-2.5" data-testid="accueil-semos">
      {semos.state === "activate" ? (
        <>
          <p className={muted}>Accepte la charte et ton portefeuille reçoit ses premiers Semos.</p>
          <CardActions>
            <Link to="/semos/charter" className={button("primary")}>
              <ContenuBouton variante="primary">Activer mon portefeuille</ContenuBouton>
            </Link>
            <Link to="/semos/guide" className={smallLink}>
              Le guide
            </Link>
          </CardActions>
        </>
      ) : (
        <>
          <p className="m-0 text-chiffre font-black leading-none tabular-nums text-encre">
            {montant(semos.balance_cents)} <span className="text-h3-carte">Semos</span>
          </p>
          {semos.month_gain_cents > 0 && (
            <p className={muted}>
              {montant(semos.month_gain_cents, { signe: true })} ce mois-ci
              {semos.month_gain_reason && <>, dernier gain : {semos.month_gain_reason}</>}
            </p>
          )}
          <CardActions>
            <Link to="/marketplace?filter=semisto" className={button("secondary")}>
              Dépenser mes Semos
            </Link>
            <Link to="/semos/send" className={smallLink}>
              Envoyer
            </Link>
            <Link to="/semos/guide" className={smallLink}>
              Le guide
            </Link>
          </CardActions>
        </>
      )}
    </Card>
  );
}

function Cover({ src, title }: { src: string | null; title: string }) {
  const [failed, setFailed] = useState(false);
  const tile = "h-14 w-14 flex-none rounded-icone bg-tuile-pousse";
  if (!src || failed) {
    return (
      <span aria-hidden="true" className={`${tile} flex items-center justify-center text-h3-carte font-black text-ton-succes`} data-testid="carnet-tuile">
        {title.trim().charAt(0).toUpperCase()}
      </span>
    );
  }
  return (
    <img
      src={src}
      alt=""
      loading="lazy"
      ref={(img) => {
        if (img?.complete && img.naturalWidth === 0 && img.currentSrc) setFailed(true);
      }}
      onError={() => setFailed(true)}
      className={`${tile} object-cover object-top`}
    />
  );
}

export function NotebooksCard({ notebooks }: { notebooks: HomeNotebook[] }) {
  return (
    <Card as="article" titre="Nouveaux Carnets" niveau={3} className="flex flex-col gap-1" data-testid="accueil-carnets">
      <ul className="m-0 flex list-none flex-col p-0">
        {notebooks.map((notebook) => (
          <li key={notebook.id} className="border-t border-encre/10 first:border-t-0">
            <Link
              to={appPath(notebook.url)}
              className="flex min-h-11 items-center gap-3.5 py-3 text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
              data-testid="accueil-carnet"
            >
              <Cover src={notebook.cover} title={notebook.title} />
              <span className="min-w-0">
                <b className="block text-corps font-bold [overflow-wrap:anywhere]">{notebook.title}</b>
                {notebook.authors && <span className={`block ${muted}`}>{notebook.authors}</span>}
              </span>
            </Link>
          </li>
        ))}
      </ul>
      <Link to="/member/notebooks" className={`${textLink} mt-auto`}>
        Tous les Carnets
      </Link>
    </Card>
  );
}

export function MissionsFooter() {
  return (
    <p className="m-0 border-t border-encre/10 pt-5 text-courant text-encre-douce" data-testid="accueil-missions">
      Envie de t'impliquer davantage dans ton hub ?{" "}
      <Link to="/member/missions" className="inline-flex min-h-11 items-center font-bold text-prune underline underline-offset-2 hover:text-encre focus-visible:outline-2 focus-visible:outline-prune">
        Découvre les missions bénévoles
      </Link>
      .
    </p>
  );
}
