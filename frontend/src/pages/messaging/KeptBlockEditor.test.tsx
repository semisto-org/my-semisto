import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { createRef } from "react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { RichEditor, type EditorHandle } from "./RichEditor";
import { sanitize, keepableBody, emptyBody } from "./rich";

// L'éditeur garde TOUT le contenu ActionText de la v1 : une pièce jointe de toute
// nature (fichier, image, note vocale, fichier introuvable, filet horizontal, image
// distante), un tableau, des cases à cocher. Après l'édition d'un mot, le HTML
// ressorti porte les mêmes pièces, avec leur sgid, leurs attributs et leur légende.

afterEach(cleanup);

const FILE_CLASS = `<action-text-attachment sgid="BAhfichier" content-type="application/pdf" filename="devis.pdf" filesize="4096" caption="Le devis signé" presentation="gallery"></action-text-attachment>`;
const IMAGE = `<action-text-attachment sgid="BAhimage" content-type="image/png" filename="plan.png" filesize="2048" url="/rails/active_storage/blobs/redirect/abc/plan.png" width="640" height="480"></action-text-attachment>`;
const VOICE_NOTE_CLASS = `<action-text-attachment sgid="BAhvoix" content-type="audio/webm" filename="note.webm" filesize="9000" url="/rails/active_storage/blobs/redirect/def/note.webm"></action-text-attachment>`;
const NOT_FOUND_CLASS = `<action-text-attachment sgid="BAhperdu" filename="Pièce jointe introuvable"></action-text-attachment>`;
const RULE_CLASS = `<action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment>`;
const REMOTE_CLASS = `<action-text-attachment content-type="image/jpeg" url="https://exemple.org/haie.jpg" width="100" height="80"></action-text-attachment>`;
const TABLE = `<table><tbody><tr><th>Arbre</th><th>Nombre</th></tr><tr><td colspan="2">Pommier</td></tr></tbody></table>`;
const CHECKBOXES = `<ul __lexicallisttype="check"><li role="checkbox" tabindex="-1" aria-checked="true">Pailler</li><li role="checkbox" tabindex="-1" aria-checked="false">Tailler</li></ul>`;

const records = (html: string) => [...new DOMParser().parseFromString(html, "text/html").querySelectorAll("action-text-attachment")];
const attributes = (p: Element) => Object.fromEntries([...p.attributes].map((a) => [a.name, a.value]));

function moveUp(initial: string, advance = true) {
  const ref = createRef<EditorHandle>();
  const onChange = vi.fn();
  render(<RichEditor ref={ref} id="g" label="Texte" initial={initial} onChange={onChange} advance={advance} />);
  return { ref, onChange, zone: screen.getByRole("textbox", { name: "Texte" }) };
}

describe("aller-retour : une édition d'un mot garde chaque pièce telle quelle", () => {
  const body = `<p>Bonjour</p>${FILE_CLASS}${IMAGE}${VOICE_NOTE_CLASS}${NOT_FOUND_CLASS}${RULE_CLASS}${REMOTE_CLASS}${TABLE}${CHECKBOXES}`;

  it("ressort les mêmes pièces, avec sgid, attributs et légende", () => {
    const { ref, zone, onChange } = moveUp(body);
    const paragraph = zone.querySelector("p")!;
    paragraph.firstChild!.textContent = "Bonsoir";
    fireEvent.input(zone);
    const output = ref.current!.html();
    expect(output).toContain("<p>Bonsoir</p>");
    expect(onChange).toHaveBeenCalled();

    const before = records(body).map(attributes);
    const after = records(output).map(attributes);
    expect(after).toEqual(before);
    expect(after[0]).toMatchObject({ sgid: "BAhfichier", caption: "Le devis signé", presentation: "gallery", filename: "devis.pdf" });
    expect(after[4]).toMatchObject({ "content-type": "application/vnd.actiontext.horizontal-divider", content: "<hr>" });
    // Aucune parure de l'éditeur ne part avec le HTML.
    expect(output).not.toContain("contenteditable");
    expect(output).not.toContain("data-piece");
    expect(output).not.toContain("aria-label");
    expect(output).not.toContain("<button");
    expect(output).not.toContain("<audio");
    // Le tableau et les cases traversent aussi.
    expect(output).toContain(TABLE);
    expect(output).toContain(CHECKBOXES);
  });

  it("garde les pièces et le tableau même sans le mode avancé (un message, une carte)", () => {
    const { ref } = moveUp(`<p>x</p>${VOICE_NOTE_CLASS}${RULE_CLASS}`, false);
    expect(records(ref.current!.html()).map(attributes)).toEqual(records(`${VOICE_NOTE_CLASS}${RULE_CLASS}`).map(attributes));
  });
});

describe("chaque pièce est un bloc atomique, nommé, que l'on peut retirer", () => {
  it("n'est pas éditable, a un nom accessible et un bouton Retirer", () => {
    const { zone } = moveUp(`<p>x</p>${FILE_CLASS}${VOICE_NOTE_CLASS}${RULE_CLASS}`);
    const groups = [...zone.querySelectorAll("action-text-attachment")];
    expect(groups).toHaveLength(3);
    for (const g of groups) {
      expect(g.getAttribute("contenteditable")).toBe("false");
      expect(g.getAttribute("role")).toBe("group");
      expect(g.getAttribute("aria-label")).toBeTruthy();
    }
    expect(screen.getByRole("button", { name: "Retirer le fichier devis.pdf" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Retirer le fichier note.webm" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Retirer : Filet horizontal" })).toBeInTheDocument();
    // La note vocale se réécoute dans l'éditeur.
    expect(zone.querySelector("audio")?.getAttribute("src")).toBe("/rails/active_storage/blobs/redirect/def/note.webm");
  });

  it("retirer un contenu de l'éditeur v1 le supprime du HTML renvoyé, les autres restent", () => {
    const { ref } = moveUp(`<p>x</p>${FILE_CLASS}${RULE_CLASS}`);
    fireEvent.click(screen.getByRole("button", { name: "Retirer : Filet horizontal" }));
    const remaining = records(ref.current!.html());
    expect(remaining).toHaveLength(1);
    expect(remaining[0]!.getAttribute("sgid")).toBe("BAhfichier");
    expect(screen.getByRole("status")).toHaveTextContent("Retiré : Filet horizontal.");
  });
});

describe("assainir : ce qui ne passe jamais", () => {
  it("écarte un contenu sans sgid qui n'est pas de l'éditeur v1, une image distante piégée, un contenu qui en cache un autre", () => {
    const sale = sanitize(
      `<action-text-attachment content-type="text/html" content="&lt;b&gt;x&lt;/b&gt;"></action-text-attachment>` +
        `<action-text-attachment content-type="image/png" url="javascript:alert(1)"></action-text-attachment>` +
        `<action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;action-text-attachment sgid=&quot;x&quot;&gt;"></action-text-attachment>`,
    );
    expect(records(sale)).toHaveLength(0);
  });

  it("n'accepte `content` que pour un contenu de l'éditeur v1, jamais sur un fichier", () => {
    const html = sanitize(`<action-text-attachment sgid="BAhx" content="&lt;script&gt;" filename="a.txt"></action-text-attachment>`);
    expect(records(html)[0]!.hasAttribute("content")).toBe(false);
  });

  it("garde les titres h5 et h6, exposants, indices, filets et images brutes d'adresse sûre", () => {
    const html = `<h5>Titre</h5><h6>Sous-titre</h6><p>CO<sub>2</sub> et m<sup>2</sup></p><hr><img src="https://exemple.org/a.png" alt="Une haie">`;
    expect(sanitize(html)).toBe(html);
    expect(sanitize(`<img src="javascript:alert(1)">`)).toBe("");
  });
});

describe("corpsGardable : le repli quand le serveur ne dit rien", () => {
  it("accepte pièces, tableaux, cases et corps vide", () => {
    expect(keepableBody("")).toBe(true);
    expect(keepableBody(`<p>x</p>${FILE_CLASS}${RULE_CLASS}${REMOTE_CLASS}${TABLE}${CHECKBOXES}`)).toBe(true);
  });

  it("refuse une vidéo brute, un cadre intégré et une pièce que l'éditeur écarterait", () => {
    expect(keepableBody(`<video src="https://exemple.org/v.mp4"></video>`)).toBe(false);
    expect(keepableBody(`<iframe src="https://exemple.org"></iframe>`)).toBe(false);
    expect(keepableBody(`<action-text-attachment content-type="text/html" content="x"></action-text-attachment>`)).toBe(false);
  });

  it("refuse la même chose que le serveur : image distante sans type d'image, contenu vide, img brute d'adresse relative ou data:", () => {
    expect(keepableBody(`<action-text-attachment url="https://exemple.org/a.png" content-type="image"></action-text-attachment>`)).toBe(false);
    expect(keepableBody(`<action-text-attachment url="https://exemple.org/a.png"></action-text-attachment>`)).toBe(false);
    expect(keepableBody(`<action-text-attachment content-type="application/vnd.actiontext.horizontal-divider"></action-text-attachment>`)).toBe(false);
    expect(keepableBody(`<p>x</p><img src="pomme.png">`)).toBe(false);
    expect(keepableBody(`<p>x</p><img src="data:image/png;base64,AAAA">`)).toBe(false);
    expect(keepableBody(`<p>x</p><img src="https://exemple.org/a.png">`)).toBe(true);
  });
});

// Une vidéo, un cadre intégré ou un bloc dépliable traversent l'éditeur comme un bloc
// atomique : le serveur ne rend à l'éditeur qu'un jeton opaque (`PreservedBlocks`), qui ressort tel quel.
describe("blocs gardés : vidéo, cadre intégré, bloc dépliable", () => {
  const KEY = `bloc:${"d".repeat(64)}`;
  const VIDEO = `<bloc-garde cle="${KEY}" genre="video"></bloc-garde>`;
  const FRAME = `<bloc-garde cle="bloc:${"e".repeat(64)}" genre="cadre"></bloc-garde>`;
  const tokens = (html: string) => [...new DOMParser().parseFromString(html, "text/html").querySelectorAll("bloc-garde")];

  it("s'affiche comme un bloc non éditable, étiqueté, sans lecteur ni cadre actif", () => {
    const { zone } = moveUp(`<p>Avant</p>${VIDEO}${FRAME}`);
    const video = screen.getByRole("group", { name: "Vidéo, conservé tel quel" });
    expect(video).toHaveAttribute("contenteditable", "false");
    expect(screen.getByRole("group", { name: "Cadre intégré, conservé tel quel" })).toBeInTheDocument();
    expect(zone.querySelector("iframe, video, audio, object, embed")).toBeNull();
    expect(screen.getByRole("button", { name: "Retirer : Vidéo" })).toBeInTheDocument();
  });

  it("ressort tel quel après l'édition d'un mot, sans la parure", () => {
    const { ref, zone, onChange } = moveUp(`<p>Avant</p>${VIDEO}`);
    zone.querySelector("p")!.firstChild!.textContent = "Après";
    fireEvent.input(zone);
    const html = onChange.mock.calls.at(-1)![0] as string;
    expect(html).toContain("Après");
    expect(tokens(html)).toHaveLength(1);
    expect(attributes(tokens(html)[0]!)).toEqual({ cle: KEY, genre: "video" });
    expect(ref.current!.html()).toBe(html);
  });

  it("se retire d'un coup, au bouton, et le focus revient à l'éditeur", () => {
    const { zone, onChange } = moveUp(`<p>Avant</p>${VIDEO}${FRAME}`);
    fireEvent.click(screen.getByRole("button", { name: "Retirer : Vidéo" }));
    const html = onChange.mock.calls.at(-1)![0] as string;
    expect(tokens(html).map((j) => j.getAttribute("genre"))).toEqual(["cadre"]);
    expect(zone).toHaveFocus();
  });

  it("un jeton mal formé ou un genre inconnu est écarté, et une balise refusée brute n'est jamais recréée", () => {
    expect(sanitize(`<bloc-garde cle="n'importe quoi" genre="video"></bloc-garde>`)).toBe("");
    expect(sanitize(`<bloc-garde cle="${KEY}" genre="script"></bloc-garde>`)).toBe("");
    expect(sanitize(`<p>x</p><iframe src="https://exemple.org"></iframe><video src="https://exemple.org/v.mp4"></video>`)).toBe("<p>x</p>");
    expect(sanitize(`<bloc-garde cle="${KEY}" genre="video" onclick="x()">texte</bloc-garde>`)).toBe(VIDEO);
  });

  it("un corps qui ne porte qu'un bloc gardé n'est pas vide", () => {
    expect(emptyBody(VIDEO)).toBe(false);
  });
});
