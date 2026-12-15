import { forwardRef } from "react";

// The shoots that come up behind My Bar while it unfolds, and the leaves it
// sheds when it folds. Invisible at rest: foldMotion.ts plays them.
// `at` is the place along the bar (0 to 1), `h` the height in px, `lean` the final tilt.
const SPROUTS = [
  { at: 0.13, h: 25, lean: -9 },
  { at: 0.21, h: 38, lean: 7 },
  { at: 0.32, h: 28, lean: -5 },
  { at: 0.41, h: 45, lean: 10 },
  { at: 0.5, h: 30, lean: -8 },
  { at: 0.58, h: 40, lean: 5 },
  { at: 0.67, h: 26, lean: -11 },
  { at: 0.75, h: 42, lean: 8 },
  { at: 0.85, h: 31, lean: -6 },
  { at: 0.93, h: 36, lean: 9 },
];

export const Sprouts = forwardRef<HTMLDivElement, { edge: string }>(function Sprouts({ edge }, ref) {
  return (
    <div ref={ref} aria-hidden="true" className={`pointer-events-none fixed bottom-[14px] left-[88px] z-20 hidden h-11 md:block print:hidden ${edge}`}>
      {SPROUTS.map((s) => (
        <svg
          key={s.at}
          data-at={s.at}
          data-lean={s.lean}
          viewBox="0 0 24 32"
          height={s.h}
          width={s.h * 0.75}
          className="absolute bottom-[calc(100%-3px)] origin-bottom opacity-0"
          style={{ left: `${s.at * 100}%`, marginLeft: -s.h * 0.375 }}
        >
          <path d="M12 32C12 24 12.5 17 12 9" fill="none" stroke="var(--color-vert-action)" strokeWidth="1.8" strokeLinecap="round" />
          <path d="M12 20C4 20 1 15 1 9c7 0 11 4 11 11z" fill="var(--color-vert-action)" />
          <path d="M12 15C12 7 16 2 23 2c0 8-4 13-11 13z" fill="var(--color-vert-action-fort)" />
        </svg>
      ))}
    </div>
  );
});
