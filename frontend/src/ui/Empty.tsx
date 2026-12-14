// What a cell shows when there is nothing in it: a short dash to the eye, and
// words to a screen reader, which would otherwise say « tiret » or nothing at
// all. The words depend on WHY the cell is empty: « non renseigné » by default,
// « sans objet » when the field means nothing for this row, or a precise label
// (« pas de fiche », « pas de contrôle »). The Rails twin is `empty_cell`
// (app/helpers/empty_cell_helper.rb): same structure and labels; the tint is
// each side's own (text-loam-300 in the v1 tables, text-texte-discret here).
export function Empty({ label = "non renseigné", className = "text-texte-discret" }: { label?: string; className?: string }) {
  return (
    <span className={className}>
      <span aria-hidden="true">–</span>
      <span className="sr-only">{label}</span>
    </span>
  );
}
