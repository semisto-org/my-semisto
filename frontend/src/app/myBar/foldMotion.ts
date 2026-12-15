// How My Bar unfolds and folds (DESIGN.md, « My Bar »). One moving edge drives
// everything: the bar stretches like a shoot, on a spring, and each button pops
// up, each sprout comes out, when the edge passes it. Folding runs it backwards,
// faster, and the sprouts become leaves the bar sheds.
// Everything sits at its final place from the first frame: only transforms,
// opacity and the width of the painted surface move, so a button can be clicked
// at once. Under prefers-reduced-motion, or without WAAPI, nothing plays.

const UNFOLD = 900;
const FOLD = 380;
const POP = "cubic-bezier(.34,1.56,.64,1)";
const STEPS = 45;

// A spring that arrives at 440 ms and passes its mark by less than 1 %.
const spring = (t: number) => {
  const zeta = 0.845;
  const w = 0.011;
  const wd = w * Math.sqrt(1 - zeta * zeta);
  return 1 - Math.exp(-zeta * w * t) * (Math.cos(wd * t) + ((zeta * w) / wd) * Math.sin(wd * t));
};
// Leaves slowly, arrives with speed: the avatar takes the blow.
const recoil = (t: number) => {
  const p = t / FOLD;
  return 1 - p * p * (1.6 - 0.6 * p);
};

const playable = (el: Element | null): el is HTMLElement =>
  !!el && typeof el.animate === "function" && !(typeof window.matchMedia === "function" && window.matchMedia("(prefers-reduced-motion: reduce)").matches);

// The time when the edge, moving from `from` to `to`, reaches `x`.
function passing(x: number, curve: (t: number) => number, duration: number, closed: number, full: number, growing: boolean) {
  for (let t = 0; t <= duration; t += 8) {
    const edge = closed + (full - closed) * curve(t);
    if (growing ? edge >= x : edge <= x) return t;
  }
  return duration;
}

type Stage = { nav: HTMLElement | null; sprouts: HTMLElement | null; closed: number };

const items = (nav: HTMLElement) =>
  Array.from(nav.children).filter((el): el is HTMLElement => el instanceof HTMLElement && el.getAttribute("aria-hidden") !== "true" && !el.hasAttribute("data-fold-anchor"));

function edgeFrames(curve: (t: number) => number, duration: number, closed: number, full: number): Keyframe[] {
  return Array.from({ length: STEPS + 1 }, (_, i) => ({ width: `${closed + (full - closed) * curve((i / STEPS) * duration)}px` }));
}

export function playUnfold({ nav, sprouts, closed }: Stage): Animation[] {
  if (!playable(nav)) return [];
  const box = nav.getBoundingClientRect();
  const full = box.width;
  const at = (x: number) => passing(x, spring, UNFOLD, closed, full, true);
  const out: Animation[] = [];
  const add = (el: Element | null | undefined, frames: Keyframe[], options: KeyframeAnimationOptions) => {
    if (el) out.push(el.animate(frames, { fill: "backwards", ...options }));
  };

  add(nav.querySelector("[data-fold-surface]"), edgeFrames(spring, UNFOLD, closed, full), { duration: UNFOLD });
  // The sap running at the tip.
  add(nav.querySelector("[data-fold-sap]"), [{ opacity: 0 }, { opacity: 0.9, offset: 0.2 }, { opacity: 0.75, offset: 0.6 }, { opacity: 0 }], { duration: 720 });
  add(nav.querySelector("[data-fold-avatar]"), [{ transform: "none" }, { transform: "scale(.86) rotate(-8deg)", offset: 0.25 }, { transform: "scale(1.12) rotate(5deg)", offset: 0.6 }, { transform: "none" }], { duration: 480, easing: "ease-out" });
  add(nav.querySelector("[data-fold-name]"), [{ opacity: 0, transform: "translateX(-10px)" }, { opacity: 1, transform: "none" }], { duration: 260, delay: 90, easing: "ease-out" });

  for (const el of items(nav)) {
    const r = el.getBoundingClientRect();
    add(el, [{ opacity: 0, transform: "translateY(16px) scale(.5)" }, { opacity: 1, offset: 0.4 }, { opacity: 1, transform: "none" }], {
      duration: 460,
      delay: at(r.left + r.width / 2 - box.left),
      easing: POP,
    });
  }
  // The edge touches the Messagerie bubble, which gives way a little.
  add(document.querySelector("[data-my-bar-neighbor]"), [{ transform: "none" }, { transform: "translateX(7px) scale(.95)", offset: 0.3 }, { transform: "translateX(-2px) scale(1.02)", offset: 0.65 }, { transform: "none" }], {
    duration: 460,
    delay: 400,
    easing: "ease-out",
  });

  sprouts?.querySelectorAll("svg").forEach((el) => {
    const lean = Number(el.dataset.lean);
    add(
      el,
      [
        { opacity: 1, transform: "translateY(60%) scale(.1) rotate(0deg)", easing: POP },
        { opacity: 1, transform: `scale(1) rotate(${lean}deg)`, offset: 0.35, easing: "ease-in-out" },
        { opacity: 1, transform: `scale(1) rotate(${-lean * 0.6}deg)`, offset: 0.6, easing: "ease-in-out" },
        { opacity: 1, transform: `scale(1) rotate(${lean * 0.3}deg)`, offset: 0.78, easing: "ease-in" },
        { opacity: 1, transform: "translateY(70%) scale(.1) rotate(0deg)" },
      ],
      { duration: 1250, delay: at(Number(el.dataset.at) * full), fill: "none" },
    );
  });
  return out;
}

// Plays the folding on the unfolded bar; `done` swaps it for the folded one.
export function playFold({ nav, sprouts, closed }: Stage, done: () => void): Animation[] {
  const surface = nav?.querySelector("[data-fold-surface]") ?? null;
  if (!nav || !playable(surface)) {
    done();
    return [];
  }
  const box = nav.getBoundingClientRect();
  const full = box.width;
  const at = (x: number) => passing(x, recoil, FOLD, closed, full, false);
  const out: Animation[] = [];

  const edge = surface.animate(edgeFrames(recoil, FOLD, closed, full), { duration: FOLD, fill: "forwards" });
  edge.onfinish = done;
  out.push(edge);
  for (const el of items(nav)) {
    const r = el.getBoundingClientRect();
    const gone = at(r.right - box.left);
    // Carried off by the edge, and gone just before it.
    out.push(el.animate([{ opacity: 1, transform: "none" }, { opacity: 0, transform: "translateX(-26px) scale(.5)" }], { duration: 130, delay: Math.max(0, gone - 70), easing: "ease-in", fill: "both" }));
  }
  const name = nav.querySelector("[data-fold-name]");
  if (name) out.push(name.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 90, delay: FOLD - 130, fill: "both" }));

  sprouts?.querySelectorAll("svg").forEach((el, i) => {
    const drift = 34 + (i % 3) * 22;
    const turn = i % 2 ? 1 : -1;
    out.push(
      el.animate(
        [
          { opacity: 0, transform: "translateY(60%) scale(.2)", easing: "cubic-bezier(.2,.8,.4,1)" },
          { opacity: 1, transform: `translate(${-drift * 0.5}px, ${-26 - (i % 4) * 7}px) scale(.75) rotate(${turn * 70}deg)`, offset: 0.35, easing: "ease-in-out" },
          { opacity: 1, transform: `translate(${-drift * 0.2}px, -6px) scale(.7) rotate(${turn * 150}deg)`, offset: 0.7, easing: "ease-in" },
          { opacity: 0, transform: `translate(${-drift}px, 46px) scale(.6) rotate(${turn * 260}deg)` },
        ],
        { duration: 1000 + (i % 3) * 120, delay: at(Number(el.dataset.at) * full) },
      ),
    );
  });
  return out;
}

// The folded bar takes the blow: squeezed, then round again.
export function playLanding(nav: HTMLElement | null): Animation[] {
  if (!playable(nav)) return [];
  nav.style.transformOrigin = "left center";
  return [
    nav.animate(
      [
        { transform: "scale(.9, 1.07)" },
        { transform: "scale(1.09, .95)", offset: 0.35 },
        { transform: "scale(.97, 1.02)", offset: 0.68 },
        { transform: "none" },
      ],
      { duration: 420, easing: "ease-out" },
    ),
  ];
}
