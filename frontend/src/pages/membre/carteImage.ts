// « Ajouter à mon téléphone » : la carte de membre redessinée à plat dans un
// canvas, aux proportions mesurées sur la page, puis offerte au partage du
// téléphone, sinon téléchargée. Le portage tel quel de la v1
// (app/javascript/controllers/member_card_controller.js, `download` et `render`).

export type PiecesCarte = {
  face: HTMLElement;
  flip: HTMLElement;
  plant: HTMLImageElement;
  name: HTMLElement;
  phrase: HTMLElement | null;
};

export async function offrirCarte(pieces: PiecesCarte, fichier: string, titre: string): Promise<"partagee" | "telechargee" | "annulee" | "echec"> {
  let blob: Blob | null;
  try {
    blob = await dessiner(pieces, true);
  } catch {
    try {
      blob = await dessiner(pieces, false); // une photo d'un autre domaine : les initiales prennent sa place
    } catch {
      return "echec"; // un canvas refusé, une police qui ne vient pas : on le dit, sans rejeter
    }
  }
  if (!blob) return "echec";
  const file = new File([blob], fichier, { type: "image/png" });
  if (navigator.canShare?.({ files: [file] })) {
    try {
      await navigator.share({ files: [file], title: titre });
      return "partagee";
    } catch (error) {
      if ((error as Error).name === "AbortError") return "annulee";
    }
  }
  const lien = document.createElement("a");
  lien.href = URL.createObjectURL(blob);
  lien.download = fichier;
  document.body.appendChild(lien);
  lien.click();
  lien.remove();
  window.setTimeout(() => URL.revokeObjectURL(lien.href), 4000);
  return "telechargee";
}

type Boite = { x: number; y: number; w: number; h: number };

async function dessiner({ face, flip, plant, name, phrase }: PiecesCarte, avecPhoto: boolean): Promise<Blob | null> {
  await document.fonts?.ready;
  const saved = { transform: flip.style.transform, transition: flip.style.transition };
  flip.style.transition = "none";
  flip.style.transform = "none";
  void flip.offsetWidth;
  const frame = face.getBoundingClientRect();
  const W = 1080;
  const H = Math.round(W / (frame.width / frame.height));
  const k = W / frame.width;
  const at = (element: Element): Boite => {
    const r = element.getBoundingClientRect();
    return { x: (r.left - frame.left) * k, y: (r.top - frame.top) * k, w: r.width * k, h: r.height * k };
  };
  const logo = face.querySelector<HTMLElement>(".mc__logo")!;
  const chipEl = face.querySelector<HTMLElement>(".mc__chip")!;
  const avatarEl = face.querySelector<HTMLElement>(".mc__face")!;
  const metaSpans = [...face.querySelectorAll<HTMLElement>(".mc__meta > span")];
  const parts = {
    plant: at(plant),
    logo: at(logo),
    chip: at(chipEl),
    avatar: at(avatarEl),
    name: at(name),
    phrase: phrase && !phrase.hidden ? at(phrase) : null,
    meta: metaSpans.map((span) => ({ box: at(span), text: (span.textContent ?? "").trim() })),
  };
  const small = logo.querySelector("small")!;
  const smallBox = at(small);
  flip.style.transform = saved.transform;
  void flip.offsetWidth;
  requestAnimationFrame(() => {
    flip.style.transition = saved.transition;
  });

  const canvas = document.createElement("canvas");
  canvas.width = W;
  canvas.height = H;
  const ctx = canvas.getContext("2d");
  if (!ctx) return null;
  const css = getComputedStyle(face);
  const tone = (n: string) => css.getPropertyValue(n).trim();

  ctx.save();
  arrondi(ctx, 0, 0, W, H, 22 * k);
  ctx.clip();
  const ground = ctx.createRadialGradient(W, 0, 0, W, 0, Math.hypot(W, H) * 1.2);
  ground.addColorStop(0, tone("--mc-a"));
  ground.addColorStop(0.42, tone("--mc-b"));
  ground.addColorStop(1, tone("--mc-c"));
  ctx.fillStyle = ground;
  ctx.fillRect(0, 0, W, H);
  if (ctx.createConicGradient) {
    const holo = ctx.createConicGradient((210 * Math.PI) / 180, W * 0.7, H * 0.6);
    const tons = ["rgba(201,216,74,.2)", "rgba(242,169,0,.16)", "rgba(200,48,94,.16)", "rgba(35,71,102,.16)", "rgba(201,216,74,.2)"];
    tons.forEach((color, i) => holo.addColorStop(i / (tons.length - 1), color));
    ctx.globalCompositeOperation = "screen";
    ctx.fillStyle = holo;
    ctx.fillRect(0, 0, W, H);
    ctx.globalCompositeOperation = "source-over";
  }
  const glare = ctx.createLinearGradient(0, 0, W, H * 0.5);
  glare.addColorStop(0.38, "rgba(255,255,255,0)");
  glare.addColorStop(0.46, "rgba(255,255,255,.22)");
  glare.addColorStop(0.52, "rgba(255,255,255,.04)");
  glare.addColorStop(0.6, "rgba(255,255,255,0)");
  ctx.fillStyle = glare;
  ctx.fillRect(0, 0, W, H);

  if (plant.complete && plant.naturalWidth) {
    const ratio = Math.min(parts.plant.w / plant.naturalWidth, parts.plant.h / plant.naturalHeight);
    const w = plant.naturalWidth * ratio;
    const h = plant.naturalHeight * ratio;
    ctx.shadowColor = "rgba(0,0,0,.25)";
    ctx.shadowBlur = 14 * k;
    ctx.shadowOffsetY = 6 * k;
    ctx.drawImage(plant, parts.plant.x + parts.plant.w - w, parts.plant.y + parts.plant.h - h, w, h);
    ctx.shadowColor = "transparent";
  }

  ctx.fillStyle = "#fff";
  ctx.textBaseline = "top";
  ecrire(ctx, (logo.firstChild?.textContent ?? "").trim(), logo, parts.logo.x, parts.logo.y, k);
  ctx.globalAlpha = 0.78;
  // La signature se plie dans sa boîte de l'écran : à 320 px, elle passe sur
  // deux lignes et la puce ne la couvre plus.
  plier(ctx, (small.textContent ?? "").trim().toUpperCase(), small, smallBox, k);
  ctx.globalAlpha = 1;

  const chip = ctx.createLinearGradient(parts.chip.x, parts.chip.y, parts.chip.x + parts.chip.w, parts.chip.y + parts.chip.h);
  chip.addColorStop(0, "#f5e27a");
  chip.addColorStop(1, "#c9a43a");
  ctx.fillStyle = chip;
  arrondi(ctx, parts.chip.x, parts.chip.y, parts.chip.w, parts.chip.h, 7 * k);
  ctx.fill();

  await visage(ctx, avatarEl, parts.avatar, avecPhoto);

  ctx.fillStyle = "#fff";
  ctx.shadowColor = "rgba(0,0,0,.28)";
  ctx.shadowBlur = 10 * k;
  ctx.shadowOffsetY = 1 * k;
  // Le nom se plie comme sur la carte : deux lignes au plus, un mot trop long coupé.
  plier(ctx, (name.textContent ?? "").trim(), name, parts.name, k);
  if (parts.phrase && phrase) {
    ctx.globalAlpha = 0.92;
    plier(ctx, (phrase.textContent ?? "").trim(), phrase, parts.phrase, k);
    ctx.globalAlpha = 1;
  }
  ctx.globalAlpha = 0.88;
  parts.meta.forEach(({ box, text }, i) => {
    let x = box.x;
    if (i === 0) {
      ctx.fillStyle = "#c9d84a";
      ctx.beginPath();
      ctx.arc(x + 4 * k, box.y + box.h / 2, 4 * k, 0, Math.PI * 2);
      ctx.fill();
      x += 14 * k;
    }
    ctx.fillStyle = "#fff";
    ecrire(ctx, text.toUpperCase(), metaSpans[0]!, x, box.y + 1 * k, k);
  });
  ctx.shadowColor = "transparent";
  ctx.restore();

  return new Promise((resolve) => canvas.toBlob(resolve, "image/png"));
}

function police(ctx: CanvasRenderingContext2D, element: Element, k: number) {
  const style = getComputedStyle(element);
  ctx.font = `${style.fontWeight} ${parseFloat(style.fontSize) * k}px ${style.fontFamily}`;
  return style;
}

function ecrire(ctx: CanvasRenderingContext2D, text: string, element: Element, x: number, y: number, k: number) {
  const style = police(ctx, element, k);
  if ("letterSpacing" in ctx) ctx.letterSpacing = style.letterSpacing === "normal" ? "0px" : `${parseFloat(style.letterSpacing) * k}px`;
  ctx.fillText(text, x, y);
}

// Autant de lignes que la carte en montre (deux), la dernière coupée « … ».
function plier(ctx: CanvasRenderingContext2D, text: string, element: Element, box: Boite, k: number) {
  const style = police(ctx, element, k);
  if ("letterSpacing" in ctx) ctx.letterSpacing = style.letterSpacing === "normal" ? "0px" : `${parseFloat(style.letterSpacing) * k}px`;
  const lineHeight = parseFloat(style.lineHeight) * k || parseFloat(style.fontSize) * k * 1.2;
  const lines: string[] = [];
  let line = "";
  // Un mot plus large que la boîte se coupe où il faut (`overflow-wrap: anywhere`).
  const words = text.split(" ").flatMap((word) => {
    if (ctx.measureText(word).width <= box.w + 2) return [word];
    const pieces: string[] = [];
    let piece = "";
    for (const ch of word) {
      if (piece && ctx.measureText(piece + ch).width > box.w + 2) {
        pieces.push(piece);
        piece = ch;
      } else piece += ch;
    }
    if (piece) pieces.push(piece);
    return pieces;
  });
  words.forEach((word) => {
    const next = line ? `${line} ${word}` : word;
    if (ctx.measureText(next).width > box.w + 2 && line) {
      lines.push(line);
      line = word;
    } else {
      line = next;
    }
  });
  if (line) lines.push(line);
  const room = Math.max(1, Math.round(box.h / lineHeight));
  const shown = lines.slice(0, room);
  if (lines.length > room) {
    // Coupée au dernier mot entier ; une ligne d'un seul mot se coupe à la lettre.
    let fin = shown[room - 1]!.replace(/\s*\S*$/, "") || shown[room - 1]!;
    while (fin.length > 1 && ctx.measureText(`${fin}…`).width > box.w + 2) fin = fin.slice(0, -1);
    shown[room - 1] = `${fin}…`;
  }
  shown.forEach((t, i) => ctx.fillText(t, box.x, box.y + i * lineHeight));
}

async function visage(ctx: CanvasRenderingContext2D, element: HTMLElement, box: Boite, avecPhoto: boolean) {
  const r = box.w / 2;
  const cx = box.x + r;
  const cy = box.y + r;
  ctx.save();
  ctx.beginPath();
  ctx.arc(cx, cy, r, 0, Math.PI * 2);
  ctx.fillStyle = getComputedStyle(element).backgroundColor;
  ctx.fill();
  ctx.clip();
  const photo = element.querySelector("img");
  let dessine = false;
  if (avecPhoto && photo) {
    try {
      const image = await charger(photo.currentSrc || photo.src);
      const side = Math.min(image.naturalWidth, image.naturalHeight);
      ctx.drawImage(image, (image.naturalWidth - side) / 2, (image.naturalHeight - side) / 2, side, side, box.x, box.y, box.w, box.h);
      dessine = true;
    } catch {
      /* les initiales */
    }
  }
  if (!dessine) {
    const style = getComputedStyle(element);
    ctx.fillStyle = "#fff";
    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    ctx.font = `700 ${parseFloat(style.fontSize) * (box.w / element.getBoundingClientRect().width)}px ${style.fontFamily}`;
    ctx.fillText((element.textContent ?? "").trim(), cx, cy);
    ctx.textAlign = "start";
    ctx.textBaseline = "top";
  }
  ctx.restore();
  ctx.save();
  ctx.beginPath();
  ctx.arc(cx, cy, r - 1.5, 0, Math.PI * 2);
  ctx.strokeStyle = "rgba(255,255,255,.9)";
  ctx.lineWidth = 3 * (box.w / 64);
  ctx.stroke();
  ctx.restore();
}

function charger(src: string): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const image = new Image();
    image.crossOrigin = "anonymous";
    image.onload = () => resolve(image);
    image.onerror = reject;
    image.src = src;
  });
}

function arrondi(ctx: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}
