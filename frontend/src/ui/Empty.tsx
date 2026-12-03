// What a cell shows when there is nothing in it: a short dash to the eye and
// « non renseigné » to a screen reader, which would otherwise say « tiret » or
// nothing at all. The Rails twin is `empty_cell` (app/helpers/empty_cell_helper.rb):
// same markup, so a screen moving from v1 to v2 keeps its reading.
export function Empty({ label = "non renseigné", className = "text-loam-400" }: { label?: string; className?: string }) {
  return (
    <span className={className}>
      <span aria-hidden="true">–</span>
      <span className="sr-only">{label}</span>
    </span>
  );
}
