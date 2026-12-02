import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { dateEtHeure, usePageFil, useRepondre, type PageFil } from "../../api/academyExperienceMessages";
import { useMe } from "../../api/me";
import { bouton, CadreVolet, carte, focus, messagesErreur, Refus } from "./ExperienceCommun";

// Semisto Experience, un fil relais vu par la coordination, d'après l'écran
// v1 `/academio/experience/messages/:id` : les messages entre l'inscrit·e et
// le ou la formateur·rice, et la réponse à l'inscrit·e à la place du ou de la
// formateur·rice (qui en reçoit une copie cachée).

const champ = `min-h-11 w-full rounded-xl border border-loam-900/20 bg-white px-3 text-[15px] text-loam-900 ${focus}`;
const etiquette = "text-sm font-bold text-loam-800";

const REFUS: Record<string, string> = {
  participant_without_email: "Cet inscrit n'a pas d'adresse email : la coordination peut le joindre autrement.",
  relay_closed: "Ce fil est fermé : l'inscription est annulée ou la session n'a plus de formateur.",
};

export function ExperienceFil() {
  const id = Number(useParams().id);
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const page = usePageFil(id, lentille === true);
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, setAnnonce] = useState("");
  const p = page.data;
  const introuvable = page.error instanceof ApiError && page.error.status === 404;

  // À l'arrivée sur un fil, le focus va au titre (comme la page d'une date) : on sait où l'on est.
  const posee = useRef<number | null>(null);
  useEffect(() => {
    if (!p || posee.current === id) return;
    posee.current = id;
    titre.current?.focus();
  }, [p, id]);

  if (introuvable) {
    return (
      <div className="flex max-w-[1280px] flex-col gap-4">
        <h1 className="m-0 text-2xl font-black text-loam-900">Fil introuvable</h1>
        <p className="m-0 text-loam-700">Ce fil n'existe pas dans ce hub.</p>
        <Link to="/academy/experience/messages" className={`inline-flex min-h-11 items-center self-start font-bold text-brand-700 underline ${focus}`}>
          Retour aux messages
        </Link>
      </div>
    );
  }

  return (
    <CadreVolet
      titre={p ? `Messages avec ${p.fil.inscrit}` : "Messages"}
      miette={p ? p.fil.inscrit : "Fil"}
      parent={{ libelle: "Messages", vers: "/academy/experience/messages" }}
      actif="conversations"
      quoi="du fil"
      lentille={lentille}
      requete={page}
      annonce={annonce}
      titreRef={titre}
      sousTitre={
        p && (
          <p className="m-0 -mt-3 break-words text-loam-700">
            {p.fil.session}
            {p.fil.formateur && ` · formateur·rice : ${p.fil.formateur}`}
          </p>
        )
      }
    >
      {p && (
        <>
          <Messages p={p} />
          <Repondre
            p={p}
            envoye={setAnnonce}
          />
        </>
      )}
    </CadreVolet>
  );
}

function Messages({ p }: { p: PageFil }) {
  if (p.messages.length === 0) return <p className={`${carte} m-0 p-6 text-loam-700`}>Aucun message échangé pour l'instant.</p>;
  return (
    <section aria-label="Messages du fil" className={`${carte} p-4 sm:p-5`}>
      <ol className="m-0 flex list-none flex-col gap-4 p-0">
        {p.messages.map((m) => {
          const recu = m.sens === "to_trainer";
          return (
            <li
              key={m.id}
              id={`message-${m.id}`}
              tabIndex={-1}
              className={`rounded-2xl border border-loam-900/10 p-4 focus:outline-2 focus:outline-brand-600 ${recu ? "mr-0 bg-loam-50 sm:mr-8" : "ml-0 bg-white sm:ml-8"}`}
            >
              <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1 text-sm">
                <span className={`font-bold ${recu ? "text-brand-800" : "text-loam-900"}`}>
                  {m.de}
                  <span className="sr-only">{recu ? ", à l'attention du ou de la formateur·rice" : ", à l'inscrit·e"}</span>
                </span>
                <span className="text-loam-600">{dateEtHeure(m.le)}</span>
              </div>
              {m.objet && <p className="m-0 mt-1 break-words font-bold text-loam-800">{m.objet}</p>}
              <p className="m-0 mt-1 whitespace-pre-line break-words text-[15px] text-loam-800">{m.corps}</p>
              {m.pieces_jointes && <p className="m-0 mt-2 text-sm text-loam-600">{m.pieces_jointes}</p>}
            </li>
          );
        })}
      </ol>
    </section>
  );
}

// Après l'envoi, le focus reste sur « Envoyer » ; l'envoi est annoncé.
function Repondre({ p, envoye }: { p: PageFil; envoye: (annonce: string) => void }) {
  const repondre = useRepondre(p.fil.id);
  const [objet, setObjet] = useState("");
  const [corps, setCorps] = useState("");
  const [manque, setManque] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  // La confirmation près du bouton (l'annonce, elle, passe par la ligne d'état de la page).
  const [confirme, setConfirme] = useState<string | null>(null);
  const corpsRef = useRef<HTMLTextAreaElement>(null);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (repondre.isPending) return;
    setErreur(null);
    setConfirme(null);
    const vide = !corps.trim();
    setManque(vide);
    if (vide) {
      corpsRef.current?.focus();
      return;
    }
    repondre.mutate(
      { subject: objet.trim(), body: corps },
      {
        onSuccess: (r) => {
          setObjet("");
          setCorps("");
          setConfirme(r.annonce);
          envoye(r.annonce);
        },
        onError: (x) =>
          setErreur(
            `Pas envoyé : ${x instanceof ApiError && REFUS[x.code] ? REFUS[x.code] : messagesErreur(x, "le message n'est pas parti. Réessaie.").join(" ")}`,
          ),
      },
    );
  };

  return (
    <section aria-labelledby="fil-repondre" className={`${carte} flex flex-col gap-3 p-4 sm:p-5`}>
      <h2 id="fil-repondre" className="m-0 text-lg font-bold text-loam-900">
        Répondre à la place du ou de la formateur·rice
      </h2>
      {p.reponse.possible ? (
        <form onSubmit={envoyer} noValidate aria-labelledby="fil-repondre" aria-describedby="fil-repondre-aide" className="flex flex-col gap-3">
          <p id="fil-repondre-aide" className="m-0 text-sm text-loam-600">
            Ton message part à {p.fil.inscrit} au nom de la coordination Semisto, sans montrer ton adresse. Le ou la formateur·rice en reçoit une copie
            et le retrouve dans son fil.
          </p>
          <div className="flex flex-col gap-1">
            <label htmlFor="fil-objet" className={etiquette}>
              Objet (facultatif)
            </label>
            <input id="fil-objet" maxLength={160} value={objet} onChange={(e) => setObjet(e.target.value)} className={champ} />
          </div>
          <div className="flex flex-col gap-1">
            <label htmlFor="fil-corps" className={etiquette}>
              Message
            </label>
            <textarea
              ref={corpsRef}
              id="fil-corps"
              rows={6}
              required
              aria-required="true"
              aria-invalid={manque || undefined}
              aria-describedby={manque ? "fil-corps-erreur" : undefined}
              value={corps}
              onChange={(e) => {
                setCorps(e.target.value);
                setConfirme(null);
              }}
              className={`${champ} py-2`}
            />
            {manque && (
              <p id="fil-corps-erreur" className="m-0 text-sm font-bold text-brand-700">
                Message : à remplir.
              </p>
            )}
          </div>
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={repondre.isPending || undefined} className={`${bouton} bg-brand-600 text-white`}>
              {repondre.isPending ? "Envoi…" : "Envoyer"}
            </button>
            {erreur && <Refus>{erreur}</Refus>}
            {confirme && !erreur && (
              <p className="m-0 font-bold text-success-700" data-testid="reponse-envoyee">
                {confirme}
              </p>
            )}
          </div>
        </form>
      ) : (
        <p className="m-0 font-bold text-amber-800">{p.reponse.refus}</p>
      )}
    </section>
  );
}
