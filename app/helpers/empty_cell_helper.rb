# What a cell shows when there is nothing in it: a short dash to the eye and
# « non renseigné » to a screen reader, which would otherwise say « tiret » or
# nothing at all. The React twin is `<Empty />` (frontend/src/ui/Empty.tsx);
# both render the same markup, so a screen moving to v2 keeps its reading.
module EmptyCellHelper
  def empty_cell(label = t("shared.empty_cell"), class_name: "text-loam-300")
    tag.span(class: class_name) do
      tag.span("–", aria: { hidden: true }) + tag.span(label, class: "sr-only")
    end
  end
end
