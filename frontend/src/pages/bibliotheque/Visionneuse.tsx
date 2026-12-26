import { useCallback, useEffect, useRef, useState } from "react";
import { useQueryClient, type QueryKey } from "@tanstack/react-query";
import { Link, useNavigate, useParams } from "react-router";
import { useMe } from "../../api/me";
import { tailleLisible } from "../../api/envoiDirect";
import {
  lienDansLaBibliotheque,
  useConvertToPdf,
  useDeplacerElements,
  useDocumentBibliotheque,
  useJeterElements,
  useLienBibliotheque,
  useNouvelleVersion,
  useRenommerElement,
  useUploadBibliotheque,
  type DetailCommun,
  type DetailFichier,
  type ItemBibliotheque,
} from "../../api/bibliotheque";
import { Button, ContenuBouton, IconButton, classesBouton } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { PanneauDeplacer, PanneauRenommer, raisonDuRefus } from "./GestesBibliotheque";
import { genre as genreDe, meta as metaDe, Pastille, quandLisible } from "./Bibliotheque";

const genre_ = (f: DetailFichier) => genreDe({ id: f.id, title: f.title, type: "upload", created_at: "", updated_at: "", file: f.file }).nom;
import { EditeurCollab } from "../../collab/EditeurCollab";
import { PageHeader } from "../../ui/PageHeader";
import { Skeleton } from "../../ui/Retours";
import { BandeauAnnonce, useAnnonceRecue } from "./annonceRecue";
import { Commentaires, corpsRiche } from "../projet/FilDuRecording";

type Genre = "document" | "fichier" | "lien";

export function VisionneuseDocument() {
  return <Visionneuse genre="document" />;
}
export function VisionneuseFichier() {
  return <Visionneuse genre="fichier" />;
}
export function VisionneuseLien() {
  return <Visionneuse genre="lien" />;
}

function Visionneuse({ genre }: { genre: Genre }) {
  const { id } = useParams();
  const doc = useDocumentBibliotheque(genre === "document" ? id : undefined);
  const fichier = useUploadBibliotheque(genre === "fichier" ? id : undefined);
  const lien = useLienBibliotheque(genre === "lien" ? id : undefined);
  const query = genre === "document" ? doc : genre === "fichier" ? fichier : lien;
  const [texte, setTexte] = useState("");
  const annonceRecue = useAnnonceRecue();
  const [annonce, setAnnonce] = useState("");
  const minuteur = useRef<number | undefined>(undefined);
  // Emptied first, so that the same sentence twice in a row is read out again.
  const annoncer = useCallback((t: string) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  // The key each viewer query is cached under (api/bibliotheque.ts).
  const cles: readonly QueryKey[] = [[ "bibliotheque", genre === "fichier" ? "upload" : genre, id ?? "" ]];

  if (query.isLoading) {
    return (
      <div className="max-w-page">
        <Skeleton label="Chargement du contenu" lignes={8} />
      </div>
    );
  }
  if (query.error || !query.data) {
    return <p className="m-0 text-encre">Ce contenu est introuvable.</p>;
  }

  return <Fiche key={`${genre}-${id}`} genre={genre} data={query.data} cles={cles} annonceRecue={annonceRecue} annonce={annonce} annoncer={annoncer} texte={texte} setTexte={setTexte} />;
}

function Fiche({
  genre,
  data,
  cles,
  annonceRecue,
  annonce,
  annoncer,
  texte,
  setTexte,
}: {
  genre: Genre;
  data: DetailCommun;
  cles: readonly QueryKey[];
  annonceRecue: string | null;
  annonce: string;
  annoncer: (t: string) => void;
  texte: string;
  setTexte: (t: string) => void;
}) {
  const { data: me } = useMe();
  const navigate = useNavigate();
  const renommer = useRenommerElement();
  const deplacer = useDeplacerElements();
  const jeter = useJeterElements();
  const nouvelleVersion = useNouvelleVersion();
  const convert = useConvertToPdf();
  const versionRef = useRef<HTMLInputElement>(null);
  const [panneau, setPanneau] = useState<"renommer" | "deplacer" | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [avis, setAvis] = useState<string | null>(null);
  const [progres, setProgres] = useState(0);
  const parentId = data.parent_id;
  const fichier = genre === "fichier" ? (data as unknown as DetailFichier) : null;
  const telecharger = fichier?.file?.download_url ?? null;
  const ouvrirAPart = fichier?.file?.preview_url ?? null;

  // The conversion runs in the background: say so when the PDF has arrived, and
  // reread the folder, where the file changed name and type.
  const qc = useQueryClient();
  const conversion = fichier?.pdf_conversion?.state ?? null;
  const previousConversion = useRef(conversion);
  useEffect(() => {
    const before = previousConversion.current;
    previousConversion.current = conversion;
    if (before !== "pending" || conversion !== null) return;
    setAvis("Converti en PDF. Le fichier Word reste dans les versions précédentes.");
    void qc.invalidateQueries({ queryKey: [ "bibliotheque" ] });
  }, [conversion, qc]);

  // ← et → passent au voisin, comme dans la visionneuse de Claudy (sauf en écrivant).
  useEffect(() => {
    const touche = (e: KeyboardEvent) => {
      const cible = e.target instanceof Element ? e.target : null;
      if (e.altKey || e.metaKey || e.ctrlKey || cible?.closest("input, textarea, select, [contenteditable=true], [role=textbox]")) return;
      const voisin = e.key === "ArrowLeft" ? data.previous : e.key === "ArrowRight" ? data.next : null;
      if (voisin) navigate(lienDansLaBibliotheque(voisin));
    };
    window.addEventListener("keydown", touche);
    return () => window.removeEventListener("keydown", touche);
  }, [data.previous, data.next, navigate]);

  const filAriane = data.breadcrumb
    ? [
        ...data.breadcrumb.map((m, i) => ({ libelle: m.title, to: i === 0 ? "/bibliotheque" : `/bibliotheque/dossiers/${m.id}` })),
        { libelle: data.title },
      ]
    : [];

  const mettreALaCorbeille = () =>
    jeter.mutate([ data.id ], {
      onSuccess: () => navigate(`/bibliotheque/dossiers/${parentId}`, { state: { annonce: `« ${data.title} » mis à la corbeille.` } }),
      onError: (e) => setAvis(raisonDuRefus(e)),
    });

  const envoyerVersion = (f: File | undefined) => {
    if (!f || !me?.current_hub?.id) return;
    setAvis(null);
    setProgres(0);
    nouvelleVersion.mutate(
      { id: data.id, hubId: me.current_hub.id, fichier: f, progres: setProgres },
      {
        onSuccess: () => setAvis(`Nouvelle version envoyée : ${f.name}. L'ancienne reste dans l'historique.`),
        onError: (e) => setAvis(raisonDuRefus(e)),
      },
    );
  };

  const convertToPdf = () => {
    setAvis(null);
    convert.mutate(data.id, { onError: (e) => setAvis(raisonDuRefus(e)) });
  };

  // La fiche se présente comme sa ligne dans le dossier : pastille de type et
  // « PDF · 2,4 Mo · ajouté par … ».
  const commeElement = {
    id: data.id,
    title: data.title,
    type: genre === "document" ? "document" : genre === "lien" ? "cloud_link" : "upload",
    created_at: data.created_at ?? "",
    updated_at: (data as unknown as { updated_at?: string }).updated_at ?? data.created_at ?? "",
    creator: data.creator ?? null,
    file: fichier?.file ?? undefined,
  } as ItemBibliotheque;

  return (
    <div className="flex max-w-page flex-col gap-sections pb-10 lg:flex-row">
      <section className="min-w-0 flex-1">
        <div>
          <BandeauAnnonce texte={annonceRecue} />
          <PageHeader
            title={
              <span className="flex min-w-0 items-center gap-3">
                <Pastille item={commeElement} />
                <span className="min-w-0">{data.title}</span>
              </span>
            }
            breadcrumb={filAriane}
            meta={metaDe(commeElement)}
            actions={
              <>
                {telecharger && (
                  <a href={telecharger} className={classesBouton("primary", true)}>
                    <ContenuBouton variante="primary" enTete icone={<Icon name="telecharger" size={15} />}>
                      Télécharger
                    </ContenuBouton>
                  </a>
                )}
                {ouvrirAPart && (
                  <a href={ouvrirAPart} target="_blank" rel="noreferrer" className={classesBouton("secondary", true)}>
                    Ouvrir à part
                  </a>
                )}
                {data.position && data.position.total > 1 && (
                  <span className="flex items-center gap-2">
                    <IconButton
                      label="Élément précédent"
                      disabled={!data.previous}
                      onClick={() => data.previous && navigate(lienDansLaBibliotheque(data.previous))}
                    >
                      <Icon name="chevronGauche" />
                    </IconButton>
                    <span className="sr-only">
                      {data.position.index} sur {data.position.total}
                    </span>
                    <IconButton label="Élément suivant" disabled={!data.next} onClick={() => data.next && navigate(lienDansLaBibliotheque(data.next))}>
                      <Icon name="chevronDroite" />
                    </IconButton>
                  </span>
                )}
              </>
            }
          />
        </div>
        {avis && (
          <p role="status" className="mb-0 mt-4 rounded-xl bg-tuile-lavande px-4 py-3 text-sm font-semibold text-encre">
            {avis}
          </p>
        )}
        {nouvelleVersion.isPending && <progress aria-label="Envoi de la nouvelle version" max={1} value={progres} className="mt-4 block h-2 w-full max-w-sm" />}
        {panneau === "renommer" && (
          <div className="mt-4">
            <PanneauRenommer
              item={{ id: data.id, title: data.title, type: genre === "fichier" ? "upload" : genre }}
              envoi={renommer.isPending}
              erreur={erreur}
              onAnnuler={() => setPanneau(null)}
              onValider={(t) =>
                renommer.mutate(
                  { id: data.id, title: t },
                  { onSuccess: () => (setPanneau(null), setAvis(`Renommé en « ${t} ».`)), onError: (e) => setErreur(raisonDuRefus(e)) },
                )
              }
            />
          </div>
        )}
        {panneau === "deplacer" && (
          <div className="mt-4">
            <PanneauDeplacer
              nom={`« ${data.title} »`}
              ids={[ data.id ]}
              dossierCourant={parentId}
              envoi={deplacer.isPending}
              erreur={erreur}
              onAnnuler={() => setPanneau(null)}
              onValider={(dossierId) =>
                deplacer.mutate(
                  { ids: [ data.id ], folderId: dossierId },
                  {
                    onSuccess: (r) => (setPanneau(null), setAvis(`Déplacé dans « ${r.folder.title} ».`)),
                    onError: (e) => setErreur(raisonDuRefus(e)),
                  },
                )
              }
            />
          </div>
        )}

        <div className="mt-6">
          {genre === "document" && me && "subject_id" in data && (
            <EditeurCollab
              subjectType="Document"
              subjectId={(data as unknown as { subject_id: number }).subject_id}
              recordingId={data.id}
              user={{ id: me.id, name: me.name }}
              writable={data.writable}
              initialHtml={(data as unknown as { body_html: string | null }).body_html}
              placeholder="Écrire le document…"
            />
          )}
          {fichier?.pdf_conversion?.available && data.writable ? (
            <WordFile state={conversion} busy={nouvelleVersion.isPending || convert.isPending} onConvert={convertToPdf} />
          ) : genre === "fichier" && <ApercuFichierCadre file={(data as unknown as { file: { preview_url?: string | null; content_type?: string; url?: string } | null }).file} title={data.title} />}
          {genre === "lien" && (
            <div className="rounded-2xl border border-encre/10 bg-white p-6">
              <p className="m-0 text-texte-discret">Lien {(data as unknown as { service: string | null }).service || "externe"}</p>
              <a href={(data as unknown as { url: string }).url} target="_blank" rel="noreferrer" className="mt-2 inline-block break-all font-semibold text-prune underline-offset-2 hover:underline">
                {(data as unknown as { url: string }).url}
              </a>
              {(data as unknown as { notes_html: string | null }).notes_html && (
                <div className={`${corpsRiche} mt-4`} dangerouslySetInnerHTML={{ __html: (data as unknown as { notes_html: string | null }).notes_html || "" }} />
              )}
            </div>
          )}
        </div>
      </section>

      <aside className="w-full lg:w-80">
        <div className="sticky top-0 flex max-h-screen flex-col gap-5 overflow-y-auto pt-5 lg:pt-0">
          <p role="status" className="sr-only">
            {annonce}
          </p>
          <Details
            genre={genre}
            data={data}
            fichier={fichier}
            onRenommer={() => (setErreur(null), setPanneau("renommer"))}
            onDeplacer={() => (setErreur(null), setPanneau("deplacer"))}
            onNouvelleVersion={fichier ? () => versionRef.current?.click() : undefined}
            onCorbeille={mettreALaCorbeille}
            occupe={jeter.isPending || nouvelleVersion.isPending || convert.isPending || conversion === "pending"}
          />
          {fichier && (
            <input
              ref={versionRef}
              type="file"
              className="sr-only"
              aria-label="Fichier de la nouvelle version"
              onChange={(e) => {
                envoyerVersion(e.target.files?.[0]);
                e.target.value = "";
              }}
            />
          )}
          {me?.current_hub && (
            <section className="rounded-2xl border border-encre/10 bg-white p-4">
            <Commentaires
              cible={{
                ...data,
                projet: { hub_id: me.current_hub.id, writable: data.writable },
                recordingId: data.id,
                cles,
                genre,
              }}
              annoncer={annoncer}
              texte={texte}
              setTexte={setTexte}
            />
            </section>
          )}
        </div>
      </aside>
    </div>
  );
}

// A Word file has no preview: its place offers to turn it into a PDF, which has one.
function WordFile({ state, busy, onConvert }: { state: "pending" | "failed" | null; busy: boolean; onConvert: () => void }) {
  const pending = state === "pending";
  return (
    <section aria-labelledby="word-title" className="flex flex-col items-start gap-4 rounded-2xl border border-encre/10 bg-white p-6">
      <div>
        <h2 id="word-title" className="m-0 text-lg font-black text-encre">
          Pas d'aperçu pour un fichier Word
        </h2>
        <p className="mb-0 mt-1 max-w-prose text-texte-discret">
          Convertis-le en PDF pour le lire ici. Le PDF prend sa place, et le fichier Word reste à télécharger dans les versions précédentes.
        </p>
      </div>
      {state === "failed" && (
        <p role="alert" className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm font-semibold text-encre">
          La conversion n'a pas abouti. Le fichier Word est intact.
        </p>
      )}
      <Button onClick={onConvert} disabled={busy || pending} icone={<Icon name="transfer" size={15} />}>
        {pending ? "Conversion en cours…" : state === "failed" ? "Réessayer la conversion" : "Convertir en PDF"}
      </Button>
    </section>
  );
}

// Une image, un PDF ou une vidéo se montrent sur un fond sombre, comme dans une
// visionneuse ; le reste garde la page claire.
function ApercuFichierCadre(props: { file: { preview_url?: string | null; content_type?: string; url?: string } | null; title: string }) {
  const type = props.file?.content_type ?? "";
  const sombre = type.startsWith("image/") || type === "application/pdf" || type.startsWith("video/");
  if (!sombre) return <ApercuFichier {...props} />;
  return (
    <div className="flex justify-center rounded-2xl bg-encre p-4">
      <ApercuFichier {...props} />
    </div>
  );
}

function ApercuFichier({ file, title }: { file: { preview_url?: string | null; content_type?: string; url?: string } | null; title: string }) {
  if (!file) return <p className="text-texte-discret">Aucun fichier.</p>;
  const type = file.content_type ?? "";
  const src = file.preview_url ?? file.url;
  if (!src) return <p className="text-texte-discret">Aperçu indisponible.</p>;
  if (type.startsWith("image/")) return <img src={src} alt={title} className="max-h-[70vh] w-auto max-w-full rounded-xl object-contain" />;
  if (type === "application/pdf") return <embed src={src} type="application/pdf" title={title} className="h-[70vh] w-full rounded-xl" />;
  if (type.startsWith("audio/")) return <audio controls src={src} className="w-full" />;
  if (type.startsWith("video/")) return <video controls src={src} className="max-h-[70vh] w-full rounded-xl" />;
  return (
    <a href={src} className="font-semibold text-prune underline-offset-2 hover:underline">
      Télécharger le fichier
    </a>
  );
}

// Le panneau « Détails » de Claudy : ce qu'est l'élément, où il vit, qui l'a
// ajouté et qui le voit, puis les gestes de qui peut écrire.
function Details({
  genre,
  data,
  fichier,
  onRenommer,
  onDeplacer,
  onNouvelleVersion,
  onCorbeille,
  occupe,
}: {
  genre: Genre;
  data: DetailCommun;
  fichier: DetailFichier | null;
  onRenommer: () => void;
  onDeplacer: () => void;
  onNouvelleVersion?: () => void;
  onCorbeille: () => void;
  occupe: boolean;
}) {
  const f = fichier?.file;
  const type = genre === "document" ? "Document" : genre === "lien" ? "Lien" : fichier ? genre_(fichier) : "Fichier";
  const lignes: [string, React.ReactNode][] = [ [ "Type", type ] ];
  if (f?.byte_size != null) lignes.push([ "Taille", tailleLisible(f.byte_size) ]);
  if (data.folder)
    lignes.push([
      "Dossier",
      <Link key="d" to={data.folder.path.length === 0 ? "/bibliotheque" : `/bibliotheque/dossiers/${data.folder.id}`} className="font-bold text-prune underline-offset-2 hover:underline">
        {[ ...data.folder.path.slice(1), data.folder.title ].join(" › ") || data.folder.title}
      </Link>,
    ]);
  if (data.created_at) lignes.push([ "Ajouté", `${quandLisible(data.created_at)}${data.creator ? ` par ${data.creator.name}` : ""}` ]);
  if (f?.filename && f.filename !== data.title) lignes.push([ "Nom d'origine", f.filename ]);
  lignes.push([
    "Accès",
    data.access ? `réservé à ${data.access.groups.map((g) => g.name).join(", ")}` : "tous les membres actifs du collectif",
  ]);
  return (
    <section aria-labelledby="details-titre" className="rounded-2xl border border-encre/10 bg-white p-4">
      <h2 id="details-titre" className="m-0 mb-2 text-lg font-black text-encre">
        Détails
      </h2>
      <dl className="m-0 text-sm">
        {lignes.map(([cle, valeur]) => (
          <div key={cle} className="grid grid-cols-[7rem_1fr] gap-x-3 border-t border-encre/10 py-2.5 first:border-t-0">
            <dt className="text-texte-discret">{cle}</dt>
            <dd className="m-0 min-w-0 text-encre [overflow-wrap:anywhere]">{valeur}</dd>
          </div>
        ))}
      </dl>
      {fichier?.versions && fichier.versions.length > 0 && (
        <details className="mt-3 text-sm">
          <summary className="cursor-pointer font-bold text-encre">
            {fichier.versions.length === 1 ? "1 version précédente" : `${fichier.versions.length} versions précédentes`}
          </summary>
          <ul className="m-0 mt-2 list-none p-0 text-texte-discret">
            {fichier.versions.map((v) => (
              <li key={v.id} className="border-t border-encre/10 py-2.5 first:border-t-0">
                <span className="block text-encre [overflow-wrap:anywhere]">{v.filename}</span>
                <span className="block">
                  {quandLisible(v.created_at)}
                  {v.author ? ` par ${v.author}` : ""}
                </span>
                {v.download_url && (
                  <a href={v.download_url} className="inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline lg:min-h-0">
                    Télécharger<span className="sr-only"> {v.filename}</span>
                  </a>
                )}
              </li>
            ))}
          </ul>
        </details>
      )}
      {data.writable && (
        <div className="mt-4 flex flex-wrap gap-2 border-t border-encre/10 pt-4">
          <Button onClick={onRenommer} icone={<Icon name="crayon" size={15} />}>Renommer</Button>
          <Button onClick={onDeplacer} icone={<Icon name="deplacer" size={15} />}>Déplacer</Button>
          {onNouvelleVersion && (
            <Button onClick={onNouvelleVersion} disabled={occupe} icone={<Icon name="envoyer" size={15} />}>
              Nouvelle version
            </Button>
          )}
          <Button variant="danger" onClick={onCorbeille} disabled={occupe} icone={<Icon name="corbeille" size={15} />}>
            Corbeille
          </Button>
        </div>
      )}
    </section>
  );
}
